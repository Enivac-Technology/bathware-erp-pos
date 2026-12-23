import 'dart:async';
import 'dart:convert';

import '../firebase_options.dart';
import '../models/erp_models.dart';
import 'cloud_auth_coordinator.dart';
import 'invoice_print_service.dart';
import 'invoice_settings_service.dart';
import 'local_db_service.dart';
import 'web_platform_helper.dart';

typedef CloudQueueTransport = Future<dynamic> Function(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
);

class PrintQueueException implements Exception {
  const PrintQueueException(
    this.message, {
    this.offline = false,
    this.quotaExceeded = false,
  });
  final String message;
  final bool offline;
  final bool quotaExceeded;

  @override
  String toString() => message;
}

class PrintQueueLabelPayload {
  final ProductItem product;
  final StockBatch batch;
  final int count;
  final int startSequence;
  final bool boxMode;

  const PrintQueueLabelPayload({
    required this.product,
    required this.batch,
    required this.count,
    required this.startSequence,
    this.boxMode = false,
  });

  static ProductItem sanitizeProductForLabelQueue(
    ProductItem product,
    StockBatch batch,
  ) {
    final safeBatch = StockBatch(
      id: batch.id,
      receivedAt: batch.receivedAt,
      quantity: batch.quantity,
      buyingPrice: 0.0,
      sellingPrice: batch.sellingPrice,
      location: batch.location,
    );
    return product.copyWith(
      costPrice: 0.0,
      stockBatches: [safeBatch],
    );
  }

  Map<String, dynamic> toMap() {
    final safeProduct = sanitizeProductForLabelQueue(product, batch);
    final safeBatch = safeProduct.batches.first;
    return {
      'job_type': 'label',
      'product': safeProduct.toMap(),
      'batch': safeBatch.toMap(),
      'count': count,
      'start_sequence': startSequence,
      'box_mode': boxMode,
    };
  }

  static PrintQueueLabelPayload? tryFromMap(Map<String, dynamic> map) {
    if (map['job_type'] != 'label') return null;
    final rawProduct = map['product'];
    final rawBatch = map['batch'];
    if (rawProduct is! Map || rawBatch is! Map) return null;
    final product = ProductItem.fromMap(Map<String, dynamic>.from(rawProduct));
    final batch = StockBatch.fromMap(Map<String, dynamic>.from(rawBatch));
    final count = (map['count'] as num?)?.toInt() ?? 1;
    final startSeq = (map['start_sequence'] as num?)?.toInt() ?? 1;
    return PrintQueueLabelPayload(
      product: product,
      batch: batch,
      count: count.clamp(1, 50),
      startSequence: startSeq < 1 ? 1 : startSeq,
      boxMode: map['box_mode'] == true,
    );
  }
}

class PrintQueueJob {
  final String id;
  final String billId;
  final String billNumber;
  final String status; // 'pending', 'printing', 'printed', 'failed'
  final String createdBy;
  final String createdByTerminalId;
  final String shopId;
  final DateTime? createdAt;
  final DateTime? printedAt;
  final String? printerName;
  final String? errorMessage;
  final String billPayload;
  final String? letterheadPayload;

  const PrintQueueJob({
    required this.id,
    required this.billId,
    required this.billNumber,
    required this.status,
    required this.createdBy,
    this.createdByTerminalId = '',
    this.shopId = '',
    this.createdAt,
    this.printedAt,
    this.printerName,
    this.errorMessage,
    required this.billPayload,
    this.letterheadPayload,
  });

  bool get isPending => status == 'pending';
  bool get isPrinting => status == 'printing';
  bool get isPrinted => status == 'printed';
  bool get isFailed => status == 'failed';

  bool get isLabelJob => tryParseLabelJob() != null;

  String get displayTitle => isLabelJob
      ? 'Labels ${billNumber.replaceFirst(RegExp(r'^LBL\s+'), '')}'
      : 'Bill #$billNumber';

