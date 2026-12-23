import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';

ErpStore createStore() => ErpStore.inMemory()
  ..addProductWithParts(
    sku: 'WC-POS',
    name: 'Commode Set',
    category: ProductCategory.bathware,
    sellingPrice: 11000,
    location: 'Rack A',
    parts: const [
      ProductPartInput(
        name: 'Commode',
        sellingPrice: 4000,
        costPrice: 2000,
        stockQty: 5,
        quantityPerProduct: 1,
      ),
      ProductPartInput(
        name: 'Tank',
        sellingPrice: 3500,
        costPrice: 1500,
        stockQty: 5,
        quantityPerProduct: 1,
      ),
    ],
  );

void main() {
  testWidgets(
    'POS shows one card and sells selected parts or the complete product',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final card = find.byKey(const ValueKey('pos-product-WC-POS'));
      expect(card, findsOneWidget);
      expect(find.text('Commode Set - Commode'), findsNothing);
      expect(find.text('Commode Set - Tank'), findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Commode'), findsOneWidget);
      expect(find.text('Tank'), findsOneWidget);
      final tank = store.products.firstWhere((p) => p.component == 'Tank');
      await tester.enterText(
        find.byKey(ValueKey('part-quantity-${tank.id}')),
        '2',
      );
      await tester.tap(find.text('Add Selected Parts'));
      await tester.pumpAndSettle();
      expect(store.cartLines, hasLength(1));
      expect(store.cartLines.single.productId, tank.id);
      expect(store.cartLines.single.quantity, 2);
      expect(store.cartLines.single.unitPrice, 3500);
      expect(
        store.remainingCompleteProducts(store.inventoryProducts.single),
        3,
      );
      await tester.tap(card);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Complete Product'));
      await tester.pumpAndSettle();
      expect(
        store.cartLines.where((l) => l.isPackageHeader).single.unitPrice,
        11000,
      );
      expect(store.cartLines.where((l) => l.isPackageChild), hasLength(2));
      expect(
        store.remainingCompleteProducts(store.inventoryProducts.single),
        2,
      );
      expect(card, findsOneWidget);
    },
  );

  test('invalid part selection does not add any items to the bill', () {
    final store = createStore();
    addTearDown(store.dispose);
    final commode = store.products.firstWhere((p) => p.component == 'Commode');
    final tank = store.products.firstWhere((p) => p.component == 'Tank');
    expect(store.addSelectedPartsToCart({commode: 1, tank: 6}), isNotNull);
    expect(store.cartLines, isEmpty);
    expect(store.addSelectedPartsToCart({commode: -1}), isNotNull);
    expect(store.cartLines, isEmpty);
  });
}
