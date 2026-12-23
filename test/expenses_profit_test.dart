import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'daily expenses deduct accurately from gross profit to produce true net profit',
    () {
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);

      store.addProduct(
        sku: 'TILE-1',
        name: 'Glossy Tile 2x2',
        category: ProductCategory.tile,
        unitPrice: 2000,
        costPrice: 1200,
        stockQty: 50,
        minStockLevel: 5,
        location: 'A1',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TILE-1',
      );
      final prod = store.products.single;
      expect(store.addSingleItemToCart(prod, quantity: 10), isNull);
      final bill = store.completeCheckout(
        paidAmount: 20000,
        isCreditBill: false,
      );
      expect(bill, isNotNull);

      // Before expenses: Revenue = 20,000, COGS = 12,000, Gross = 8,000, Net = 8,000
      expect(store.totalSalesRevenue, 20000);
      expect(store.totalCostOfGoodsSold, 12000);
      expect(store.grossProfit, 8000);
      expect(store.totalExpenses, 0);
      expect(store.netProfit, 8000);

      // Record two daily expenses (Rs. 1,500 transport + Rs. 500 tea)
      final e1 = store.addExpense(
        title: 'Lorry unloading',
        category: 'Transport / Delivery',
        amount: 1500,
      );
      store.addExpense(
        title: 'Staff tea & snacks',
        category: 'Tea / Meals / Staff',
        amount: 500,
      );

      expect(store.todayExpenses, 2000);
      expect(store.totalExpenses, 2000);
      expect(store.grossProfit, 8000);
      expect(store.netProfit, 6000);
      expect(store.totalProfit, 6000);

      // Deleting an expense restores true net profit immediately
      expect(store.deleteExpense(e1.id), isTrue);
      expect(store.totalExpenses, 500);
      expect(store.netProfit, 7500);

      // Validation rejects empty title or non-positive amount
      expect(
        () => store.addExpense(title: '   ', category: 'Other', amount: 100),
        throwsArgumentError,
      );
      expect(
        () => store.addExpense(title: 'Bad', category: 'Other', amount: 0),
        throwsArgumentError,
      );
    },
  );

  test('expenses persist across SQLite database restart', () async {
    final tempDir = await Directory.systemTemp.createTemp('erp_expenses_test_');
    addTearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    final db1 = LocalDbService.atDirectory(tempDir);
    await db1.init();
    final store1 = ErpStore.withLocalDb(db1);
    await store1.init();
    store1.addExpense(
      title: 'Electricity bill',
      category: 'Electricity / Water',
      amount: 4250,
      note: 'CEB Dec',
    );
    await store1.flushLocalWrites();
    await db1.close();
    store1.dispose();

    final db2 = LocalDbService.atDirectory(tempDir);
    await db2.init();
    final store2 = ErpStore.withLocalDb(db2);
    await store2.init();
    expect(store2.expenses, hasLength(1));
    expect(store2.expenses.single.title, 'Electricity bill');
    expect(store2.expenses.single.amount, 4250);
    expect(store2.expenses.single.note, 'CEB Dec');
    await db2.close();
    store2.dispose();
  });
}
