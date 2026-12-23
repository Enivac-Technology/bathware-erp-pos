import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/screens/packages_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';

ErpStore createStore() {
  final store = ErpStore.inMemory();
  for (final name in ['Tap', 'Basin', 'Bulb']) {
    store.addProduct(
      sku: name,
      name: name,
      category: ProductCategory.bathware,
      unitPrice: 100,
      costPrice: 50,
      stockQty: 5,
      minStockLevel: 1,
      location: 'Main',
      itemsPerBox: 1,
      boxBarcode: '',
    );
  }
  store.addCustomPackage(
    code: 'CUSTOM',
    name: 'Only Custom',
    description: '',
    packagePrice: 1000,
    items: store.products
        .where((p) => p.name != 'Bulb')
        .map(
          (p) => PackageItemEntry(
            productId: p.id,
            productName: p.name,
            sku: p.sku,
            quantity: 1,
          ),
        )
        .toList(),
  );
  store.addProductWithParts(
    sku: 'SET',
    name: 'Inventory Set',
    category: ProductCategory.bathware,
    sellingPrice: 500,
    location: 'Main',
    parts: const [
      ProductPartInput(
        name: 'Tank',
        sellingPrice: 200,
        costPrice: 100,
        stockQty: 5,
        quantityPerProduct: 1,
      ),
      ProductPartInput(
        name: 'Commode',
        sellingPrice: 300,
        costPrice: 150,
        stockQty: 5,
        quantityPerProduct: 1,
      ),
    ],
  );
  return store;
}

void desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'POS lists only custom packages and customizes included items for one bill',
    (tester) async {
      desktop(tester);
      final store = createStore();
      addTearDown(store.dispose);
      final basin = store.products.firstWhere((p) => p.name == 'Basin');
      final bulb = store.products.firstWhere((p) => p.name == 'Bulb');
      final pkg = store.customPackages.single;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      await tester.tap(find.text('Add Custom Package to Bill'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<CustomPackageBundle>));
      await tester.pumpAndSettle();
      expect(find.textContaining('Inventory Set — Rs.'), findsNothing);
      await tester.tap(find.text('Only Custom — Rs. 1000').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('package-item-${basin.id}')));
      await tester.pumpAndSettle();
      final reductionField = find.byKey(const ValueKey('package-price-reduction'));
      expect(tester.widget<TextField>(reductionField).controller!.text, '100.00');
      await tester.tap(find.byKey(ValueKey('package-item-${basin.id}')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(reductionField).controller!.text, '0.00');
      await tester.tap(find.byKey(ValueKey('package-item-${basin.id}')));
      await tester.pumpAndSettle();
      final addBulb = find.byKey(ValueKey('addon-add-${bulb.id}'));
      await tester.ensureVisible(addBulb);
      await tester.tap(addBulb);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Package + Add-ons to Bill'));
      await tester.pumpAndSettle();
      expect(
        store.cartLines.any((line) => line.productId == basin.id),
        isFalse,
      );
      expect(
        store.cartLines.where((line) => line.isPackageChild),
        hasLength(1),
      );
      expect(
        store.cartLines
            .firstWhere((line) => line.productId == bulb.id)
            .unitPrice,
        100,
      );
      expect(store.customPackages.single.items, hasLength(2));
      final bill = store.completeCheckout(
        paidAmount: 1000,
        isCreditBill: false,
      )!;
      expect(bill.grandTotal, 1000);
      expect(store.products.firstWhere((p) => p.id == basin.id).stockQty, 5);
      expect(store.products.firstWhere((p) => p.id == bulb.id).stockQty, 4);
      expect(pkg.items.any((item) => item.productId == basin.id), isTrue);
    },
  );

  testWidgets('cashier can override the automatic removal reduction', (tester) async {
    desktop(tester);
    final store = createStore();
    addTearDown(store.dispose);
    final basin = store.products.firstWhere((p) => p.name == 'Basin');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PosScreen(store: store))));
    await tester.tap(find.text('Add Custom Package to Bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('package-item-${basin.id}')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('package-price-reduction'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '150');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Package + Add-ons to Bill'));
    await tester.pumpAndSettle();
    final header = store.cartLines.firstWhere((line) => line.isPackageHeader);
    expect(header.unitPrice, 1000);
    expect(header.discountAmount, 150);
    final bill = store.completeCheckout(paidAmount: 850, isCreditBill: false)!;
    expect(bill.grandTotal, 850);
    expect(store.customPackages.single.packagePrice, 1000);
    expect(store.customPackages.single.items, hasLength(2));
  });

  test('automatic reduction respects removed quantities and existing discounts', () {
    final store = createStore();
    addTearDown(store.dispose);
    final basinIndex = store.products.indexWhere((p) => p.name == 'Basin');
    store.products[basinIndex] = store.products[basinIndex].copyWith(
      discountType: CustomerDiscountType.percentage, discountValue: 20,
    );
    final basin = store.products[basinIndex];
    final tap = store.products.firstWhere((p) => p.name == 'Tap');
    final kept = PackageItemEntry(productId: tap.id, productName: tap.name, sku: tap.sku, quantity: 1);
    final pkg = CustomPackageBundle(id: 'TEST', code: 'TEST', name: 'Test', description: '',
      packagePrice: 1000, discountType: CustomerDiscountType.percentage, discountValue: 10,
      items: [kept, PackageItemEntry(productId: basin.id, productName: basin.name, sku: basin.sku, quantity: 2)],
    );
    expect(store.packageRemovalReduction(pkg, [kept]), 160);
    expect(store.addPackageToCart(packageBundle: pkg, includedItems: [kept]), isNull);
    expect(store.cartLines.first.discountAmount, 260);
    expect(store.cartTotal, 740);
    store.clearCart();
    for (final invalid in [-1.0, 901.0, double.nan, double.infinity]) {
      expect(store.addPackageToCart(packageBundle: pkg, includedItems: [kept], packagePriceReduction: invalid), isNotNull);
      expect(store.cartLines, isEmpty);
    }
    expect(store.addPackageToCart(packageBundle: pkg, includedItems: [kept], packagePriceReduction: 900), isNull);
    expect(store.cartTotal, 0);
  });

  testWidgets(
    'editing a custom package saves removed and newly included items',
    (tester) async {
      desktop(tester);
      final store = createStore();
      addTearDown(store.dispose);
      final original = store.customPackages.single;
      final basin = store.products.firstWhere((p) => p.name == 'Basin');
      final bulb = store.products.firstWhere((p) => p.name == 'Bulb');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PackagesScreen(store: store, onGoToPos: () {}),
          ),
        ),
      );
      await tester.ensureVisible(find.byTooltip('Edit Package'));
      await tester.tap(find.byTooltip('Edit Package'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Custom Package'), findsOneWidget);
      final remove = find.byKey(ValueKey('package-picker-remove-${basin.id}'));
      await tester.scrollUntilVisible(
        remove,
        200,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(remove).onPressed, isNotNull);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      final add = find.byKey(ValueKey('package-picker-add-${bulb.id}'));
      await tester.scrollUntilVisible(
        add,
        -200,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Package Bundle'));
      await tester.pumpAndSettle();
      final saved = store.customPackages.single;
      expect(saved.id, original.id);
      expect(saved.items.map((item) => item.productId), contains(bulb.id));
      expect(saved.items.any((item) => item.productId == basin.id), isFalse);
      expect(saved.items, hasLength(2));
      expect(store.packages, hasLength(2));
      expect(
        store.inventoryProducts.any((p) => p.name == 'Inventory Set'),
        isTrue,
      );
    },
  );
}
