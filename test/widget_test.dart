import 'package:flutter_test/flutter_test.dart';
import 'package:bathware_shop_erp/main.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Bathware ERP smoke test', (WidgetTester tester) async {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    await tester.pumpWidget(BathwareErpApp(store: store));
    expect(find.text('Set up your offline shop'), findsOneWidget);
  });

  ProductItem addProduct(ErpStore store) => store.addProduct(
    sku: 'DELETE-1',
    name: 'Delete example',
    category: ProductCategory.bathware,
    unitPrice: 100,
    costPrice: 50,
    stockQty: 5,
    minStockLevel: 1,
    location: 'Rack A',
    itemsPerBox: 1,
    boxBarcode: '',
  );

  testWidgets(
    'delete requires both confirmations and cancellation keeps stock',
    (tester) async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      addProduct(store);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryScreen(store: store)),
        ),
      );
      Future<void> tap(String label) async {
        if (label == 'Delete Product' && find.text(label).evaluate().isEmpty) {
          await tester.ensureVisible(find.text('Delete example'));
          await tester.tap(find.text('Delete example'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      expect(find.text('Delete Product'), findsNothing);
      await tap('Delete Product');
      expect(find.text('Warning: Delete product?'), findsOneWidget);
      expect(store.products, hasLength(1));
      await tap('Cancel');
      expect(store.products.single.stockQty, 5);
      await tap('Delete Product');
      await tap('Continue');
      expect(find.text('Final warning: Permanent deletion'), findsOneWidget);
      expect(store.products, hasLength(1));
      await tap('Keep Product');
      expect(store.products.single.stockQty, 5);
      await tap('Delete Product');
      await tap('Continue');
      await tap('Permanently Delete');
      expect(store.products, isEmpty);
      expect(find.text('Delete example'), findsNothing);
      expect(find.text('No matching products found'), findsOneWidget);
    },
  );

  test(
    'deletion enforces admin and blocks products on the current bill',
    () async {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      final product = addProduct(store);
      store.currentRole = UserRole.cashier;
      expect(await store.deleteInventoryProduct({product.id}), isNotNull);
      expect(store.products, hasLength(1));
      store.currentRole = UserRole.admin;
      store.addSingleItemToCart(product);
      expect(
        await store.deleteInventoryProduct({product.id}),
        contains('current bill'),
      );
      expect(store.products.single.stockQty, 5);
      store.removeCartLineAt(0);
      expect(await store.deleteInventoryProduct({product.id}), isNull);
      expect(store.dirtyCollections, contains('products'));
    },
  );

  test('deleting a multipart product removes its parts and linked packages and keeps bills', () async {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final parts = store.addProductWithParts(
      sku: 'SET-DELETE',
      name: 'Suite',
      category: ProductCategory.bathware,
      sellingPrice: 500,
      location: 'Main',
      parts: const [
        ProductPartInput(
          name: 'Commode',
          sellingPrice: 400,
          costPrice: 200,
          stockQty: 5,
          quantityPerProduct: 1,
        ),
        ProductPartInput(
          name: 'Tank',
          sellingPrice: 200,
          costPrice: 100,
          stockQty: 5,
          quantityPerProduct: 1,
        ),
      ],
    );
    store.addPackageToCart(packageBundle: store.packages.single);
    final bill = store.completeCheckout(paidAmount: 500, isCreditBill: false)!;
    expect(
      await store.deleteInventoryProduct(parts.map((p) => p.id).toSet()),
      isNull,
    );
    expect(store.products, isEmpty);
    expect(store.packages, isEmpty);
    expect(store.bills.single.id, bill.id);
    expect(store.bills.single.grandTotal, 500);
    expect(store.dirtyCollections, containsAll(['products', 'packages']));
  });

  test('removing first instance of duplicate package keeps second instance intact', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final p1 = addProduct(store);
    store.addCustomPackage(
      code: 'PKG-DUP',
      name: 'Dual Basin Set',
      description: 'Test',
      packagePrice: 80,
      items: [
        PackageItemEntry(
          productId: p1.id,
          productName: p1.name,
          sku: p1.sku,
          quantity: 1,
        ),
      ],
    );
    final pkg = store.packages.single;
    expect(store.addPackageToCart(packageBundle: pkg), isNull);
    expect(store.addPackageToCart(packageBundle: pkg), isNull);
    expect(store.cartLines, hasLength(4)); // 2 headers + 2 child rows

    store.removeCartLineAt(0);
    expect(store.cartLines, hasLength(2));
    expect(store.cartLines.first.isPackageHeader, isTrue);
    expect(store.cartLines.last.isPackageChild, isTrue);
  });

  test('verifyCodeAndProcessReturn records ProductReturnRecord and prevents replay', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final p = addProduct(store);
    expect(store.addSingleItemToCart(p, quantity: 2), isNull);
    final bill = store.completeCheckout(paidAmount: 200, isCreditBill: false)!;
    expect(store.products.single.stockQty, 3);

    final req = store.requestReturnOrCancel(
      bill: bill,
      actionType: 'RETURN',
      reason: 'Customer changed mind',
    );
    expect(
      store.verifyCodeAndProcessReturn(
        billId: bill.id,
        enteredCode: req.approvalCode,
      ),
      isTrue,
    );
    expect(store.products.single.stockQty, 5);
    expect(store.bills.single.status, BillStatus.returned);
    expect(store.bills.single.returns, hasLength(1));
    expect(store.totalReturnedAmount, 200);
    expect(
      store.verifyCodeAndProcessReturn(
        billId: bill.id,
        enteredCode: req.approvalCode,
      ),
      isFalse,
    );
  });

  test('recordSupplierPayment rejects invalid amounts and caps overpayment', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    store.addSupplierReminder(
      supplierName: 'ABC Tiles',
      supplierPhone: '0771234567',
      itemsSummary: 'Tiles x10',
      totalAmountToPay: 1000,
      dueDate: DateTime.now().add(const Duration(days: 7)),
      responsiblePerson: 'Owner',
    );
    final remId = store.supplierReminders.single.id;

    store.recordSupplierPayment(remId, -50);
    store.recordSupplierPayment(remId, 0);
    store.recordSupplierPayment(remId, double.nan);
    expect(store.supplierReminders.single.paidAmount, 0);

    store.recordSupplierPayment(remId, 400);
    expect(store.supplierReminders.single.balanceDue, 600);
    expect(store.supplierReminders.single.isSettled, isFalse);

    store.recordSupplierPayment(remId, 900);
    expect(store.supplierReminders.single.paidAmount, 1000);
    expect(store.supplierReminders.single.balanceDue, 0);
    expect(store.supplierReminders.single.isSettled, isTrue);
  });
}
