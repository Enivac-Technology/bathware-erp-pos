import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/bills_screen.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('per-unit discount scales across 100 tiles and quantity changes', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);

    final tile = store.addProduct(
      sku: 'TL-100',
      name: 'Rock Atlas 2x2',
      category: ProductCategory.tile,
      unitPrice: 1000,
      costPrice: 700,
      stockQty: 200,
      minStockLevel: 10,
      location: 'Store',
      itemsPerBox: 4,
      boxBarcode: 'BOX-TL-100',
      tileSize: '2x2 ft',
    );

    // 1. Add 100 tiles and apply Rs. 50 per-piece discount -> Rs. 5,000 total off
    expect(store.addSingleItemToCart(tile, quantity: 100), isNull);
    store.setCartLinePerUnitDiscount(0, 50);
    expect(store.cartLines.single.quantity, 100);
    expect(store.cartLines.single.discountAmount, 5000.0);
    expect(store.cartLines.single.lineTotal, 95000.0);

    // 2. Increasing qty to 120 keeps Rs. 50/pc -> Rs. 6,000 total off
    expect(store.updateCartLineQuantity(0, 120), isNull);
    expect(store.cartLines.single.discountAmount, 6000.0);
    expect(store.cartLines.single.lineTotal, 114000.0);

    // 3. Adding 10 more tiles via addSingleItemToCart keeps Rs. 50/pc -> Rs. 6,500 off
    expect(store.addSingleItemToCart(tile, quantity: 10), isNull);
    expect(store.cartLines.single.quantity, 130);
    expect(store.cartLines.single.discountAmount, 6500.0);
    expect(store.cartLines.single.lineTotal, 123500.0);
  });

  testWidgets(
    'POS item discount dialog supports Final Unit Price default and Per Piece (Rs.) for 100 tiles',
    (tester) async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);

      final tile = store.addProduct(
        sku: 'TL-200',
        name: 'Plain White 2x2',
        category: ProductCategory.tile,
        unitPrice: 1200,
        costPrice: 800,
        stockQty: 150,
        minStockLevel: 10,
        location: 'Store',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TL-200',
        tileSize: '2x2 ft',
      );
      expect(store.addSingleItemToCart(tile, quantity: 100), isNull);

      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PosScreen(store: store))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Disc'));
      await tester.pumpAndSettle();

      expect(find.text('Final Unit Price (Rs.)'), findsOneWidget);
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '1150');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Rs. 50 / pc × 100 pcs = -Rs. 5000'),
        findsOneWidget,
      );

      // Switch dropdown to Per Piece (Rs.) and verify it also scales across 100 pcs.
      await tester.tap(find.text('Final Unit Price (Rs.)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Per Piece (Rs.)').last);
      await tester.pumpAndSettle();
      await tester.enterText(field, '50');
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Rs. 50 / pc × 100 pcs = -Rs. 5000'),
        findsOneWidget,
      );

      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(store.cartLines.single.discountAmount, 5000.0);
      expect(store.cartLines.single.lineTotal, 115000.0);
    },
  );

  testWidgets(
    'Cashier Bills & Invoices return dialog scans item & box barcodes directly into return qty',
    (tester) async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      store.currentRole = UserRole.cashier;
      store.currentUserName = 'Kasun';

      final tile = store.addProduct(
        sku: 'TL-SCAN',
        name: 'Line White 2x2',
        category: ProductCategory.tile,
        unitPrice: 1000,
        costPrice: 700,
        stockQty: 20,
        minStockLevel: 4,
        location: 'Store',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TL-SCAN',
        tileSize: '2x2 ft',
      );
      final tap = store.addProduct(
        sku: 'TAP-01',
        name: 'Basin Mixer',
        category: ProductCategory.bathware,
        unitPrice: 5000,
        costPrice: 3200,
        stockQty: 10,
        minStockLevel: 2,
        location: 'A1',
        itemsPerBox: 1,
        boxBarcode: '',
      );

      expect(store.addSingleItemToCart(tile, quantity: 10), isNull);
      expect(store.addSingleItemToCart(tap, quantity: 2), isNull);
      final bill = store.completeCheckout(
        paidAmount: 20000,
        isCreditBill: false,
        customerName: 'Nimal',
      );
      expect(bill, isNotNull);
      expect(store.products.firstWhere((p) => p.id == tile.id).stockQty, 10);

      // Verify store-level barcode matching
      final boxMatch = store.resolveReturnBarcodeForBill(bill!, 'BOX-TL-SCAN');
      expect(boxMatch, isNotNull);
      expect(boxMatch!.isBoxScan, isTrue);
      expect(boxMatch.suggestedQty, 4);
      expect(store.billMatchesBarcodeOrQuery(bill, 'BOX-TL-SCAN'), isTrue);
      expect(store.resolveReturnBarcodeForBill(bill, 'UNKNOWN-999'), isNull);

      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BillsScreen(store: store))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Return Products'));
      await tester.pumpAndSettle();

      final scanField = find.byKey(const ValueKey('return-barcode-scan-field'));
      expect(scanField, findsOneWidget);

      // Scan 1 single tile by SKU -> +1 pc
      await tester.enterText(scanField, 'TL-SCAN');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('Scanned: Line White 2x2 (+1'), findsOneWidget);

      // Scan 1 full box by box barcode -> +4 pcs (total 5 / 10)
      await tester.enterText(scanField, 'BOX-TL-SCAN');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('5 / 10 pcs'), findsOneWidget);

      // Scan invalid barcode -> clear error message
      await tester.enterText(scanField, 'NOT-ON-BILL');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('does not match any item'), findsOneWidget);

      // Request Admin approval code & complete return as Cashier
      await tester.tap(find.text('Request Code'));
      await tester.pumpAndSettle();
      final approvalCode = store.approvalRequests.first.approvalCode;

      final codeField = find.widgetWithText(
        TextField,
        'Admin 6-Digit Approval Code',
      );
      await tester.enterText(codeField, approvalCode);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Verify Code & Return'));
      await tester.pumpAndSettle();

      // 5 tiles restored to stock: 10 -> 15; bill grandTotal reduced by Rs. 5,000
      expect(store.products.firstWhere((p) => p.id == tile.id).stockQty, 15);
      expect(store.bills.first.grandTotal, 15000.0);
    },
  );
}