  Map<String, dynamic>? _decodePayloadMap() {
    if (billPayload.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(billPayload);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  PrintQueueLabelPayload? tryParseLabelJob() {
    final map = _decodePayloadMap();
    if (map == null) return null;
    return PrintQueueLabelPayload.tryFromMap(map);
  }

  SaleBill? tryParseBill() {
    final map = _decodePayloadMap();
    if (map == null || map['job_type'] == 'label') return null;
    try {
      return SaleBill.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  InvoiceLetterhead resolveLetterhead() {
    if (letterheadPayload == null || letterheadPayload!.trim().isEmpty) {
      return InvoiceLetterheadConfig.current;
    }
    try {
      final decoded = jsonDecode(letterheadPayload!);
      if (decoded is Map) {
        return InvoiceLetterheadConfig.fromLetterheadMap(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
    return InvoiceLetterheadConfig.current;
  }

  PrintQueueJob copyWith({
    String? status,
    DateTime? printedAt,
    String? printerName,
    String? errorMessage,
  }) => PrintQueueJob(
    id: id,
    billId: billId,
    billNumber: billNumber,
    status: status ?? this.status,
    createdBy: createdBy,
    createdByTerminalId: createdByTerminalId,
    shopId: shopId,
    createdAt: createdAt,
    printedAt: printedAt ?? this.printedAt,
    printerName: printerName ?? this.printerName,
    errorMessage: errorMessage ?? this.errorMessage,
    billPayload: billPayload,
    letterheadPayload: letterheadPayload,
  );

  static PrintQueueJob? fromFirestoreDocument(Map<String, dynamic> doc) {
    final name = doc['name'] as String?;
    final fields = doc['fields'];
    if (name == null || fields is! Map) return null;
    final id = name.split('/').last;
    final map = Map<String, dynamic>.from(fields);

    String str(String key, [String fallback = '']) {
      final entry = map[key];
      if (entry is Map) {
        return (entry['stringValue'] as String?) ?? fallback;
      }
      return fallback;
    }

    DateTime? ts(String key) {
      final entry = map[key];
      if (entry is Map && entry['timestampValue'] is String) {
        return DateTime.tryParse(entry['timestampValue'] as String)?.toLocal();
      }
      return null;
    }

    final billId = str('bill_id');
    final billNumber = str('bill_number');
    if (billId.isEmpty || billNumber.isEmpty) return null;

    return PrintQueueJob(
      id: id,
      billId: billId,
      billNumber: billNumber,
      status: str('status', 'pending'),
      createdBy: str('created_by', 'Owner'),
      createdByTerminalId: str('created_by_terminal_id'),
      shopId: str('shop_id'),
      createdAt: ts('created_at'),
      printedAt: ts('printed_at'),
      printerName: str('printer_name').isEmpty ? null : str('printer_name'),
      errorMessage: str('error_message').isEmpty ? null : str('error_message'),
      billPayload: str('bill_payload'),
      letterheadPayload: str('letterhead_payload').isEmpty
          ? null
          : str('letterhead_payload'),
    );
  }
}

class PrintQueueService {
  PrintQueueService({
    CloudQueueTransport? transport,
    CloudAuthCoordinator? authCoordinator,
  }) : _transport = transport ?? _defaultHttpTransport,
       _auth = authCoordinator ?? sharedCloudAuth;

  final CloudQueueTransport _transport;
  final CloudAuthCoordinator _auth;

  String get _projectId => DefaultFirebaseOptions.currentPlatform.projectId;

  Future<T> _withAuthRetry<T>(
    LocalDbService db,
    Future<T> Function(String token) action,
  ) async {
    try {
      final token = await _auth.getIdToken(db, _transport);
      return await action(token);
    } on PrintQueueException catch (error) {
      if (error.message.contains('UNAUTHENTICATED') ||
          error.message.contains('401')) {
        _auth.invalidateToken(db);
        final token = await _auth.getIdToken(
          db,
          _transport,
          forceRefresh: true,
        );
        return await action(token);
      }
      rethrow;
    } on StateError catch (error) {
      throw PrintQueueException(error.message);
    }
  }

  Future<PrintQueueJob> enqueueBillPrintJob({
    required LocalDbService db,
    required SaleBill bill,
    required InvoiceLetterhead letterhead,
    String createdBy = 'Owner',
    String createdByTerminalId = '',
    String shopId = '',
  }) {
    final safeBillId = bill.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final jobId =
        'job_${DateTime.now().microsecondsSinceEpoch}_$safeBillId';
    return _enqueuePendingJob(
      db: db,
      jobId: jobId,
      billId: bill.id,
      billNumber: bill.invoiceNo,
      billPayload: jsonEncode(bill.toMap()),
      letterheadPayload: jsonEncode(
        InvoiceLetterheadConfig.toLetterheadMap(letterhead),
      ),
      createdBy: createdBy,
      createdByTerminalId: createdByTerminalId,
      shopId: shopId,
    );
  }

  Future<PrintQueueJob> enqueueLabelPrintJob({
    required LocalDbService db,
    required ProductItem product,
    required StockBatch batch,
    required int count,
    required int startSequence,
    bool boxMode = false,
    String createdBy = 'Owner',
    String createdByTerminalId = '',
    String shopId = '',
  }) {
    final cleanCount = count.clamp(1, 50);
    final safeId = product.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final jobId =
        'lbl_${DateTime.now().microsecondsSinceEpoch}_$safeId';
    final payload = PrintQueueLabelPayload(
      product: product,
      batch: batch,
      count: cleanCount,
      startSequence: startSequence < 1 ? 1 : startSequence,
      boxMode: boxMode,
    );
    final billNumber =
        'LBL ${product.sku} x$cleanCount${boxMode ? ' (BOX)' : ''}';
    return _enqueuePendingJob(
      db: db,
      jobId: jobId,
      billId: 'LBL-${product.id}-${batch.id}',
      billNumber: billNumber,
      billPayload: jsonEncode(payload.toMap()),
      createdBy: createdBy,
      createdByTerminalId: createdByTerminalId,
      shopId: shopId,
    );
  }

  Future<PrintQueueJob> _enqueuePendingJob({
    required LocalDbService db,
    required String jobId,
    required String billId,
    required String billNumber,
    required String billPayload,
    String? letterheadPayload,
    String createdBy = 'Owner',
    String createdByTerminalId = '',
    String shopId = '',
  }) async {
    final docName =
        'projects/$_projectId/databases/(default)/documents/print_queue/$jobId';
    final sender = createdBy.trim().isEmpty ? 'Owner' : createdBy.trim();
    final senderTerminal = createdByTerminalId.trim();
    final cleanShop = shopId.trim();

    await _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
      );
      await _transport(
        'POST',
        endpoint,
        {
          'writes': [
            {
              'update': {
                'name': docName,
                'fields': {
                  'bill_id': {'stringValue': billId},
                  'bill_number': {'stringValue': billNumber},
                  'status': {'stringValue': 'pending'},
                  'created_by': {'stringValue': sender},
                  if (senderTerminal.isNotEmpty)
                    'created_by_terminal_id': {'stringValue': senderTerminal},
                  if (cleanShop.isNotEmpty)
                    'shop_id': {'stringValue': cleanShop},
                  'bill_payload': {'stringValue': billPayload},
                  if (letterheadPayload != null && letterheadPayload.isNotEmpty)
                    'letterhead_payload': {'stringValue': letterheadPayload},
                },
              },
              'updateTransforms': [
                {
                  'fieldPath': 'created_at',
                  'setToServerValue': 'REQUEST_TIME',
                },
              ],
            },
          ],
        },
        token,
      );
    });

    return PrintQueueJob(
      id: jobId,
      billId: billId,
      billNumber: billNumber,
      status: 'pending',
      createdBy: sender,
      createdByTerminalId: senderTerminal,
      shopId: cleanShop,
      createdAt: DateTime.now(),
      billPayload: billPayload,
      letterheadPayload: letterheadPayload,
    );
  }

  Future<List<PrintQueueJob>> fetchPendingJobs(
    LocalDbService db, {
    String? shopId,
  }) async {
    final filterShop = shopId?.trim() ?? '';
    return _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:runQuery',
      );
      final raw = await _transport(
        'POST',
        endpoint,
        {
          'structuredQuery': {
            'from': [
              {'collectionId': 'print_queue'},
            ],
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': 'status'},
                'op': 'EQUAL',
                'value': {'stringValue': 'pending'},
              },
            },
            'limit': 50,
          },
        },
        token,
      );
      if (raw is! List) return const <PrintQueueJob>[];
      final jobs = <PrintQueueJob>[];
      for (final item in raw) {
        if (item is Map && item['document'] is Map) {
          final parsed = PrintQueueJob.fromFirestoreDocument(
            Map<String, dynamic>.from(item['document'] as Map),
          );
          if (parsed != null) {
            if (filterShop.isNotEmpty &&
                parsed.shopId.isNotEmpty &&
                parsed.shopId != filterShop) {
              continue;
            }
            jobs.add(parsed);
          }
        }
      }
      jobs.sort((a, b) {
        final at = a.createdAt;
        final bt = b.createdAt;
        if (at == null && bt == null) return a.id.compareTo(b.id);
        if (at == null) return -1;
        if (bt == null) return 1;
        return at.compareTo(bt);
      });
      return jobs;
    });
  }

  Future<PrintQueueJob?> fetchJob(LocalDbService db, String jobId) async {
    return _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/print_queue/$jobId',
      );
      final raw = await _transport('GET', endpoint, null, token);
      if (raw is! Map) return null;
      final map = Map<String, dynamic>.from(raw);
      if (map.isEmpty) return null;
      return PrintQueueJob.fromFirestoreDocument(map);
    });
  }

  Future<void> markJobPrinting(
    LocalDbService db,
    String jobId, {
    required String printerName,
  }) async {
    final docName =
        'projects/$_projectId/databases/(default)/documents/print_queue/$jobId';
    await _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
      );
      await _transport(
        'POST',
        endpoint,
        {
          'writes': [
            {
              'updateMask': {
                'fieldPaths': ['status', 'printer_name'],
              },
              'update': {
                'name': docName,
                'fields': {
                  'status': {'stringValue': 'printing'},
                  'printer_name': {'stringValue': printerName},
                },
              },
            },
          ],
        },
        token,
      );
    });
  }

  Future<void> markJobPrinted(
    LocalDbService db,
    String jobId, {
    required String printerName,
  }) async {
    final docName =
        'projects/$_projectId/databases/(default)/documents/print_queue/$jobId';
    await _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
      );
      await _transport(
        'POST',
        endpoint,
        {
          'writes': [
            {
              'updateMask': {
                'fieldPaths': ['status', 'printer_name', 'error_message'],
              },
              'update': {
                'name': docName,
                'fields': {
                  'status': {'stringValue': 'printed'},
                  'printer_name': {'stringValue': printerName},
                  'error_message': {'stringValue': ''},
                },
              },
              'updateTransforms': [
                {
                  'fieldPath': 'printed_at',
                  'setToServerValue': 'REQUEST_TIME',
                },
              ],
            },
          ],
        },
        token,
      );
    });
  }

  Future<void> markJobFailed(
    LocalDbService db,
    String jobId, {
    required String error,
  }) async {
    final docName =
        'projects/$_projectId/databases/(default)/documents/print_queue/$jobId';
    await _withAuthRetry(db, (token) async {
      final endpoint = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
      );
      await _transport(
        'POST',
        endpoint,
        {
          'writes': [
            {
              'updateMask': {
                'fieldPaths': ['status', 'error_message'],
              },
              'update': {
                'name': docName,
                'fields': {
                  'status': {'stringValue': 'failed'},
                  'error_message': {'stringValue': error},
                },
              },
            },
          ],
        },
        token,
      );
    });
  }
}

