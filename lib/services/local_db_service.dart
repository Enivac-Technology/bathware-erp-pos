import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/erp_models.dart';
import 'web_platform_helper.dart';

class LocalErpSnapshot {
  final List<ProductItem> products;
  final List<CustomPackageBundle> packages;
  final List<SaleBill> bills;
  final List<ReturnApprovalRequest> approvals;
  final List<SupplierPaymentReminder> reminders;
  final List<CustomerRecord> customers;
  final List<SupplierRecord> suppliers;
  final List<ShopExpense> expenses;
  final int pendingSyncChanges;
  final Set<String> dirtyCollections;

  const LocalErpSnapshot({
    this.products = const [],
    this.packages = const [],
    this.bills = const [],
    this.approvals = const [],
    this.reminders = const [],
    this.customers = const [],
    this.suppliers = const [],
    this.expenses = const [],
    this.pendingSyncChanges = 0,
    this.dirtyCollections = const {},
  });
}

/// Local-first SQLite persistence layer (Windows, macOS, Linux, Android, iOS)
/// with an automatic local JSON file fallback if SQLite FFI is unavailable.
class LocalDbService {
  final bool _disabled;

  LocalDbService() : _disabled = false;

  /// Test stores must never open the application's SQLite or fallback files.
  LocalDbService.disabled() : _disabled = true;

  /// Isolated on-disk storage for persistence tests and portable installations.
  LocalDbService.atDirectory(Directory directory)
    : _disabled = false,
      _directory = directory;

  Directory? _directory;
  Directory? _resolvedDirectory;
  final Map<String, String> _memorySettings = {};

  static const _webStorageKey = 'bathware_erp_local_v1';

  Database? _db;
  File? _fallbackFile;
  bool _webMode = false;
  Map<String, dynamic> _fallbackData = {};
  bool _initialized = false;
  Future<void> _fallbackWrites = Future.value();

  bool get isAvailable => _db != null || _fallbackFile != null || _webMode;
  bool get hasExplicitDirectory => _directory != null;
  Directory? get resolvedDirectory => _resolvedDirectory ?? _directory;

