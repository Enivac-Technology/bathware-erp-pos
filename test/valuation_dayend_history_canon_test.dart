import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/admin_dashboard_screen.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/services/day_end_summary_service.dart';
import 'package:bathware_shop_erp/services/invoice_print_service.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart' show Printer;

String _pdfContents(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final result = StringBuffer(raw);
  for (final match in RegExp(
    r'<<(.*?)>>\s*stream\r?\n',
    dotAll: true,
  ).allMatches(raw)) {
    if (!match[1]!.contains('/FlateDecode')) continue;
    final length = RegExp(r'/Length\s+(\d+)').firstMatch(match[1]!);
    if (length == null) continue;
    final data = bytes.sublist(match.end, match.end + int.parse(length[1]!));
    result.write(latin1.decode(zlib.decode(data)));
  }
  return result.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('net.nfet.printing');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<dynamic> nativeCallback(
    String method,
    Map<String, dynamic> arguments,
  ) {
    final reply = Completer<dynamic>();
    messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall(method, arguments)),
      (data) => reply.complete(codec.decodeEnvelope(data!)),
    );
    return reply.future;
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    StationPrinterConfig.canonDoubleCopy = false;
    InvoiceLetterheadConfig.hideStockFromCashier = false;
  });

  test(
    'Stock valuation splits Total vs Tiles vs Bathware/Hardware and scales consistently in Tax Demo 8899',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);

      store.addProduct(
        sku: 'TL-01',
        name: 'Rock Atlas 2x2',
        category: ProductCategory.tile,
        unitPrice: 1000,
        costPrice: 700,
        stockQty: 100,
        minStockLevel: 10,
        location: 'Store',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TL-01',
        tileSize: '2x2 ft',
      );
      store.addProduct(
        sku: 'TL-02',
        name: 'Unpriced Tile 2x4',
        category: ProductCategory.tile,
        unitPrice: 0,
        costPrice: 0,
        stockQty: 20,
        minStockLevel: 2,
        location: 'Store',
        itemsPerBox: 2,
        boxBarcode: 'BOX-TL-02',
        tileSize: '2x4 ft',
      );
      store.addProduct(
        sku: 'BW-01',
        name: 'Basin Mixer',
        category: ProductCategory.bathware,
        unitPrice: 5000,
        costPrice: 3000,
        stockQty: 10,
        minStockLevel: 2,
        location: 'Rack A',
        itemsPerBox: 1,
        boxBarcode: 'BOX-BW-01',
      );
      store.addProduct(
        sku: 'HW-01',
        name: 'Tile Spacer Pack',
        category: ProductCategory.hardware,
        unitPrice: 500,
        costPrice: 300,
        stockQty: 20,
        minStockLevel: 5,
        location: 'Rack B',
        itemsPerBox: 1,
        boxBarcode: 'BOX-HW-01',
      );

      // Normal Admin sees 100% real totals
      expect(store.tileStockRetailValue, 100000);
      expect(store.tileStockCostValue, 70000);
      expect(store.bathwareStockRetailValue, 50000);
      expect(store.hardwareStockRetailValue, 10000);
      expect(store.otherStockRetailValue, 60000);
      expect(store.otherStockCostValue, 36000);
      expect(store.inventoryRetailValue, 160000);
      expect(store.inventoryCostValue, 106000);
      expect(store.tileStockPieces, 120);
      expect(store.otherStockPieces, 30);
      expect(store.unpricedTileCount, 1);

      // Tax Demo Admin (PIN 8899) scales stock & valuation consistently (50%)
      store.loginToTaxDemo();
      expect(store.isTaxDemo, isTrue);
      expect(store.tileStockPieces, 60);
      expect(store.otherStockPieces, 15);
      expect(store.tileStockRetailValue, 50000);
      expect(store.otherStockRetailValue, 30000);
      expect(store.inventoryRetailValue, 80000);
      expect(store.inventoryCostValue, 53000);
    },
  );

  test(
    'DayEndSummaryService computes exact cash drawer, credit collections, returns, expenses, and builds printable A5 & 80mm PDFs',
    () async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      store.isAuthenticated = true;
      store.currentRole = UserRole.admin;
      store.currentUserName = 'Owner';

      final today = DateTime.now();
      final yesterday = today.subtract(const Duration(days: 1));
      final p = store.addProduct(
        sku: 'BW-10',
        name: 'Rain Shower',
        category: ProductCategory.bathware,
        unitPrice: 10000,
        costPrice: 6000,
        stockQty: 20,
        minStockLevel: 2,
        location: 'A1',
        itemsPerBox: 1,
        boxBarcode: 'BOX-BW-10',
      );

      // Today cash bill: Rs. 10,000
      store.bills.add(
        SaleBill(
          id: 'B-CASH',
          invoiceNo: 'INV-1001',
          createdAt: today,
          cashierName: 'Cashier A',
          grandTotal: 10000,
          paidAmount: 10000,
          lines: [
            BillLineItem(
              productId: p.id,
              sku: p.sku,
              name: p.name,
              quantity: 1,
              unitPrice: 10000,
            ),
          ],
        ),
      );

      // Today credit bill: Rs. 20,000, initial paid Rs. 5,000, balance Rs. 15,000
      store.bills.add(
        SaleBill(
          id: 'B-CRED',
          invoiceNo: 'INV-1002',
          createdAt: today,
          cashierName: 'Cashier B',
          grandTotal: 20000,
          paidAmount: 5000,
          initialPaymentAmount: 5000,
          isCreditBill: true,
          lines: [
            BillLineItem(
              productId: p.id,
              sku: p.sku,
              name: p.name,
              quantity: 2,
              unitPrice: 10000,
            ),
          ],
        ),
      );

      // Yesterday's credit bill with Rs. 3,000 collected TODAY and Rs. 1,000 return TODAY
      store.bills.add(
        SaleBill(
          id: 'B-OLD',
          invoiceNo: 'INV-0999',
          createdAt: yesterday,
          cashierName: 'Cashier A',
          grandTotal: 15000,
          paidAmount: 8000,
          initialPaymentAmount: 5000,
          isCreditBill: true,
          creditPayments: [
            CustomerCreditPaymentEntry(
              id: 'PAY-1',
              amount: 3000,
              paidAt: today,
              recordedBy: 'Cashier A',
            ),
          ],
          returns: [
            ProductReturnRecord(
              id: 'RET-1',
              returnedAt: today,
              processedBy: 'Cashier A',
              reason: 'Customer return',
              totalRefund: 1000,
              items: [
                ReturnedLineEntry(
                  productId: p.id,
                  sku: p.sku,
                  name: p.name,
                  quantity: 1,
                  refundAmount: 1000,
                ),
              ],
            ),
          ],
          lines: [
            BillLineItem(
              productId: p.id,
              sku: p.sku,
              name: p.name,
              quantity: 2,
              unitPrice: 7500,
            ),
          ],
        ),
      );

      // Daily shop expense today: Rs. 1,500
      store.addExpense(
        title: 'Lunch & Tea',
        category: 'Staff',
        amount: 1500,
        date: today,
      );

      // Admin summary includes profit
      final adminSummary = DayEndSummaryService.build(store, date: today);
      expect(adminSummary.completedBillsCount, 2);
      expect(adminSummary.cashBillsCount, 1);
      expect(adminSummary.creditBillsCount, 1);
      expect(adminSummary.totalSalesRevenue, 30000);
      expect(adminSummary.cashBillsTotal, 10000);
      expect(adminSummary.creditBillsTotal, 20000);
      expect(adminSummary.creditInitialPayments, 5000);
      expect(adminSummary.creditCollectionsLater, 3000);
      expect(adminSummary.totalCashCollected, 18000);
      expect(adminSummary.newCreditOutstanding, 15000);
      expect(adminSummary.totalReturnsRefunds, 1000);
      expect(adminSummary.totalExpenses, 1500);
      expect(adminSummary.netCashInDrawer, 15500); // 18000 - 1000 - 1500
      expect(adminSummary.includeAdminProfit, isTrue);
      // Per-invoice cost & profit check: INV-1001 (10000 - 6000 = 4000), INV-1002 (20000 - 12000 = 8000)
      expect(adminSummary.billDetailsForDay, hasLength(2));
      expect(adminSummary.billDetailsForDay[0].cost, 6000);
      expect(adminSummary.billDetailsForDay[0].profit, 4000);
      expect(adminSummary.billDetailsForDay[1].cost, 12000);
      expect(adminSummary.billDetailsForDay[1].profit, 8000);
      expect(adminSummary.totalCostOfGoods, 18000);
      expect(adminSummary.grossProfit, 12000);
      expect(adminSummary.netProfit, 10500);

      // Cashier summary hides profit
      store.currentRole = UserRole.cashier;
      final cashierSummary = DayEndSummaryService.build(store, date: today);
      expect(cashierSummary.includeAdminProfit, isFalse);
      expect(cashierSummary.netCashInDrawer, 15500);

      // Build full-detail Admin Canon Final Day-End PDF (includes per-invoice Cost & Profit)
      final a5Pdf = await DayEndSummaryService.buildA5Pdf(
        adminSummary,
        InvoiceLetterheadConfig.defaults,
      );
      final a5Text = _pdfContents(a5Pdf);
      expect(a5Text, contains('DAY-END'));
      expect(a5Text, contains('15,500.00'));
      expect(a5Text, contains('INV-1001'));
      expect(a5Text, contains('INV-1002'));
      expect(a5Text, contains('INV-0999'));
      expect(a5Text, contains('Lunch'));
      expect(a5Text, contains('Customer'));
      expect(a5Text, contains('Profit'));
      expect(a5Text, contains('4,000'));
      expect(a5Text, contains('8,000'));
      expect(a5Text, contains('10,500.00'));
      expect(a5Text, contains('Rain'));

      // Cashier Canon PDF must NEVER leak Cost or Profit columns!
      final cashierA5Pdf = await DayEndSummaryService.buildA5Pdf(
        cashierSummary,
        InvoiceLetterheadConfig.defaults,
      );
      final cashierA5Text = _pdfContents(cashierA5Pdf);
      expect(cashierA5Text, contains('INV-1001'));
      expect(cashierA5Text, isNot(contains('Profit')));
      expect(cashierA5Text, isNot(contains('COGS')));

      // printOnCanon targets Canon F166400 directly with full detailed report
      Uint8List? canonDayEndPdf;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listPrinters') {
          return [
            {
              'name': 'Xprinter XP-80C',
              'url': 'XP80',
              'default': true,
              'available': true,
            },
            {
              'name': 'Canon F166400',
              'url': 'CANON-F166',
              'available': true,
            },
          ];
        }
        expect(call.method, 'printPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['printer'], 'CANON-F166');
        canonDayEndPdf =
            await nativeCallback('onLayout', {
                  ...args,
                  'marginLeft': 0.0,
                  'marginTop': 0.0,
                  'marginRight': 0.0,
                  'marginBottom': 0.0,
                })
                as Uint8List;
        await nativeCallback('onCompleted', {
          'job': args['job'],
          'completed': true,
        });
        return 1;
      });
      expect(
        await DayEndSummaryService.printOnCanon(
          adminSummary,
          InvoiceLetterheadConfig.defaults,
        ),
        isTrue,
      );
      expect(canonDayEndPdf, isNotNull);
      expect(_pdfContents(canonDayEndPdf!), contains('INV-1001'));
      messenger.setMockMethodCallHandler(channel, null);

      final thermalPdf = await DayEndSummaryService.buildThermalReceiptPdf(
        cashierSummary,
        InvoiceLetterheadConfig.defaults,
      );
      final thermalText = _pdfContents(thermalPdf);
      expect(thermalText, contains('DAY-END'));
      expect(thermalText, contains('15,500.00'));
      expect(thermalText, isNot(contains('Gross Profit')));

      // Label printer is rejected for Day-End Summary printing
      await expectLater(
        () => DayEndSummaryService.printSummary(
          cashierSummary,
          InvoiceLetterheadConfig.defaults,
          printer: const Printer(
            url: 'LBL',
            name: 'XP-365B Label Printer',
            isAvailable: true,
          ),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'Canon F166400 is recognized and prints Double Copy (Customer + Shop Copy) automatically',
    () async {
      const canonF166 = Printer(
        url: 'CANON-F166',
        name: 'Canon F166400',
        isAvailable: true,
      );
      expect(InvoicePrintService.isCanonLaserPrinter(canonF166), isTrue);
      expect(InvoicePrintService.supportsBillPrinter(canonF166), isTrue);
      expect(
        InvoicePrintService.isCanonLaserPrinter(
          const Printer(url: 'XP', name: 'Xprinter XP-80C'),
        ),
        isFalse,
      );

      final bill = SaleBill(
        id: 'B-CANON-2X',
        invoiceNo: 'INV-2026',
        createdAt: DateTime(2026, 12, 16, 14),
        cashierName: 'Cashier',
        grandTotal: 4500,
        paidAmount: 4500,
        lines: const [
          BillLineItem(
            productId: 'P1',
            sku: 'TL-01',
            name: 'Glossy Tile 2x2',
            quantity: 3,
            unitPrice: 1500,
          ),
        ],
      );

      // Direct 2-copy PDF contains 2 pages with both copy badges
      final doublePdf = await InvoicePrintService.buildPdf(
        bill,
        InvoiceLetterheadConfig.defaults,
        copies: 2,
      );
      final raw = latin1.decode(doublePdf);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(raw), hasLength(2));
      final text = _pdfContents(doublePdf);
      expect(text, contains('CUSTOMER'));
      expect(text, contains('OFFICE'));

      // Default (optional double copy OFF) -> Canon F166400 prints 1 copy
      expect(StationPrinterConfig.canonDoubleCopy, isFalse);
      Uint8List? submittedPdf;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'printPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        submittedPdf =
            await nativeCallback('onLayout', {
                  ...args,
                  'marginLeft': 0.0,
                  'marginTop': 0.0,
                  'marginRight': 0.0,
                  'marginBottom': 0.0,
                })
                as Uint8List;
        await nativeCallback('onCompleted', {
          'job': args['job'],
          'completed': true,
        });
        return 1;
      });
      final okSingle = await InvoicePrintService.printBill(
        bill,
        InvoiceLetterheadConfig.defaults,
        printer: canonF166,
      );
      expect(okSingle, isTrue);
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(submittedPdf!)),
        hasLength(1),
      );

      // When optional canonDoubleCopy=true (or copies: 2) -> prints 2 copies in 1 job
      StationPrinterConfig.canonDoubleCopy = true;
      submittedPdf = null;
      final okDouble = await InvoicePrintService.printBill(
        bill,
        InvoiceLetterheadConfig.defaults,
        printer: canonF166,
      );
      expect(okDouble, isTrue);
      expect(submittedPdf, isNotNull);
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(submittedPdf!)),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'Item History dialog shows added & restock dates and Inventory/POS/Dashboard surface Stock Value & Day-End Summary',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      store.isAuthenticated = true;
      store.currentRole = UserRole.admin;
      store.currentUserName = 'Super Admin';

      final tile = store.addProduct(
        sku: 'TL-HIST-01',
        name: 'Italian White 2x2',
        category: ProductCategory.tile,
        unitPrice: 1500,
        costPrice: 1000,
        stockQty: 40,
        minStockLevel: 4,
        location: 'Store',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TL-HIST-01',
        tileSize: '2x2 ft',
      );
      expect(store.productAddedDate(tile), isNotNull);
      expect(tile.batches.single.receivedAt.year, greaterThan(2020));

      store.restockProduct(
        productId: tile.id,
        addedPieces: 16,
        buyingPrice: 1050,
        sellingPrice: 1550,
        supplierName: 'Lanka Tiles',
      );

      // 1. InventoryScreen shows Total / Tile / Bathware valuation cards and opens History dialog
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: InventoryScreen(store: store))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total Stock Value'), findsOneWidget);
      expect(find.text('Tile Stock Value'), findsOneWidget);
      expect(find.text('Bathware & Hardware Value'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Item Stock & Added Date History'),
        findsOneWidget,
      );
      expect(find.text('ADDED'), findsOneWidget);
      expect(find.text('RESTOCK / GRN'), findsOneWidget);
      expect(find.textContaining('Lanka Tiles'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // 2. Cashier POS screen opens Day-End Summary dialog
      store.currentRole = UserRole.cashier;
      store.currentUserName = 'Cashier Counter';
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('pos-app'),
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Day-End Summary'), findsOneWidget);
      await tester.tap(find.text('Day-End Summary'));
      await tester.pumpAndSettle();
      expect(
        find.text('Cashier Day-End Summary (Z-Report)'),
        findsOneWidget,
      );
      expect(find.text('Print Final Report (Canon)'), findsOneWidget);
      expect(find.text('Print Receipt (80mm)'), findsOneWidget);
      // Admin Profit section MUST be hidden for Cashier
      expect(
        find.text('Admin Profit Summary (Hidden from Cashiers)'),
        findsNothing,
      );

      // 3. Admin Dashboard shows Stock Valuation section & Day-End Summary button
      store.currentRole = UserRole.admin;
      store.currentUserName = 'Super Admin';
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('admin-app'),
          home: Scaffold(
            body: AdminDashboardScreen(store: store, onNavigateTab: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Inventory Stock Valuation (Tiles vs. Other)'),
        findsOneWidget,
      );
      expect(find.text('Day-End Summary'), findsOneWidget);
    },
  );
}
