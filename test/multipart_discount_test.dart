import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:bathware_shop_erp/screens/packages_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';

void main() {
  testWidgets('multipart products stay out of the custom packages page', (
    tester,
  ) async {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    store.addProductWithParts(
      sku: 'WC-SET',
      name: 'Multipart Product',
      category: ProductCategory.bathware,
      sellingPrice: 10000,
      location: 'Main',
      parts: const [
        ProductPartInput(
          name: 'Commode',
          sellingPrice: 6000,
          costPrice: 3000,
          stockQty: 5,
          quantityPerProduct: 1,
        ),
        ProductPartInput(
          name: 'Tank',
          sellingPrice: 4000,
          costPrice: 2000,
          stockQty: 5,
          quantityPerProduct: 1,
        ),
      ],
    );
    final saved = store.packages.single.toMap();
    expect(saved['isProductSet'], isTrue);
    expect(CustomPackageBundle.fromMap(saved).isProductSet, isTrue);
    saved.remove('isProductSet');
    final legacy = CustomPackageBundle.fromMap(saved);
    expect(legacy.isProductSet, isTrue);
    store.packages
      ..clear()
      ..add(legacy);
    expect(store.customPackages, isEmpty);
    expect(store.inventoryProducts.single.name, 'Multipart Product');
    expect(
      store.addCompleteProductToCart(store.inventoryProducts.single),
      isNull,
    );
    store.clearCart();
    store.addCustomPackage(
      code: 'CUSTOM-1',
      name: 'Actual Custom Package',
      description: 'Chosen together',
      packagePrice: 9000,
      items: [
        PackageItemEntry(
          productId: store.products.first.id,
          productName: 'Tank',
          sku: 'WC-SET',
          quantity: 1,
        ),
      ],
    );
    expect(store.customPackages.single.name, 'Actual Custom Package');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PackagesScreen(store: store, onGoToPos: () {}),
        ),
      ),
    );
    expect(find.text('Multipart Product'), findsNothing);
    expect(find.text('All (1)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Actual Custom Package'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Actual Custom Package'), findsOneWidget);
  });

  test('missing in-memory discount fields safely default to no discount', () {
    const bundle = CustomPackageBundle(
      id: 'LEGACY',
      code: 'LEGACY',
      name: 'Existing set',
      description: '',
      packagePrice: 11000,
      items: [],
      discountType: null,
      discountValue: null,
    );
    expect(bundle.discountType, CustomerDiscountType.none);
    expect(bundle.discountValue, 0);
    expect(bundle.hasDiscount, isFalse);
    expect(bundle.discountAmount, 0);
    expect(bundle.effectivePrice, 11000);
    expect(bundle.discountSummary, 'No Discount');
    expect(bundle.toMap()['discountType'], 'none');
    final restored = CustomPackageBundle.fromMap(bundle.toMap());
    expect(restored.discountType, CustomerDiscountType.none);
    expect(restored.effectivePrice, 11000);
  });

  for (final type in [
    CustomerDiscountType.percentage,
    CustomerDiscountType.amount,
  ]) {
    test(
      'multipart $type discount survives storage and applies once to a complete sale',
      () {
        final store = ErpStore.inMemory();
        addTearDown(store.dispose);
        store.addProductWithParts(
          sku: 'DISCOUNT-SET',
          name: 'Suite',
          category: ProductCategory.bathware,
          sellingPrice: 10000,
          location: 'Main',
          discountType: type,
          discountValue: type == CustomerDiscountType.percentage ? 10 : 1000,
          parts: const [
            ProductPartInput(
              name: 'Commode',
              sellingPrice: 6000,
              costPrice: 3000,
              stockQty: 5,
              quantityPerProduct: 1,
            ),
            ProductPartInput(
              name: 'Tank',
              sellingPrice: 4000,
              costPrice: 2000,
              stockQty: 5,
              quantityPerProduct: 1,
            ),
          ],
        );
        final saved = CustomPackageBundle.fromMap(
          store.packages.single.toMap(),
        );
        expect(saved.discountType, type);
        expect(saved.discountAmount, 1000);
        expect(saved.effectivePrice, 9000);
        expect(store.inventoryProducts.single.effectiveSellingPrice, 9000);
        expect(store.addPackageToCart(packageBundle: saved), isNull);
        final header = store.cartLines.first;
        expect(header.unitPrice, 10000);
        expect(header.discountAmount, 1000);
        final bill = store.completeCheckout(
          paidAmount: 9000,
          isCreditBill: false,
        )!;
        expect(bill.grandTotal, 9000);
        expect(store.products.every((p) => p.stockQty == 4), isTrue);
        final tank = store.products.firstWhere((p) => p.component == 'Tank');
        store.addSingleItemToCart(tank);
        expect(store.cartLines.single.unitPrice, 4000);
        expect(store.cartLines.single.discountAmount, 0);
        final legacy = saved.toMap()
          ..remove('discountType')
          ..remove('discountValue');
        expect(CustomPackageBundle.fromMap(legacy).effectivePrice, 10000);
      },
    );
  }

  testWidgets(
    'discount controls and value remain when enabling separate parts',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryScreen(store: store)),
        ),
      );
      await tester.tap(find.text('Add Product + Auto Print Labels'));
      await tester.pumpAndSettle();
      final dropdown = find.byType(
        DropdownButtonFormField<CustomerDiscountType>,
      );
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Percentage (%)').last);
      await tester.pumpAndSettle();
      final valueField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Discount (%)',
      );
      await tester.ensureVisible(valueField);
      await tester.enterText(valueField, '15');
      await tester.ensureVisible(find.text('Product has separate parts'));
      await tester.tap(find.text('Product has separate parts'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(dropdown);
      expect(find.text('Complete Product Discount'), findsOneWidget);
      expect(tester.widget<TextField>(valueField).controller!.text, '15');
      expect(tester.widget<TextField>(valueField).enabled, isTrue);
    },
  );
}
