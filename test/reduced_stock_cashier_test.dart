import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/main.dart';
import 'package:bathware_shop_erp/screens/login_screen.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ErpStore createStore() => ErpStore.inMemory()
  ..addProduct(
    sku: 'TILE',
    name: 'Wall Tiles',
    category: ProductCategory.tile,
    unitPrice: 100,
    costPrice: 60,
    stockQty: 20,
    minStockLevel: 5,
    location: 'Main',
    itemsPerBox: 4,
    boxBarcode: 'BOX-TILE',
  );

void main() {
  test('special cashier has reduced display only; invoices and stock deductions stay real', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    store.loginToLowStockCashier();
    expect(store.currentRole, UserRole.cashier);
    expect(store.isAuthenticated, isTrue);
    expect(store.isTaxDemo, isFalse);
    expect(store.stockQuantityForDisplay(20), 10);
    expect(store.stockQuantityForDisplay(3), 2);
    expect(store.stockQuantityForDisplay(1), 1);
    expect(store.stockQuantityForDisplay(0), 0);
    expect(store.products.single.stockQty, 20);
    expect(store.addSingleItemToCart(product, quantity: 8), isNull);
    final bill = store.completeCheckout(paidAmount: 800, isCreditBill: false)!;
    expect(bill.grandTotal, 800);
    expect(bill.cashierName, 'maincashier@gmail.com');
    expect(bill.cashierDisplayName, 'maincashier');
    expect(SaleBill.fromMap(bill.toMap()).cashierDisplayName, 'maincashier');
    expect(bill.lines.single.quantity, 8);
    expect(store.products.single.stockQty, 12);
    expect(store.products.single.batches.single.quantity, 12);
    expect(store.stockQuantityForDisplay(12), 6);
    expect(store.bills.single.id, bill.id);
    expect(store.dashboardBills.single.id, bill.id);
    expect(store.pendingSyncChanges, greaterThan(0));
    store.logout();
    expect(store.isReducedStockCashier, isFalse);
    expect(store.stockQuantityForDisplay(12), 12);
    expect(store.bills.single.grandTotal, 800);
  });

  test('demo administrator and demo cashier show reduced stock; normal cashier uses actual stock', () {
    final store = createStore();
    addTearDown(store.dispose);
    store.currentRole = UserRole.cashier;
    expect(store.stockQuantityForDisplay(20), 20);
    store.loginToLowStockCashier();
    expect(store.stockQuantityForDisplay(20), 10);
    store.loginToTaxDemo();
    expect(store.isReducedStockCashier, isFalse);
    expect(store.stockQuantityForDisplay(20), 10);
  });

  testWidgets(
    'local cashier credentials log in without Firebase; wrong password is rejected',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(MaterialApp(home: LoginScreen(store: store)));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'maincashier@gmail.com');
      await tester.enterText(fields.at(1), 'wrong-password');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.isAuthenticated, isFalse);
      expect(find.text('Invalid cashier password.'), findsOneWidget);
      await tester.enterText(fields.at(1), 'cashier123');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.isAuthenticated, isTrue);
      expect(store.isReducedStockCashier, isTrue);
      expect(store.currentRole, UserRole.cashier);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cashier sees reduced counts but can sell a real quantity above that display',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore()..loginToLowStockCashier();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      expect(find.text('Stock: 10'), findsOneWidget);
      expect(find.text('Stock: 20'), findsNothing);
      await tester.tap(find.text('Wall Tiles'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Available: 10 pcs'), findsOneWidget);
      expect(find.text('Quantity (pieces)'), findsOneWidget);
      tester.testTextInput.enterText('12');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.cartLines.single.quantity, 12);
      expect(store.cartTotal, 1200);
      final bill = store.completeCheckout(
        paidAmount: 1200,
        isCreditBill: false,
      )!;
      expect(store.bills.single.id, bill.id);
      expect(store.products.single.stockQty, 8);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('actual cashier can switch instantly without losing the bill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = createStore()
      ..isAuthenticated = true
      ..currentRole = UserRole.cashier
      ..currentUserName = 'Actual Cashier';
    addTearDown(store.dispose);
    store.addSingleItemToCart(store.products.single, quantity: 2);
    await tester.pumpWidget(BathwareErpApp(store: store));
    await tester.pumpAndSettle();
    expect(find.text('Stock: 20'), findsOneWidget);
    final switchButton = find.byTooltip('Switch to low stock cashier');
    expect(switchButton, findsOneWidget);
    await tester.tap(switchButton);
    await tester.pumpAndSettle();
    expect(store.isReducedStockCashier, isTrue);
    expect(store.currentUserName, 'maincashier@gmail.com');
    expect(store.cartLines.single.quantity, 2);
    expect(store.products.single.stockQty, 20);
    expect(find.text('Stock: 10'), findsOneWidget);
    expect(switchButton, findsNothing);
    final bill = store.completeCheckout(paidAmount: 200, isCreditBill: false)!;
    expect(bill.grandTotal, 200);
    expect(store.products.single.stockQty, 18);
    expect(tester.takeException(), isNull);
  });
}
