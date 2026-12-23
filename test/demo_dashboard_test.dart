import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';

SaleBill bill(
  String id,
  DateTime date,
  double total, {
  BillStatus status = BillStatus.completed,
}) => SaleBill(
  id: id,
  invoiceNo: 'INV-$id',
  createdAt: date,
  cashierName: 'Admin',
  lines: [
    BillLineItem(
      productId: 'P',
      sku: 'P',
      name: 'Product',
      quantity: 1,
      unitPrice: total,
    ),
  ],
  grandTotal: total,
  paidAmount: total,
  isCreditBill: false,
  status: status,
);

void main() {
  test('demo selects random one, two or three existing bills per day and stays stable on refresh', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    for (var day = 1; day <= 30; day++) {
      for (var i = 0; i < 8; i++) {
        store.bills.add(
          bill('$day-$i', DateTime(2026, 11, day, 10, i), 1000 + i * 100),
        );
      }
    }
    final originals = store.bills.map((b) => b.toMap()).toList();
    store.loginToTaxDemo();
    final selected = store.dashboardBills;
    final byDay = <int, List<SaleBill>>{};
    for (final invoice in selected) {
      byDay.putIfAbsent(invoice.createdAt.day, () => []).add(invoice);
      expect(store.bills.contains(invoice), isTrue);
    }
    expect(byDay, hasLength(30));
    expect(byDay.values.map((v) => v.length).toSet(), {1, 2, 3});
    for (final invoices in byDay.values) {
      expect(invoices.length, inInclusiveRange(1, 3));
      expect(
        invoices.fold<double>(0, (s, b) => s + b.grandTotal),
        lessThan(30000),
      );
    }
    expect(store.dashboardBills.map((b) => b.id), selected.map((b) => b.id));
    store.bills.setAll(0, store.bills.reversed.toList());
    expect(store.dashboardBills.map((b) => b.id), selected.map((b) => b.id));
    store.bills.setAll(0, store.bills.reversed.toList());
    expect(store.bills.map((b) => b.toMap()).toList(), originals);
    expect(store.pendingSyncChanges, 0);
  });

  test(
    'daily combined total stays strictly under Rs 30000 with currency rounding',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      for (var day = 1; day <= 30; day++) {
        for (var i = 0; i < 6; i++) {
          store.bills.add(
            bill('$day-$i', DateTime(2026, 11, day), i.isEven ? 12000 : 18000),
          );
        }
      }
      store.bills.add(
        bill('rounds-to-limit', DateTime(2026, 11, 30), 29999.999),
      );
      store.loginToTaxDemo();
      final totals = <int, double>{};
      for (final invoice in store.dashboardBills) {
        totals.update(
          invoice.createdAt.day,
          (v) => v + invoice.grandTotal,
          ifAbsent: () => invoice.grandTotal,
        );
        expect(invoice.id, isNot('rounds-to-limit'));
      }
      expect(totals, hasLength(30));
      for (final value in totals.values) expect(value, lessThan(30000));
    },
  );

  test(
    'demo excludes hidden, cancelled, returned, invalid and oversized bills',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      final day = DateTime(2026, 11, 30);
      store.bills.addAll([
        bill('valid', day, 18600),
        bill('hidden', day, 1000),
        bill('large', day, 62200),
        bill('limit', day, 30000),
        bill('zero', day, 0),
        bill('negative', day, -100),
        bill('nan', day, double.nan),
        bill('cancelled', day, 1000, status: BillStatus.cancelled),
        bill('returned', day, 1000, status: BillStatus.returned),
      ]);
      store.setBillShownInDemoDashboard(store.bills[1], false);
      store.loginToTaxDemo();
      expect(store.dashboardBills.map((b) => b.id), ['valid']);
      expect(store.totalSalesRevenue, 18600);
      expect(store.demoDashboardBills.map((b) => b.id), ['valid']);
    },
  );

  test('normal administrator retains every original bill and real totals', () {
    final store = ErpStore.inMemory();
    addTearDown(store.dispose);
    final day = DateTime(2026, 11, 30);
    store.bills.addAll([bill('small', day, 18600), bill('large', day, 62200)]);
    expect(store.dashboardBills, same(store.bills));
    expect(store.totalSalesRevenue, 80800);
    store.loginToTaxDemo();
    expect(store.totalSalesRevenue, 18600);
    store.isTaxDemo = false;
    expect(store.dashboardBills, same(store.bills));
    expect(store.totalSalesRevenue, 80800);
    expect(store.bills, hasLength(2));
  });
}