Future<dynamic> _defaultHttpTransport(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
) async {
  try {
    final isRefresh = uri.host == 'securetoken.googleapis.com';
    final headers = <String, String>{};
    if (method != 'GET') {
      headers['Content-Type'] = isRefresh
          ? 'application/x-www-form-urlencoded'
          : 'application/json; charset=utf-8';
    }
    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }
    final payload = (body != null && method != 'GET')
        ? (isRefresh
              ? Uri(queryParameters: body.map((k, v) => MapEntry(k, '$v'))).query
              : jsonEncode(body))
        : null;
    final response = await sendPlatformHttpRequest(
      method: method,
      uri: uri,
      headers: headers,
      body: payload,
      connectTimeout: const Duration(seconds: 8),
      timeout: const Duration(seconds: 15),
    );
    final raw = response.body;
    if (response.statusCode == 404 && method == 'GET') {
      return <String, dynamic>{};
    }
    final dynamic decoded;
    try {
      decoded = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
    } on FormatException {
      throw PrintQueueException(
        'Unexpected non-JSON response (HTTP ${response.statusCode}).',
        offline: response.statusCode >= 500,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? detail;
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error'] as Map)['message']?.toString();
      }
      if (response.statusCode == 403) {
        throw const PrintQueueException(
          'Cloud print queue access denied (check Firestore rules for print_queue).',
        );
      }
      if (response.statusCode == 429) {
        throw const PrintQueueException(
          'Cloud daily quota exceeded (429). Print queue paused briefly.',
          quotaExceeded: true,
        );
      }
      throw PrintQueueException(
        'Cloud print queue HTTP ${response.statusCode}: ${detail ?? 'request rejected'}',
      );
    }
    return decoded;
  } on PlatformHttpNetworkException {
    throw const PrintQueueException(
      'Internet unavailable. Could not reach Firebase print queue.',
      offline: true,
    );
  } on TimeoutException {
    throw const PrintQueueException(
      'Cloud print queue connection timed out.',
      offline: true,
    );
  }
}