  Future<void> init() async {
    if (_disabled) return;
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb) {
      _webMode = true;
      final raw = readWebLocalStorage(_webStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          _fallbackData = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          _fallbackData = {};
        }
      }
      return;
    }

    Directory? appDir;
    try {
      appDir = _directory ?? await getApplicationSupportDirectory();
      await appDir.create(recursive: true);
      _resolvedDirectory = appDir;
    } catch (e) {
      throw StateError('Cannot locate application storage: $e');
    }

    // Once fallback storage is used, keep using it on subsequent launches.
    // Opening a fresh SQLite database would hide the existing shop records.
    final fallback = File(p.join(appDir.path, 'bathware_erp_local.json'));
    if (await fallback.exists() ||
        await File('${fallback.path}.bak').exists()) {
      await _initFallbackFile(appDir);
      return;
    }

    try {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }

      final dbDir = appDir;
      final dbPath = p.join(dbDir.path, 'bathware_erp.db');

      _db = await openDatabase(
        dbPath,
        version: 4,
        onConfigure: (db) async {
          try {
            await db.rawQuery('PRAGMA busy_timeout = 10000');
          } catch (_) {}
          try {
            await db.rawQuery('PRAGMA journal_mode = WAL');
          } catch (_) {}
          try {
            await db.rawQuery('PRAGMA synchronous = NORMAL');
          } catch (_) {}
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE products (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE packages (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE bills (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE approvals (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE supplier_reminders (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE customers (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE suppliers (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE expenses (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE sync_meta (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS customers (
                id TEXT PRIMARY KEY,
                data TEXT NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
          }
          if (oldVersion < 3) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS suppliers (
                id TEXT PRIMARY KEY,
                data TEXT NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
          }
          if (oldVersion < 4) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS expenses (
                id TEXT PRIMARY KEY,
                data TEXT NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
          }
        },
        onOpen: (db) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS customers (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS suppliers (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS expenses (
              id TEXT PRIMARY KEY,
              data TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
        },
      );
    } catch (e) {
      if (await File(p.join(appDir.path, 'bathware_erp.db')).exists()) {
        throw StateError('The existing shop database could not be opened: $e');
      }
      debugPrint('SQLite init failed, using local JSON file fallback: $e');
      _db = null;
      await _initFallbackFile(appDir);
    }
  }

  Future<void> _initFallbackFile(Directory? appDir) async {
    try {
      final dir = appDir!;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _fallbackFile = File(p.join(dir.path, 'bathware_erp_local.json'));
      final backup = File('${_fallbackFile!.path}.bak');
      if (!await _fallbackFile!.exists() && await backup.exists()) {
        await backup.copy(_fallbackFile!.path);
      }
      if (await _fallbackFile!.exists()) {
        final raw = await _fallbackFile!.readAsString();
        if (raw.trim().isNotEmpty) {
          try {
            _fallbackData = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          } catch (_) {
            if (await backup.exists()) {
              final bakRaw = await backup.readAsString();
              if (bakRaw.trim().isNotEmpty) {
                _fallbackData = Map<String, dynamic>.from(
                  jsonDecode(bakRaw) as Map,
                );
                await backup.copy(_fallbackFile!.path);
              }
            } else {
              rethrow;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Fallback file init failed: $e');
      _fallbackFile = null;
    }
  }

  Future<void> _flushFallback() async {
    if (_webMode) {
      writeWebLocalStorage(_webStorageKey, jsonEncode(_fallbackData));
      return;
    }
    final file = _fallbackFile;
    if (file == null) return;
    final encoded = jsonEncode(_fallbackData);
    final write = _fallbackWrites.then((_) async {
      final temporary = File('${file.path}.tmp');
      final backup = File('${file.path}.bak');
      await temporary.writeAsString(encoded, flush: true);
      if (await file.exists()) await file.copy(backup.path);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    });
    _fallbackWrites = write.catchError((Object _) {});
    await write;
  }

  bool _isBusyError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('database is locked') ||
        msg.contains('sqlite_error 5') ||
        msg.contains('sqliteexception(5)') ||
        msg.contains('sqlite_busy');
  }

  Future<T> _withBusyRetry<T>(Future<T> Function() action) async {
    const delaysMs = [150, 300, 600, 1000, 1500];
    for (var attempt = 0; ; attempt++) {
      try {
        return await action();
      } catch (e) {
        if (!_isBusyError(e) || attempt >= delaysMs.length) rethrow;
        await Future<void>.delayed(Duration(milliseconds: delaysMs[attempt]));
      }
    }
  }

  Future<String?> readSetting(String key) async {
    if (_disabled) return _memorySettings[key];
    final db = _db;
    if (db == null) return _fallbackData[key] as String?;
    return _withBusyRetry(() async {
      final rows = await db.query(
        'sync_meta',
        where: 'key = ?',
        whereArgs: [key],
      );
      return rows.isEmpty ? null : rows.single['value'] as String;
    });
  }

  Future<void> writeSetting(String key, String value) async {
    if (_disabled) {
      _memorySettings[key] = value;
      return;
    }
    if (!isAvailable) throw StateError('Local storage is unavailable.');
    final db = _db;
    if (db == null) {
      _fallbackData[key] = value;
      await _flushFallback();
    } else {
      await _withBusyRetry(
        () => db.insert('sync_meta', {
          'key': key,
          'value': value,
        }, conflictAlgorithm: ConflictAlgorithm.replace),
      );
    }
  }

  Future<void> close() async {
    await _fallbackWrites;
    await _db?.close();
    _db = null;
    _initialized = false;
  }

  Future<LocalErpSnapshot> loadAll() async {
    final db = _db;
    if (db == null) {
      return _loadFromFallback();
    }

    final prodRows = await db.query('products', orderBy: 'updated_at DESC');
    final pkgRows = await db.query('packages', orderBy: 'updated_at DESC');
    final billRows = await db.query('bills', orderBy: 'updated_at DESC');
    final appRows = await db.query('approvals', orderBy: 'updated_at DESC');
    final remRows = await db.query(
      'supplier_reminders',
      orderBy: 'updated_at DESC',
    );
    final custRows = await db.query('customers', orderBy: 'updated_at DESC');
    final supRows = await db.query('suppliers', orderBy: 'updated_at DESC');
    final expRows = await db.query('expenses', orderBy: 'updated_at DESC');
    final metaRows = await db.query('sync_meta');

    int pending = 0;
    final dirty = <String>{};
    for (final row in metaRows) {
      final key = row['key']?.toString();
      final val = row['value']?.toString() ?? '';
      if (key == 'pending_sync_changes') {
        pending = int.tryParse(val) ?? 0;
      } else if (key == 'dirty_collections' && val.isNotEmpty) {
        final decoded = jsonDecode(val);
        if (decoded is List) {
          dirty.addAll(decoded.map((e) => e.toString()));
        }
      }
    }

    return LocalErpSnapshot(
      products: prodRows
          .map(
            (r) => ProductItem.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      packages: pkgRows
          .map(
            (r) => CustomPackageBundle.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      bills: billRows
          .map(
            (r) => SaleBill.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      approvals: appRows
          .map(
            (r) => ReturnApprovalRequest.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      reminders: remRows
          .map(
            (r) => SupplierPaymentReminder.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      customers: custRows
          .map(
            (r) => CustomerRecord.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      suppliers: supRows
          .map(
            (r) => SupplierRecord.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      expenses: expRows
          .map(
            (r) => ShopExpense.fromMap(
              Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
            ),
          )
          .toList(),
      pendingSyncChanges: pending,
      dirtyCollections: dirty,
    );
  }

  LocalErpSnapshot _loadFromFallback() {
    if (_fallbackFile == null && !_webMode) return const LocalErpSnapshot();
    List<Map<String, dynamic>> readList(String key) {
      final raw = _fallbackData[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    final pending =
        (_fallbackData['pending_sync_changes'] as num?)?.toInt() ?? 0;
    final dirtyRaw = _fallbackData['dirty_collections'];
    final dirty = <String>{
      if (dirtyRaw is List) ...dirtyRaw.map((e) => e.toString()),
    };

    return LocalErpSnapshot(
      products: readList('products').map(ProductItem.fromMap).toList(),
      packages: readList('packages').map(CustomPackageBundle.fromMap).toList(),
      bills: readList('bills').map(SaleBill.fromMap).toList(),
      approvals: readList('approvals')
          .map(ReturnApprovalRequest.fromMap)
          .toList(),
      reminders: readList('supplier_reminders')
          .map(SupplierPaymentReminder.fromMap)
          .toList(),
      customers: readList('customers').map(CustomerRecord.fromMap).toList(),
      suppliers: readList('suppliers').map(SupplierRecord.fromMap).toList(),
      expenses: readList('expenses').map(ShopExpense.fromMap).toList(),
      pendingSyncChanges: pending,
      dirtyCollections: dirty,
    );
  }

  Future<void> upsertProduct(ProductItem item) =>
      _upsert('products', item.id, item.toMap());

  Future<void> deleteProductsAndPackages({
    required Set<String> productIds,
    required Set<String> packageIds,
  }) async {
    final db = _db;
    if (db != null) {
      await _withBusyRetry(
        () => db.transaction((txn) async {
          for (final id in productIds) {
            await txn.delete('products', where: 'id = ?', whereArgs: [id]);
          }
          for (final id in packageIds) {
            await txn.delete('packages', where: 'id = ?', whereArgs: [id]);
          }
        }),
      );
      return;
    }
    if (_fallbackFile == null && !_webMode) return;
    final next = Map<String, dynamic>.from(_fallbackData);
    for (final table in ['products', 'packages']) {
      final ids = table == 'products' ? productIds : packageIds;
      next[table] = ((_fallbackData[table] as List?) ?? [])
          .where((row) => row is Map && !ids.contains(row['id']?.toString()))
          .toList();
    }
    _fallbackData = next;
    await _flushFallback();
  }

  Future<void> upsertPackage(CustomPackageBundle pkg) =>
      _upsert('packages', pkg.id, pkg.toMap());

  Future<void> deletePackage(String id) async {
    final db = _db;
    if (db == null) {
      if (_fallbackFile == null && !_webMode) return;
      final list =
          (_fallbackData['packages'] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[];
      list.removeWhere((e) => e['id']?.toString() == id);
      _fallbackData['packages'] = list;
      await _flushFallback();
      return;
    }
    await _withBusyRetry(
      () => db.delete('packages', where: 'id = ?', whereArgs: [id]),
    );
  }

  Future<void> upsertBill(SaleBill bill) =>
      _upsert('bills', bill.id, bill.toMap());

  Future<void> upsertApproval(ReturnApprovalRequest req) =>
      _upsert('approvals', req.id, req.toMap());

  Future<void> upsertReminder(SupplierPaymentReminder rem) =>
      _upsert('supplier_reminders', rem.id, rem.toMap());

  Future<void> upsertCustomer(CustomerRecord customer) =>
      _upsert('customers', customer.id, customer.toMap());

  Future<void> upsertSupplier(SupplierRecord supplier) =>
      _upsert('suppliers', supplier.id, supplier.toMap());

  Future<void> deleteSupplier(String id) async {
    final db = _db;
    if (db == null) {
      if (_fallbackFile == null && !_webMode) return;
      final list =
          (_fallbackData['suppliers'] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[];
      list.removeWhere((e) => e['id']?.toString() == id);
      _fallbackData['suppliers'] = list;
      await _flushFallback();
      return;
    }
    await _withBusyRetry(
      () => db.delete('suppliers', where: 'id = ?', whereArgs: [id]),
    );
  }

  Future<void> setSyncMeta({
    required int pendingSyncChanges,
    required Set<String> dirtyCollections,
  }) async {
    final db = _db;
    if (db == null) {
      if (_fallbackFile == null && !_webMode) return;
      _fallbackData['pending_sync_changes'] = pendingSyncChanges;
      _fallbackData['dirty_collections'] = dirtyCollections.toList();
      await _flushFallback();
      return;
    }

    await _withBusyRetry(
      () => db.transaction((txn) async {
        await txn.insert('sync_meta', {
          'key': 'pending_sync_changes',
          'value': '$pendingSyncChanges',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.insert('sync_meta', {
          'key': 'dirty_collections',
          'value': jsonEncode(dirtyCollections.toList()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }),
    );
  }

  Future<void> replaceAll({
    required List<ProductItem> products,
    required List<CustomPackageBundle> packages,
    required List<SaleBill> bills,
    required List<ReturnApprovalRequest> approvals,
    required List<SupplierPaymentReminder> reminders,
    required List<CustomerRecord> customers,
    required List<SupplierRecord> suppliers,
    List<ShopExpense> expenses = const [],
    int? pendingSyncChanges,
    Set<String>? dirtyCollections,
  }) async {
    final db = _db;
    if (db == null) {
      if (_fallbackFile == null && !_webMode) return;
      _fallbackData['products'] = products.map((e) => e.toMap()).toList();
      _fallbackData['packages'] = packages.map((e) => e.toMap()).toList();
      _fallbackData['bills'] = bills.map((e) => e.toMap()).toList();
      _fallbackData['approvals'] = approvals.map((e) => e.toMap()).toList();
      _fallbackData['supplier_reminders'] = reminders
          .map((e) => e.toMap())
          .toList();
      _fallbackData['customers'] = customers.map((e) => e.toMap()).toList();
      _fallbackData['suppliers'] = suppliers.map((e) => e.toMap()).toList();
      _fallbackData['expenses'] = expenses.map((e) => e.toMap()).toList();
      if (pendingSyncChanges != null)
        _fallbackData['pending_sync_changes'] = pendingSyncChanges;
      if (dirtyCollections != null)
        _fallbackData['dirty_collections'] = dirtyCollections.toList();
      await _flushFallback();
      return;
    }

    await _withBusyRetry(
      () => db.transaction((txn) async {
        if (pendingSyncChanges != null) {
          await txn.insert('sync_meta', {
            'key': 'pending_sync_changes',
            'value': '$pendingSyncChanges',
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        if (dirtyCollections != null) {
          await txn.insert('sync_meta', {
            'key': 'dirty_collections',
            'value': jsonEncode(dirtyCollections.toList()),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await _replaceTable(
          txn,
          'products',
          products.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'packages',
          packages.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'bills',
          bills.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'approvals',
          approvals.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'supplier_reminders',
          reminders.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'customers',
          customers.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'suppliers',
          suppliers.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
        await _replaceTable(
          txn,
          'expenses',
          expenses.map((e) => MapEntry(e.id, e.toMap())).toList(),
        );
      }),
    );
  }

  Future<void> _replaceTable(
    Transaction txn,
    String table,
    List<MapEntry<String, Map<String, dynamic>>> entries,
  ) async {
    await txn.delete(table);
    final baseTs = DateTime.now().millisecondsSinceEpoch;
    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      await txn.insert(table, {
        'id': e.key,
        'data': jsonEncode(e.value),
        'updated_at': baseTs - i,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> _upsert(
    String table,
    String id,
    Map<String, dynamic> map,
  ) async {
    final db = _db;
    if (db == null) {
      if (_fallbackFile == null && !_webMode) return;
      final list =
          (_fallbackData[table] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[];
      list.removeWhere((e) => e['id']?.toString() == id);
      list.insert(0, map);
      _fallbackData[table] = list;
      await _flushFallback();
      return;
    }
    await _withBusyRetry(
      () => db.insert(table, {
        'id': id,
        'data': jsonEncode(map),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace),
    );
  }

  /// Gently checkpoints the SQLite WAL during long shifts without blocking reads/writes.
  Future<void> checkpoint() async {
    final db = _db;
    if (db == null) return;
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(PASSIVE)');
    } catch (_) {}
  }
}
