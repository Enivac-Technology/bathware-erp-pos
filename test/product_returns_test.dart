import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/screens/bills_screen.dart';
import 'package:bathware_shop_erp/screens/returns_screen.dart';

ErpStore createStore() {
  final store = ErpStore.inMemory();
  for (final entry in {'Commode': 600.0, 'Tank': 400.0}.entries) {
    store.addProduct(
      sku: entry.key,
      name: entry.key,
      category: ProductCategory.bathware,
      unitPrice: 1000,
      costPrice: entry.value,
      stockQty: 5,
      minStockLevel: 1,
      location: 'Main',
      itemsPerBox: 1,
      boxBarcode: '',
    );
  }
  return store;
}

void main() {
  test('mixed returns reduce revenue, restore only usable stock and retain damage loss', () {
    final store = createStore();
    addTearDown(store.dispose);
    final commode = store.products.firstWhere((p) => p.name == 'Commode');
    final tank = store.products.firstWhere((p) => p.name == 'Tank');
    store.addSingleItemToCart(commode, quantity: 2);
    store.addSingleItemToCart(tank, quantity: 2);
    final bill = store.completeCheckout(paidAmount: 4000, isCreditBill: false)!;
    expect(store.totalSalesRevenue, 4000);
    expect(
      store.processProductReturn(
        billId: bill.id,
        lineReturnQtys: {0: 1, 1: 1},
        reason: 'Mixed return',
        damagedLineIndexes: {0},
      ),
      isNull,
    );
    expect(store.products.firstWhere((p) => p.id == commode.id).stockQty, 3);
    expect(store.products.firstWhere((p) => p.id == tank.id).stockQty, 4);
    expect(store.totalSalesRevenue, 2000);
    expect(store.totalDamageLoss, 600);
    expect(store.netProfit, 400);
    expect(store.totalProfit, 400);
    final restored = SaleBill.fromMap(store.bills.single.toMap());
    expect(restored.returns.single.items.first.isDamaged, isTrue);
    expect(restored.returns.single.damageLoss, 600);
    expect(restored.initialPaymentAmount, 4000);
    expect(
      store.processProductReturn(
        billId: bill.id,
        lineReturnQtys: {0: 1, 1: 1},
        reason: 'Remaining items',
        damagedLineIndexes: {0},
      ),
      isNull,
    );
    expect(store.totalSalesRevenue, 0);
    expect(store.totalDamageLoss, 1200);
    expect(store.netProfit, -1200);
    expect(store.products.firstWhere((p) => p.id == tank.id).stockQty, 5);
    final loss = store.totalDamageLoss;
    expect(
      store.processProductReturn(
        billId: bill.id,
        lineReturnQtys: {0: 1},
        reason: 'Repeat',
      ),
      isNotNull,
    );
    expect(store.totalDamageLoss, loss);
    final legacy = restored.returns.single.items.first.toMap()
      ..remove('isDamaged')
      ..remove('damageLoss');
    expect(ReturnedLineEntry.fromMap(legacy).isDamaged, isFalse);
    expect(ReturnedLineEntry.fromMap(legacy).damageLoss, 0);
  });

  test(
    'returning one of two identical packages affects only its own parts',
    () {
      final store = createStore();
      addTearDown(store.dispose);
      store.addCustomPackage(
        code: 'PKG',
        name: 'Suite',
        description: '',
        packagePrice: 3000,
        items: store.products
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
      final pkg = store.customPackages.single;
      store.addPackageToCart(packageBundle: pkg);
      store.addPackageToCart(packageBundle: pkg);
      final bill = store.completeCheckout(
        paidAmount: 6000,
        isCreditBill: false,
      )!;
      expect(
        store.processProductReturn(
          billId: bill.id,
          lineReturnQtys: {0: 1},
          reason: 'Damaged set',
          damagedLineIndexes: {0},
        ),
        isNull,
      );
      expect(store.products.every((p) => p.stockQty == 3), isTrue);
      expect(store.bills.single.lines[1].returnedQty, 1);
      expect(store.bills.single.lines[4].returnedQty, 0);
      expect(store.totalSalesRevenue, 3000);
      expect(store.totalDamageLoss, 1000);
      expect(
        store.processProductReturn(
          billId: bill.id,
          lineReturnQtys: {3: 1},
          reason: 'Usable set',
        ),
        isNull,
      );
      expect(store.products.every((p) => p.stockQty == 4), isTrue);
      expect(store.totalSalesRevenue, 0);
      expect(store.netProfit, -1000);
    },
  );

  testWidgets(
    'return dialog records damaged condition and returns page shows the loss',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      final product = store.products.firstWhere((p) => p.name == 'Commode');
      store.addSingleItemToCart(product);
      store.completeCheckout(paidAmount: 1000, isCreditBill: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BillsScreen(store: store)),
        ),
      );
      await tester.ensureVisible(find.text('Return Products'));
      await tester.tap(find.text('Return Products'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Return All Remaining'));
      await tester.pumpAndSettle();
      final checkbox = find.byKey(const ValueKey('return-damaged-0'));
      expect(tester.widget<Checkbox>(checkbox).value, isFalse);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm Return'));
      await tester.pumpAndSettle();
      expect(store.products.firstWhere((p) => p.id == product.id).stockQty, 4);
      expect(store.totalDamageLoss, 600);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReturnsScreen(store: store)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Returns & Damage Loss'), findsOneWidget);
      expect(find.text('Damaged / expired — not restocked'), findsOneWidget);
      expect(find.text('Loss at cost: Rs. 600.00'), findsOneWidget);
      expect(find.text('Refund: Rs. 1000.00'), findsNWidgets(2));
    },
  );

  test(
    'Admin cancelBillByAdmin and Cashier approval cancel reverse stock, batches, packages, profit and customer credit completely',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);

      // Product A has two stock batches with different costs so batch restoration is tested
      final pA = store.addProduct(
        sku: 'MIXER-A',
        name: 'Basin Mixer A',
        category: ProductCategory.bathware,
        unitPrice: 2000,
        costPrice: 1200,
        stockQty: 3,
        minStockLevel: 1,
        location: 'A1',
        itemsPerBox: 1,
        boxBarcode: '',
      );
      store.restockProduct(
        productId: pA.id,
        addedPieces: 4,
        buyingPrice: 1400,
        sellingPrice: 2000,
      );
      final pB = store.addProduct(
        sku: 'SEAT-B',
        name: 'Soft Seat B',
        category: ProductCategory.bathware,
        unitPrice: 1500,
        costPrice: 900,
        stockQty: 5,
        minStockLevel: 1,
        location: 'B1',
        itemsPerBox: 1,
        boxBarcode: '',
      );
      store.addCustomPackage(
        code: 'SET-AB',
        name: 'Bathroom Combo Set',
        description: '',
        packagePrice: 3200,
        items: [
          PackageItemEntry(
            productId: pA.id,
            productName: pA.name,
            sku: pA.sku,
            quantity: 1,
          ),
          PackageItemEntry(
            productId: pB.id,
            productName: pB.name,
            sku: pB.sku,
            quantity: 1,
          ),
        ],
      );

      final prodA0 = store.products.firstWhere((p) => p.id == pA.id);
      // Sell 4x Mixer A (consumes all 3 from batch 1 + 1 from batch 2) + 1x Package (1x A + 1x B)
      store.addSingleItemToCart(prodA0, quantity: 4);
      store.addPackageToCart(packageBundle: store.customPackages.single);
      final creditBill = store.completeCheckout(
        paidAmount: 2000,
        isCreditBill: true,
        customerName: 'Nimal Perera',
        customerPhone: '0771112233',
      )!;
      store.recordCustomerCreditPayment(creditBill.id, 1000);

      // Cashier requests cancellation approval, creating an open request
      store.currentRole = UserRole.cashier;
      final req = store.requestReturnOrCancel(
        bill: creditBill,
        actionType: 'CANCEL',
        reason: 'Wrong order entered',
      );
      // Cashier cannot directly call Admin cancel
      expect(
        store.cancelBillByAdmin(billId: creditBill.id),
        isNotNull,
      );

      // Switch to Admin and directly cancel the bill
      store.currentRole = UserRole.admin;
      store.currentUserName = 'Owner Admin';
      expect(store.totalCustomerCreditPending, greaterThan(0));
      expect(store.totalSalesRevenue, greaterThan(0));
      expect(store.totalCostOfGoodsSold, greaterThan(0));

      final err = store.cancelBillByAdmin(
        billId: creditBill.id,
        reason: 'Customer cancelled invoice',
      );
      expect(err, isNull);

      final cancelled = store.bills.firstWhere((b) => b.id == creditBill.id);
      expect(cancelled.status, BillStatus.cancelled);
      expect(cancelled.grandTotal, 0.0);
      expect(cancelled.paidAmount, 0.0);
      expect(cancelled.creditBalance, 0.0);
      expect(store.totalSalesRevenue, 0.0);
      expect(store.totalCostOfGoodsSold, 0.0);
      expect(store.totalCustomerCreditPending, 0.0);
      expect(store.grossProfit, 0.0);
      expect(store.totalProfit, 0.0);
      // Open approval request closed automatically
      expect(
        store.approvalRequests.firstWhere((r) => r.id == req.id).isUsed,
        isTrue,
      );

      // Exact total stock & batch-level quantities restored
      final restoredA = store.products.firstWhere((p) => p.id == pA.id);
      final restoredB = store.products.firstWhere((p) => p.id == pB.id);
      expect(restoredA.stockQty, 7);
      expect(restoredA.batches[0].quantity, 3);
      expect(restoredA.batches[1].quantity, 4);
      expect(restoredB.stockQty, 5);

      // Cannot cancel the same bill twice
      expect(store.cancelBillByAdmin(billId: creditBill.id), isNotNull);

      // Verify Cashier code-based verifyCodeAndProcessReturn ALSO zeroes credit bill totals cleanly
      store.addSingleItemToCart(restoredB, quantity: 2);
      final bill2 = store.completeCheckout(
        paidAmount: 500,
        isCreditBill: true,
        customerName: 'Kamal Silva',
        customerPhone: '0772223344',
      )!;
      final req2 = store.requestReturnOrCancel(
        bill: bill2,
        actionType: 'CANCEL',
        reason: 'Approved cancel',
      );
      store.currentRole = UserRole.cashier;
      final ok = store.verifyCodeAndProcessReturn(
        billId: bill2.id,
        enteredCode: req2.approvalCode,
      );
      expect(ok, isTrue);
      final b2After = store.bills.firstWhere((b) => b.id == bill2.id);
      expect(b2After.status, BillStatus.cancelled);
      expect(b2After.grandTotal, 0.0);
      expect(b2After.paidAmount, 0.0);
      expect(b2After.creditBalance, 0.0);
      expect(store.totalSalesRevenue, 0.0);
      expect(store.totalCustomerCreditPending, 0.0);
      expect(store.products.firstWhere((p) => p.id == pB.id).stockQty, 5);
    },
  );

  testWidgets('Admin can click Cancel Bill in BillsScreen and reverse all totals', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = createStore();
    addTearDown(store.dispose);
    store.currentRole = UserRole.admin;
    store.currentUserName = 'Owner Admin';

    final commode = store.products.firstWhere((p) => p.name == 'Commode');
    store.addSingleItemToCart(commode, quantity: 2);
    store.completeCheckout(
      paidAmount: 500,
      isCreditBill: true,
      customerName: 'Ruwan',
      customerPhone: '0773334455',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BillsScreen(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.products.firstWhere((p) => p.id == commode.id).stockQty, 3);
    expect(store.totalSalesRevenue, 2000);
    expect(store.totalCustomerCreditPending, 1500);

    await tester.ensureVisible(find.text('Cancel Bill'));
    await tester.tap(find.text('Cancel Bill'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Confirm Cancel Bill'));
    await tester.pumpAndSettle();

    expect(store.bills.single.status, BillStatus.cancelled);
    expect(store.bills.single.grandTotal, 0.0);
    expect(store.bills.single.creditBalance, 0.0);
    expect(store.totalSalesRevenue, 0.0);
    expect(store.totalCustomerCreditPending, 0.0);
    expect(store.products.firstWhere((p) => p.id == commode.id).stockQty, 5);
    expect(find.text('Cancel Bill'), findsNothing);
  });
}
