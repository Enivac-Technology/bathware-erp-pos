import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/widgets/barcode_label_dialog.dart';

SaleBill creditBill({
  double paid = 300,
  List<CustomerCreditPaymentEntry> payments = const [],
}) => SaleBill(
  id: 'CREDIT-1',
  invoiceNo: 'INV-CREDIT-1',
  createdAt: DateTime(2026, 11, 24, 9),
  cashierName: 'Admin',
  lines: const [
    BillLineItem(
      productId: 'P1',
      sku: 'WC',
      name: 'Commode',
      quantity: 1,
      unitPrice: 1000,
    ),
  ],
  grandTotal: 1000,
  paidAmount: paid,
  isCreditBill: true,
  creditPayments: payments,
);

void main() {
  test(
    'each receipt keeps its own amount, date and initial payment after saving',
    () {
      final store = ErpStore.inMemory()..currentUserName = 'Cashier';
      addTearDown(store.dispose);
      store.bills.add(creditBill());
      store.recordCustomerCreditPayment('CREDIT-1', 150);
      store.recordCustomerCreditPayment('CREDIT-1', 250);
      final bill = SaleBill.fromMap(store.bills.single.toMap());
      expect(bill.initialPaymentAmount, 300);
      expect(bill.creditPayments.map((p) => p.amount), [150, 250]);
      expect(bill.creditPayments.map((p) => p.id).toSet(), hasLength(2));
      expect(
        bill.creditPayments.every((p) => p.recordedBy == 'Cashier'),
        isTrue,
      );
      expect(bill.paymentHistory.map((p) => p.amount), [300, 150, 250]);
      expect(bill.paymentHistory.first.paidAt, DateTime(2026, 11, 24, 9));
      expect(bill.creditBalance, 300);
      expect(bill.paidAmount, 700);
      store.recordCustomerCreditPayment('CREDIT-1', 1000);
      expect(store.bills.single.creditPayments.last.amount, 300);
      expect(store.bills.single.creditBalance, 0);
      expect(
        store.bills.single.paymentHistory.fold<double>(
          0,
          (sum, p) => sum + p.amount,
        ),
        1000,
      );
      final count = store.bills.single.creditPayments.length;
      for (final value in [-1.0, 0.0, double.nan, double.infinity, 100.0]) {
        store.recordCustomerCreditPayment('CREDIT-1', value);
      }
      expect(store.bills.single.creditPayments, hasLength(count));
    },
  );

  testWidgets('credit invoice shows separate dated payments and total paid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bill = creditBill(
      paid: 600,
      payments: [
        CustomerCreditPaymentEntry(
          id: 'PAY2',
          amount: 200,
          paidAt: DateTime(2026, 11, 26, 11, 45),
          recordedBy: 'Cashier B@gmail.com',
        ),
        CustomerCreditPaymentEntry(
          id: 'PAY1',
          amount: 100,
          paidAt: DateTime(2026, 11, 25, 10, 30),
          recordedBy: 'Cashier A@GMAIL.COM',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBillReceiptDialog(context, bill),
              child: const Text('Open Invoice'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Invoice'));
    await tester.pumpAndSettle();
    final history = find.byKey(const ValueKey('credit-payment-history'));
    expect(history, findsOneWidget);
    for (final value in [
      '2026-11-24 09:00',
      '2026-11-25 10:30',
      '2026-11-26 11:45',
      'Rs. 300.00',
      'Rs. 100.00',
      'Rs. 200.00',
    ]) {
      expect(
        find.descendant(of: history, matching: find.text(value)),
        findsOneWidget,
      );
    }
    expect(find.text('Initial payment\nAdmin'), findsOneWidget);
    expect(find.text('Payment 1\nCashier A'), findsOneWidget);
    expect(find.text('Payment 2\nCashier B'), findsOneWidget);
    expect(find.textContaining('@gmail.com'), findsNothing);
    expect(find.textContaining('@GMAIL.COM'), findsNothing);
    final restored = SaleBill.fromMap(bill.toMap());
    expect(restored.creditPayments.first.recordedBy, 'Cashier B@gmail.com');
    expect(restored.creditPayments.first.recordedByDisplayName, 'Cashier B');
    expect(find.text('Total Paid'), findsOneWidget);
    expect(find.text('Rs. 600.00'), findsOneWidget);
    expect(find.text('Rs. 400.00'), findsOneWidget);
  });

  test('a credit invoice with no payments has an empty payment history', () {
    expect(creditBill(paid: 0).paymentHistory, isEmpty);
  });
}
