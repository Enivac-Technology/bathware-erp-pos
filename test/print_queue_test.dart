import 'dart:convert';
import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/services/print_queue_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';

SaleBill _sampleBill({String id = 'B-1024', String invoiceNo = 'INV-1024'}) =>
    SaleBill(
      id: id,
      invoiceNo: invoiceNo,
      createdAt: DateTime(2026, 12, 2, 16, 30),
      cashierName: 'Owner',
      grandTotal: 12500,
      paidAmount: 12500,
      lines: const [
        BillLineItem(
          productId: 'P1',
          sku: 'TAP-01',
          name: 'Basin Mixer Chrome',
          quantity: 1,
          unitPrice: 12500,
        ),
      ],
    );

class _FakeCloudPrintQueue {
  final Map<String, Map<String, dynamic>> docs = {};

  Future<dynamic> handle(
    String method,
    Uri uri,
    Map<String, dynamic>? body,
    String? token,
  ) async {
    if (uri.host == 'identitytoolkit.googleapis.com') {
      return {
        'localId': 'dev-1',
        'refreshToken': 'refresh-1',
        'idToken': 'token-1',
        'expiresIn': '3600',
      };
    }
    expect(token, 'token-1');
    if (uri.path.endsWith(':commit')) {
      final writes = (body!['writes'] as List).cast<Map<String, dynamic>>();
      for (final write in writes) {
        final update = Map<String, dynamic>.from(write['update'] as Map);
        final name = update['name'] as String;
        final id = name.split('/').last;
        final fields = Map<String, dynamic>.from(update['fields'] as Map);
        final existing = docs[id] != null
            ? Map<String, dynamic>.from(docs[id]!['fields'] as Map)
            : <String, dynamic>{};
        existing.addAll(fields);
        final transforms = write['updateTransforms'] as List? ?? const [];
        for (final t in transforms) {
          final tm = Map<String, dynamic>.from(t as Map);
          existing[tm['fieldPath'] as String] = {
            'timestampValue': DateTime.now().toUtc().toIso8601String(),
          };
        }
        docs[id] = {'name': name, 'fields': existing};
      }
      return {'writeResults': []};
    }
    if (uri.path.endsWith(':runQuery')) {
      return [
        for (final doc in docs.values)
          if ((doc['fields'] as Map)['status']?['stringValue'] == 'pending')
            {'document': doc},
      ];
    }
    if (method == 'GET') {
      final id = uri.pathSegments.last;
      return docs[id] ?? <String, dynamic>{};
    }
    throw StateError('Unexpected request $method $uri');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await StationPrinterConfig.load(LocalDbService.disabled());
    await InvoiceLetterheadConfig.load(LocalDbService.disabled());
  });

  test('StationPrinterConfig persists terminal role, default printer, and auto print', () async {
    final folder = await Directory.systemTemp.createTemp('erp_station_cfg_');
    var storage = LocalDbService.atDirectory(folder);
    try {
      await storage.init();
      await StationPrinterConfig.load(storage);
      expect(StationPrinterConfig.isPrinterTerminal, isTrue);
      expect(StationPrinterConfig.defaultPrinterName, '');
      expect(StationPrinterConfig.autoSilentPrint, isTrue);

      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: 'MHT-L80G',
        labelPrinterName: 'XP-365B',
        silentAutoPrint: false,
      );
      await storage.close();

      await StationPrinterConfig.load(LocalDbService.disabled());
      storage = LocalDbService.atDirectory(folder);
      await storage.init();
      await StationPrinterConfig.load(storage);
      expect(StationPrinterConfig.isPrinterTerminal, isFalse);
      expect(StationPrinterConfig.defaultPrinterName, 'MHT-L80G');
      expect(StationPrinterConfig.defaultLabelPrinterName, 'XP-365B');
      expect(StationPrinterConfig.autoSilentPrint, isFalse);
    } finally {
      await storage.close();
      await folder.delete(recursive: true);
    }
  });

  test('Owner enqueues pending bill, Cashier notifies + silent prints once + marks printed', () async {
    final cloud = _FakeCloudPrintQueue();
    final ownerDir = await Directory.systemTemp.createTemp('erp_owner_pq_');
    final cashierDir = await Directory.systemTemp.createTemp('erp_cashier_pq_');
    final ownerDb = LocalDbService.atDirectory(ownerDir);
    final cashierDb = LocalDbService.atDirectory(cashierDir);
    await ownerDb.init();
    await cashierDb.init();

    final ownerStore = ErpStore.withLocalDb(
      ownerDb,
      printQueue: PrintQueueService(transport: cloud.handle),
    );
    var printedCount = 0;
    String? printedPrinter;
    final notifications = <String>[];
    final cashierStore = ErpStore.withLocalDb(
      cashierDb,
      printQueue: PrintQueueService(transport: cloud.handle),
      listPrintersDelegate: () async => [
        const Printer(
          url: 'MHT_URL',
          name: 'MHT-L80G',
          isAvailable: true,
        ),
      ],
      printBillDelegate: (bill, letterhead, {printer}) async {
        printedCount++;
        printedPrinter = printer?.name;
        return true;
      },
      notifyPrintJobDelegate: ({required title, required body}) async {
        notifications.add('$title | $body');
        return true;
      },
    );

    try {
      await ownerStore.init();
      await cashierStore.init();

      // 1. Owner upstairs sends bill
      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      final bill = _sampleBill();
      final sent = await ownerStore.sendBillToCashierPrinter(bill);
      expect(sent.status, 'pending');
      expect(ownerStore.latestPrintJobForBill(bill.id)?.isPending, isTrue);
      expect(cloud.docs.length, 1);
      final storedFields = Map<String, dynamic>.from(
        cloud.docs[sent.id]!['fields'] as Map,
      );
      expect(storedFields['bill_id']?['stringValue'], bill.id);
      expect(storedFields['bill_number']?['stringValue'], bill.invoiceNo);
      expect(storedFields['status']?['stringValue'], 'pending');
      expect(storedFields['created_at']?['timestampValue'], isNotEmpty);
      expect(
        jsonDecode(storedFields['bill_payload']!['stringValue'] as String)['id'],
        bill.id,
      );

      // 2. Cashier downstairs receives, notifies, silent-prints, and marks printed
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: 'MHT-L80G',
        silentAutoPrint: true,
        storageOverride: cashierDb,
      );
      await cashierStore.pollPrintQueueOnce();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(notifications, hasLength(1));
      expect(notifications.single, contains('New Bill #INV-1024'));
      expect(printedCount, 1);
      expect(printedPrinter, 'MHT-L80G');
      expect(
        cloud.docs[sent.id]!['fields']['status']['stringValue'],
        'printed',
      );
      expect(cashierStore.incomingPrintJobs.single.isPrinted, isTrue);

      // Subsequent poll must not duplicate prints
      await cashierStore.pollPrintQueueOnce();
      expect(printedCount, 1);

      // 3. Owner polls status and sees Printed ✓
      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      await ownerStore.pollPrintQueueOnce();
      expect(ownerStore.latestPrintJobForBill(bill.id)?.isPrinted, isTrue);
      expect(
        ownerStore.latestPrintJobForBill(bill.id)?.printerName,
        'MHT-L80G',
      );
    } finally {
      ownerStore.dispose();
      cashierStore.dispose();
      await ownerDb.close();
      await cashierDb.close();
      await ownerDir.delete(recursive: true);
      await cashierDir.delete(recursive: true);
    }
  });

  test('Cashier auto-prints to physical Canon printer even when defaultPrinterName is blank and Windows default is PDF', () async {
    final cloud = _FakeCloudPrintQueue();
    final ownerDir = await Directory.systemTemp.createTemp('erp_owner_auto_');
    final cashierDir = await Directory.systemTemp.createTemp('erp_cashier_auto_');
    final ownerDb = LocalDbService.atDirectory(ownerDir);
    final cashierDb = LocalDbService.atDirectory(cashierDir);
    await ownerDb.init();
    await cashierDb.init();

    final ownerStore = ErpStore.withLocalDb(
      ownerDb,
      printQueue: PrintQueueService(transport: cloud.handle),
    );
    String? printedPrinter;
    final cashierStore = ErpStore.withLocalDb(
      cashierDb,
      printQueue: PrintQueueService(transport: cloud.handle),
      listPrintersDelegate: () async => [
        const Printer(
          url: 'PDF_URL',
          name: 'Microsoft Print to PDF',
          isDefault: true,
          isAvailable: true,
        ),
        const Printer(
          url: 'CANON_URL',
          name: 'Canon LBP6030',
          isDefault: false,
          isAvailable: true,
        ),
      ],
      printBillDelegate: (bill, letterhead, {printer}) async {
        printedPrinter = printer?.name;
        return true;
      },
      notifyPrintJobDelegate: ({required title, required body}) async => true,
    );

    try {
      await ownerStore.init();
      await cashierStore.init();
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      final bill = _sampleBill(id: 'B-2099', invoiceNo: 'INV-2099');
      await ownerStore.sendBillToCashierPrinter(bill);

      // Sender PC must NOT steal/print its own remote job!
      await ownerStore.pollPrintQueueOnce();
      expect(ownerStore.incomingPrintJobs, isEmpty);

      // Cashier PC skips virtual PDF printer and auto-prints to physical Canon LBP6030!
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: cashierDb,
      );
      await cashierStore.pollPrintQueueOnce();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(printedPrinter, 'Canon LBP6030');
      expect(cashierStore.incomingPrintJobs.single.isPrinted, isTrue);
    } finally {
      ownerStore.dispose();
      cashierStore.dispose();
      await ownerDb.close();
      await cashierDb.close();
      await ownerDir.delete(recursive: true);
      await cashierDir.delete(recursive: true);
    }
  });

  test('Owner upstairs sends remote barcode labels -> Cashier prefers Thermal Label Printer and advances sequence', () async {
    final cloud = _FakeCloudPrintQueue();
    final ownerDir = await Directory.systemTemp.createTemp('erp_owner_lbl_');
    final cashierDir = await Directory.systemTemp.createTemp('erp_cashier_lbl_');
    final ownerDb = LocalDbService.atDirectory(ownerDir);
    final cashierDb = LocalDbService.atDirectory(cashierDir);
    await ownerDb.init();
    await cashierDb.init();

    final ownerStore = ErpStore.withLocalDb(
      ownerDb,
      printQueue: PrintQueueService(transport: cloud.handle),
    );
    var labelsPrintCalls = 0;
    int? printedLabelCount;
    int? printedStartSeq;
    String? labelPrinterName;
    final notifications = <String>[];
    final cashierStore = ErpStore.withLocalDb(
      cashierDb,
      printQueue: PrintQueueService(transport: cloud.handle),
      listPrintersDelegate: () async => [
        const Printer(
          url: 'CANON_URL',
          name: 'Canon LBP6030',
          isDefault: true,
          isAvailable: true,
        ),
        const Printer(
          url: 'MHT_URL',
          name: 'MHT-L80G',
          isDefault: false,
          isAvailable: true,
        ),
      ],
      printLabelsDelegate: ({
        required product,
        required batch,
        required count,
        required startSequence,
        bool boxMode = false,
        Printer? printer,
      }) async {
        labelsPrintCalls++;
        printedLabelCount = count;
        printedStartSeq = startSequence;
        labelPrinterName = printer?.name;
        return true;
      },
      notifyPrintJobDelegate: ({required title, required body}) async {
        notifications.add('$title | $body');
        return true;
      },
    );

    try {
      await ownerStore.init();
      await cashierStore.init();
      final added = ownerStore.addProduct(
        sku: 'TILE-6060',
        name: 'Calacatta Tile',
        category: ProductCategory.tile,
        unitPrice: 2400,
        costPrice: 1750,
        stockQty: 20,
        minStockLevel: 5,
        location: 'Rack T1',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TILE-6060',
        tileSize: '60x60 cm',
      );
      cashierStore.addProduct(
        sku: 'TILE-6060',
        name: 'Calacatta Tile',
        category: ProductCategory.tile,
        unitPrice: 2400,
        costPrice: 1750,
        stockQty: 20,
        minStockLevel: 5,
        location: 'Rack T1',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TILE-6060',
        tileSize: '60x60 cm',
      );

      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      final startSeq = added.lastLabelSequence + 1;
      final sent = await ownerStore.sendLabelsToCashierPrinter(
        product: added,
        batch: added.batches.single,
        count: 6,
        startSequence: startSeq,
        boxMode: false,
      );
      expect(sent.isLabelJob, isTrue);
      expect(sent.tryParseBill(), isNull);
      expect(sent.displayTitle, contains('TILE-6060 x6'));
      // Buying / cost prices must never be written into cloud print_queue payloads.
      final payloadJson = jsonDecode(sent.billPayload) as Map<String, dynamic>;
      expect((payloadJson['product'] as Map)['costPrice'], 0.0);
      expect((payloadJson['batch'] as Map)['buyingPrice'], 0.0);
      expect(
        ownerStore.products.firstWhere((p) => p.id == added.id).lastLabelSequence,
        startSeq + 5,
      );

      // Cashier has defaultPrinterName set to Canon LBP6030 for A5 bills,
      // but label jobs auto-prefer the thermal printer MHT-L80G!
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: 'Canon LBP6030',
        labelPrinterName: '',
        silentAutoPrint: true,
        storageOverride: cashierDb,
      );
      await cashierStore.pollPrintQueueOnce();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(labelsPrintCalls, 1);
      expect(printedLabelCount, 6);
      expect(printedStartSeq, startSeq);
      expect(labelPrinterName, 'MHT-L80G');
      expect(notifications.single, contains('New Barcode Labels'));
      expect(cashierStore.incomingPrintJobs.single.isPrinted, isTrue);

      // Poll from upstairs sees printed confirmation
      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      await ownerStore.pollPrintQueueOnce();
      expect(
        ownerStore.latestPrintJobForLabels(added.id, added.batches.single.id)?.isPrinted,
        isTrue,
      );
      expect(ownerStore.remotePrintStatusMessage, contains('printed by Cashier'));
    } finally {
      ownerStore.dispose();
      cashierStore.dispose();
      await ownerDb.close();
      await cashierDb.close();
      await ownerDir.delete(recursive: true);
      await cashierDir.delete(recursive: true);
    }
  });

  test('remote labels NEVER print on 80mm Xprinter receipt printer and invoices NEVER pick label printer', () async {
    final cloud = _FakeCloudPrintQueue();
    final ownerDir = await Directory.systemTemp.createTemp('erp_xp_owner_');
    final cashierDir = await Directory.systemTemp.createTemp('erp_xp_cashier_');
    final ownerDb = LocalDbService.atDirectory(ownerDir);
    final cashierDb = LocalDbService.atDirectory(cashierDir);
    await ownerDb.init();
    await cashierDb.init();

    var hasDedicatedLabelPrinter = false;
    String? printedBillPrinter;
    String? printedLabelPrinter;

    final ownerStore = ErpStore.withLocalDb(
      ownerDb,
      printQueue: PrintQueueService(transport: cloud.handle),
    );
    final cashierStore = ErpStore.withLocalDb(
      cashierDb,
      printQueue: PrintQueueService(transport: cloud.handle),
      listPrintersDelegate: () async => [
        const Printer(
          url: 'XPRINTER_URL',
          name: 'Xprinter XP-80C',
          isDefault: true,
          isAvailable: true,
        ),
        const Printer(
          url: 'CANON_URL',
          name: 'Canon LBP6030',
          isDefault: false,
          isAvailable: true,
        ),
        if (hasDedicatedLabelPrinter)
          const Printer(
            url: 'LABEL_URL',
            name: 'XP-365B Label Printer',
            isDefault: false,
            isAvailable: true,
          ),
      ],
      printBillDelegate: (bill, lh, {Printer? printer}) async {
        printedBillPrinter = printer?.name;
        return true;
      },
      printLabelsDelegate: ({
        required product,
        required batch,
        required count,
        required startSequence,
        bool boxMode = false,
        Printer? printer,
      }) async {
        printedLabelPrinter = printer?.name;
        return true;
      },
      notifyPrintJobDelegate: ({required title, required body}) async => true,
    );

    try {
      await ownerStore.init();
      await cashierStore.init();

      final prod = ownerStore.addProduct(
        sku: 'XP-01',
        name: 'Wall Tile',
        category: ProductCategory.tile,
        unitPrice: 1200,
        costPrice: 800,
        stockQty: 10,
        minStockLevel: 2,
        location: 'Store',
        itemsPerBox: 4,
        boxBarcode: 'BOX-XP-01',
        tileSize: '2x2 ft',
      );
      final bill = SaleBill(
        id: 'B-XP-1',
        invoiceNo: 'INV-XP-1',
        createdAt: DateTime(2026, 12, 15, 14),
        cashierName: 'Admin',
        grandTotal: 1200,
        paidAmount: 1200,
        lines: [
          BillLineItem(
            productId: prod.id,
            sku: prod.sku,
            name: prod.name,
            quantity: 1,
            unitPrice: 1200,
          ),
        ],
      );

      // Even if defaultLabelPrinterName accidentally saved Xprinter XP-80C
      // and defaultPrinterName is Xprinter XP-80C, labels MUST NOT go to Xprinter!
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: 'Xprinter XP-80C',
        labelPrinterName: 'Xprinter XP-80C',
        silentAutoPrint: true,
        storageOverride: cashierDb,
      );

      await StationPrinterConfig.save(
        printerTerminal: false,
        printerName: '',
        silentAutoPrint: true,
        storageOverride: ownerDb,
      );
      await ownerStore.sendLabelsToCashierPrinter(
        product: prod,
        batch: prod.batches.single,
        count: 2,
        startSequence: 1,
      );

      // Pass 1a: Dedicated label printer unplugged -> labels blocked cleanly (never spit Xprinter roll)
      await StationPrinterConfig.save(
        printerTerminal: true,
        printerName: 'Xprinter XP-80C',
        labelPrinterName: 'Xprinter XP-80C',
        silentAutoPrint: true,
        storageOverride: cashierDb,
      );
      await cashierStore.pollPrintQueueOnce();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(printedLabelPrinter, isNull);
      expect(cashierStore.remotePrintStatusIsError, isTrue);

      // Pass 1b: Invoice prints cleanly on Xprinter XP-80C without picking label printer
      await ownerStore.sendBillToCashierPrinter(bill);
      await cashierStore.pollPrintQueueOnce();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(printedBillPrinter, 'Xprinter XP-80C');
      expect(printedLabelPrinter, isNull);

      // Pass 2: Connect dedicated Label Printer -> label job routes ONLY to XP-365B Label Printer!
      hasDedicatedLabelPrinter = true;
      final labelJob = cashierStore.incomingPrintJobs.firstWhere(
        (j) => j.isLabelJob,
      );
      final ok = await cashierStore.printIncomingJob(labelJob);
      expect(ok, isTrue);
      expect(printedLabelPrinter, 'XP-365B Label Printer');
    } finally {
      ownerStore.dispose();
      cashierStore.dispose();
      await ownerDb.close();
      await cashierDb.close();
      await ownerDir.delete(recursive: true);
      await cashierDir.delete(recursive: true);
    }
  });
}
