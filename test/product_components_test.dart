import 'package:flutter_test/flutter_test.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'test stores cannot open saved inventory or sync fixture products',
    () async {
      final store = ErpStore.inMemory();
      final otherStore = ErpStore.inMemory();
      addTearDown(store.dispose);
      addTearDown(otherStore.dispose);
      await store.init();
      await store.localDb.init();
      expect(store.products, isEmpty);
      expect(store.packages, isEmpty);
      expect(store.localDb.isAvailable, isFalse);
      store.addProduct(
        sku: 'TEST-ONLY',
        name: 'Test fixture',
        category: ProductCategory.bathware,
        unitPrice: 10,
        costPrice: 5,
        stockQty: 1,
        minStockLevel: 0,
        location: 'Test',
        itemsPerBox: 1,
        boxBarcode: '',
      );
      store.isOfflineMode = false;
      expect(await store.syncNow(), contains('cloud sync are disabled'));
      final saved = await store.localDb.loadAll();
      expect(saved.products, isEmpty);
      await otherStore.init();
      expect(otherStore.products, isEmpty);
      expect(otherStore.packages, isEmpty);
      expect(store.products.single.sku, 'TEST-ONLY');
    },
  );

  test(
    'create any number of parts and sell the complete product at its own price',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      final created = store.addProductWithParts(
        sku: 'SET-42',
        name: 'Bathroom Suite',
        category: ProductCategory.bathware,
        sellingPrice: 17000,
        location: 'Rack A',
        parts: const [
          ProductPartInput(
            name: 'Commode',
            sellingPrice: 12000,
            costPrice: 9000,
            stockQty: 5,
            quantityPerProduct: 1,
          ),
          ProductPartInput(
            name: 'Tank',
            sellingPrice: 6000,
            costPrice: 4000,
            stockQty: 7,
            quantityPerProduct: 1,
          ),
          ProductPartInput(
            name: 'Fixing',
            sellingPrice: 500,
            costPrice: 200,
            stockQty: 20,
            quantityPerProduct: 2,
          ),
        ],
      );
      expect(created, hasLength(3));
      expect(created.map((p) => p.sku).toSet(), {'SET-42'});
      final inventoryProduct = store.inventoryProducts.single;
      expect(inventoryProduct.name, 'Bathroom Suite');
      expect(inventoryProduct.parts, hasLength(3));
      expect(inventoryProduct.sellingPrice, 17000);
      expect(inventoryProduct.availableProducts, 5);
      final bundle = CustomPackageBundle.fromMap(store.packages.single.toMap());
      expect(bundle.items.map((p) => p.quantity), [1, 1, 2]);
      expect(store.addPackageToCart(packageBundle: bundle), isNull);
      final bill = store.completeCheckout(
        paidAmount: 17000,
        isCreditBill: false,
      )!;
      expect(bill.grandTotal, 17000);
      expect(store.inventoryProducts.single.availableProducts, 4);
      expect(
        created.map(
          (p) => store.products.firstWhere((v) => v.id == p.id).stockQty,
        ),
        [4, 6, 18],
      );
      expect(
        store.products.firstWhere((p) => p.component == 'Tank').unitPrice,
        6000,
      );
      expect(
        store.products.firstWhere((p) => p.component == 'Commode').costPrice,
        9000,
      );
    },
  );

  test('invalid last part leaves inventory and packages untouched', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    expect(
      () => store.addProductWithParts(
        sku: 'SET-1',
        name: 'Suite',
        category: ProductCategory.bathware,
        sellingPrice: 100,
        location: 'Main',
        parts: const [
          ProductPartInput(
            name: 'Commode',
            sellingPrice: 80,
            costPrice: 40,
            stockQty: 3,
            quantityPerProduct: 1,
          ),
          ProductPartInput(
            name: 'Tank',
            sellingPrice: 20,
            costPrice: 10,
            stockQty: 3,
            quantityPerProduct: 0,
          ),
        ],
      ),
      throwsArgumentError,
    );
    expect(store.products, isEmpty);
    expect(store.packages, isEmpty);
  });

  test('selling one part can make the complete product unavailable', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final parts = store.addProductWithParts(
      sku: 'SET-2',
      name: 'Suite',
      category: ProductCategory.bathware,
      sellingPrice: 100,
      location: 'Main',
      parts: const [
        ProductPartInput(
          name: 'Commode',
          sellingPrice: 80,
          costPrice: 40,
          stockQty: 3,
          quantityPerProduct: 1,
        ),
        ProductPartInput(
          name: 'Tank',
          sellingPrice: 20,
          costPrice: 10,
          stockQty: 1,
          quantityPerProduct: 1,
        ),
      ],
    );
    expect(store.addSingleItemToCart(parts.last), isNull);
    expect(
      store.addPackageToCart(packageBundle: store.packages.single),
      isNotNull,
    );
    expect(store.cartLines, hasLength(1));
    expect(store.cartLines.single.unitPrice, 20);
  });

  ProductItem addPart(ErpStore store, String component, int stock) =>
      store.addProduct(
        sku: 'WC-100',
        component: component,
        name: 'Ceramic Suite',
        category: ProductCategory.bathware,
        unitPrice: 1000,
        costPrice: 700,
        stockQty: stock,
        minStockLevel: 1,
        location: 'Main Store',
        itemsPerBox: 1,
        boxBarcode: 'BOX-WC-100',
      );

  testWidgets(
    'existing parts display as one product and part search keeps the group',
    (tester) async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      addPart(store, 'Commode', 5);
      addPart(store, 'Tank', 7);
      expect(store.inventoryProducts, hasLength(1));
      expect(store.inventoryProducts.single.availableProducts, 5);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryScreen(store: store)),
        ),
      );
      expect(find.text('Ceramic Suite'), findsOneWidget);
      expect(find.text('Rs. 2000'), findsOneWidget);
      expect(find.text('Delete Product'), findsNothing);
      expect(find.byType(ExpansionTile), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'Tank');
      await tester.pump();
      expect(find.text('Ceramic Suite'), findsOneWidget);
      await tester.ensureVisible(find.text('Ceramic Suite'));
      await tester.tap(find.text('Ceramic Suite'));
      await tester.pumpAndSettle();
      expect(find.text('Ceramic Suite - Commode'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Ceramic Suite - Tank'),
        ),
        findsOneWidget,
      );
      expect(find.text('Stock: 5 pcs (Min: 1)'), findsOneWidget);
      expect(find.text('Stock: 7 pcs (Min: 1)'), findsOneWidget);
      expect(find.text('Delete Product'), findsOneWidget);
    },
  );

  test('shared code keeps component labels, stock and cart lines separate', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final commode = addPart(store, 'Commode', 2);
    final tank = addPart(store, 'Tank', 5);

    expect(commode.sku, tank.sku);
    expect(commode.id, isNot(tank.id));
    expect(commode.labelCode, isNot(tank.labelCode));
    expect(commode.boxBarcode, isNot(tank.boxBarcode));
    expect(commode.matchesBarcode('${commode.labelCode}-S0001'), isTrue);
    expect(tank.matchesBarcode('${commode.labelCode}-S0001'), isFalse);
    expect(tank.matchesBarcode('${tank.boxBarcode}-B0001'), isTrue);
    expect(store.addSingleItemToCart(commode, quantity: 2), isNull);
    expect(store.addSingleItemToCart(tank), isNull);
    expect(store.cartLines, hasLength(2));
    expect(store.cartLines.first.name, 'Ceramic Suite - Commode');
    expect(store.remainingStockForProduct(commode), 0);
    expect(store.remainingStockForProduct(tank), 4);
    expect(store.addSingleItemToCart(commode), isNotNull);
  });

  test('duplicate component is rejected before changing stock', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    addPart(store, 'Tank', 5);
    expect(() => addPart(store, ' tank ', 10), throwsArgumentError);
    expect(() => addPart(store, '', 10), throwsArgumentError);
    expect(store.products, hasLength(1));
    expect(store.products.single.stockQty, 5);
  });

  test('component survives persistence and old products still load', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final part = addPart(store, 'Tank', 5);
    final restored = ProductItem.fromMap(part.toMap());
    expect(restored.component, 'Tank');
    expect(restored.copyWith(stockQty: 8).component, 'Tank');
    expect(restored.labelCode, part.labelCode);
    final legacy = part.toMap()..remove('component');
    expect(ProductItem.fromMap(legacy).component, '');
    expect(ProductItem.fromMap(legacy).displayName, part.name);
  });
}
