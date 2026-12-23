import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';

ErpStore createStore() => ErpStore.inMemory()
  ..addProduct(
    sku: 'TILE',
    name: 'Wall Tiles',
    category: ProductCategory.tile,
    unitPrice: 100,
    costPrice: 60,
    stockQty: 3,
    minStockLevel: 1,
    location: 'Rack A',
    itemsPerBox: 3,
    boxBarcode: 'BOX-TILE',
  );

ProductItem restock(ErpStore store) {
  expect(
    store.restockProduct(
      productId: store.products.single.id,
      addedPieces: 5,
      buyingPrice: 80,
      sellingPrice: 150,
      newLocation: 'Rack B',
    ),
    isNull,
  );
  return store.products.single;
}

void main() {
  testWidgets('GRN validates receipt prices and saves a separate batch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = createStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InventoryScreen(store: store)),
      ),
    );
    await tester.ensureVisible(find.text('Add Stock / GRN').first);
    await tester.tap(find.text('Add Stock / GRN').first);
    await tester.pumpAndSettle();
    expect(find.text('Buying Price / Piece (Rs.)'), findsOneWidget);
    expect(find.text('Selling Price / Piece (Rs.)'), findsOneWidget);
    final sell = find.widgetWithText(TextField, 'Selling Price / Piece (Rs.)');
    await tester.enterText(sell, '-10');
    await tester.tap(find.text('Update Stock & Save Reminder'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Enter a positive quantity and selling price'),
      findsOneWidget,
    );
    expect(store.products.single.stockQty, 3);
    expect(tester.takeException(), isNull);
    await tester.enterText(sell, '160');
    await tester.enterText(
      find.widgetWithText(TextField, 'Buying Price / Piece (Rs.)'),
      '90',
    );
    await tester.tap(find.text('Update Stock & Save Reminder'));
    await tester.pumpAndSettle();
    expect(store.products.single.batches, hasLength(2));
    expect(store.products.single.batches.first.sellingPrice, 100);
    expect(store.products.single.batches.last.sellingPrice, 160);
    expect(store.products.single.batches.last.buyingPrice, 90);
    expect(tester.takeException(), isNull);
  });

  test(
    'legacy products and manual corrections keep batch totals consistent',
    () {
      final store = createStore();
      addTearDown(store.dispose);
      final legacy = store.products.single.toMap()..remove('stockBatches');
      expect(ProductItem.fromMap(legacy).batches.single.quantity, 3);
      final product = restock(store);
      final reduced = product.copyWith(stockQty: 4);
      expect(reduced.batches.map((b) => b.quantity), [0, 4]);
      expect(
        reduced
            .copyWith(stockQty: 6)
            .batches
            .fold<int>(0, (s, b) => s + b.quantity),
        6,
      );
    },
  );
  test('restock preserves old prices and persists both batches', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = restock(store);
    expect(product.stockQty, 8);
    final restored = ProductItem.fromMap(product.toMap());
    expect(restored.batches.map((b) => b.quantity), [3, 5]);
    expect(restored.batches.map((b) => b.buyingPrice), [60, 80]);
    expect(restored.batches.map((b) => b.sellingPrice), [100, 150]);
    expect(restored.batches.map((b) => b.location), ['Rack A', 'Rack B']);
    expect(store.inventoryValueAtCost, 580);
  });

  test(
    'selected batch sets rate, reserves independently and restores on return',
    () {
      final store = createStore();
      addTearDown(store.dispose);
      final product = restock(store);
      final old = product.batches.first.id;
      final newer = product.batches.last.id;
      expect(
        store.addSingleItemToCart(product, quantity: 2, stockBatchId: newer),
        isNull,
      );
      expect(
        store.addSingleItemToCart(product, quantity: 1, stockBatchId: old),
        isNull,
      );
      expect(store.cartLines.map((l) => l.unitPrice), [150, 100]);
      expect(store.remainingStockForBatch(product, newer), 3);
      expect(store.updateCartLineQuantity(0, 6), isNotNull);
      expect(store.cartLines.first.quantity, 2);
      final bill = store.completeCheckout(
        paidAmount: 400,
        isCreditBill: false,
      )!;
      expect(store.products.single.batches.map((b) => b.quantity), [2, 3]);
      expect(store.billCost(bill), 220);
      expect(
        SaleBill.fromMap(bill.toMap())
            .lines
            .first
            .stockAllocations
            .single
            .unitCost,
        80,
      );
      restock(store);
      expect(store.billCost(bill), 220);
      expect(
        store.processProductReturn(
          billId: bill.id,
          lineReturnQtys: {0: 1},
          reason: 'Return',
        ),
        isNull,
      );
      expect(
        store.products.single.batches.firstWhere((b) => b.id == newer).quantity,
        4,
      );
      expect(store.billCost(store.bills.single), 140);
    },
  );

  test(
    'automatic sales split batches at their own prices and reject overbooking',
    () {
      final store = createStore();
      addTearDown(store.dispose);
      final stale = store.products.single;
      final product = restock(store);
      expect(store.addSingleItemToCart(stale, quantity: 5), isNull);
      expect(store.cartLines.map((l) => l.quantity), [3, 2]);
      expect(store.cartLines.map((l) => l.unitPrice), [100, 150]);
      expect(store.cartTotal, 600);
      expect(
        store.addSingleItemToCart(
          product,
          stockBatchId: product.batches.first.id,
        ),
        isNotNull,
      );
      expect(store.remainingStockForProduct(stale), 3);
    },
  );

  test('box checkout uses selected stock rate and purchase cost', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = restock(store);
    expect(
      store.addBoxSelectionToCart(
        product: product,
        givenPiecesFromBox: 3,
        stockBatchId: product.batches.last.id,
      ),
      isNull,
    );
    expect(store.cartTotal, 450);
    final bill = store.completeCheckout(paidAmount: 450, isCreditBill: false)!;
    expect(store.billCost(bill), 240);
    expect(store.products.single.batches.map((b) => b.quantity), [3, 2]);
  });

  test(
    'packages reserve oldest stock and keep allocations across partial returns',
    () {
      final store = createStore();
      addTearDown(store.dispose);
      final product = restock(store);
      final package = CustomPackageBundle(
        id: 'PKG',
        code: 'P',
        name: 'Tiles',
        description: '',
        packagePrice: 500,
        items: [
          PackageItemEntry(
            productId: product.id,
            productName: product.name,
            sku: product.sku,
            quantity: 4,
          ),
        ],
      );
      expect(store.addPackageToCart(packageBundle: package), isNull);
      expect(
        store.remainingStockForBatch(product, product.batches.first.id),
        0,
      );
      expect(
        store.addSingleItemToCart(
          product,
          stockBatchId: product.batches.first.id,
        ),
        isNotNull,
      );
      expect(
        store.addSingleItemToCart(
          product,
          stockBatchId: product.batches.last.id,
        ),
        isNull,
      );
      final bill = store.completeCheckout(
        paidAmount: 650,
        isCreditBill: false,
      )!;
      expect(store.products.single.batches.map((b) => b.quantity), [0, 3]);
      expect(store.billCost(bill), 340);
      expect(
        store.processProductReturn(
          billId: bill.id,
          lineReturnQtys: {0: 1},
          reason: 'Package',
        ),
        isNull,
      );
      expect(store.products.single.batches.map((b) => b.quantity), [3, 4]);
    },
  );

  test('failed checkout leaves stock untouched', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = restock(store);
    store.addSingleItemToCart(
      product,
      quantity: 5,
      stockBatchId: product.batches.last.id,
    );
    store.products[0] = product.copyWith(
      stockQty: 3,
      stockBatches: [
        product.batches.first,
        product.batches.last.withQuantity(0),
      ],
    );
    expect(
      store.completeCheckout(paidAmount: 750, isCreditBill: false),
      isNull,
    );
    expect(store.products.single.stockQty, 3);
    expect(store.bills, isEmpty);
    expect(store.cartLines, isNotEmpty);
  });

  test('invalid receipt quantities and prices do not change inventory', () {
    final store = createStore();
    addTearDown(store.dispose);
    final id = store.products.single.id;
    for (final price in [-1.0, double.nan, double.infinity]) {
      expect(
        store.restockProduct(productId: id, addedPieces: 2, buyingPrice: price),
        isNotNull,
      );
      expect(
        store.restockProduct(
          productId: id,
          addedPieces: 2,
          sellingPrice: price,
        ),
        isNotNull,
      );
    }
    expect(store.restockProduct(productId: id, addedPieces: 0), isNotNull);
    expect(store.products.single.stockQty, 3);
  });

  testWidgets('cashier chooses new stock without seeing buying price', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = createStore();
    addTearDown(store.dispose);
    restock(store);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PosScreen(store: store)),
      ),
    );
    await tester.tap(find.text('+1').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Opening stock'), findsOneWidget);
    expect(find.textContaining('Buying'), findsNothing);
    await tester.tap(find.textContaining('150.00 / pc'));
    await tester.pumpAndSettle();
    expect(store.cartLines.single.unitPrice, 150);
    expect(
      store.cartLines.single.stockBatchId,
      store.products.single.batches.last.id,
    );
    expect(tester.takeException(), isNull);
  });
}
