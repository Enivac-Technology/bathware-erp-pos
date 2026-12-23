import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/screens/login_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'login has no cloud switch and validates short signup passwords locally',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = ErpStore.withLocalDb(LocalDbService.disabled());
      addTearDown(store.dispose);
      await tester.pumpWidget(MaterialApp(home: LoginScreen(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('Use existing Firebase account'), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'admin@gmail.com');
      await tester.enterText(fields.at(1), '12345');
      final submit = find.text('Create local administrator');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.text('Password must be at least 6 characters'),
        findsOneWidget,
      );
      expect(store.isAuthenticated, isFalse);
      expect(store.needsLocalSetup, isTrue);
    },
  );

  test(
    'local accounts survive restart and enforce roles and disabled status',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'erp-offline-auth-',
      );
      final db = LocalDbService.atDirectory(directory);
      final store = ErpStore.withLocalDb(db);
      await store.init();
      expect(store.isOfflineMode, isTrue);
      expect(store.syncService.isFirebaseInitialized, isFalse);
      expect(store.needsLocalSetup, isTrue);
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: '123456',
          setup: true,
        ),
        isNull,
      );
      expect(
        await store.createCashierAccount(
          name: 'Cashier',
          email: 'staff@shop.lk',
          password: '654321',
        ),
        isNull,
      );
      expect(
        await store.createCashierAccount(
          name: 'Duplicate',
          email: 'STAFF@shop.lk',
          password: '654321',
        ),
        isNotNull,
      );
      expect(
        await store.toggleStaffActive(
          store.staffAccounts.firstWhere((a) => a.isAdmin),
        ),
        isNotNull,
      );
      expect(
        await store.toggleStaffActive(
          store.staffAccounts.firstWhere((a) => !a.isAdmin),
        ),
        isNull,
      );
      store.logout();
      expect(
        await store.loginLocally(
          role: UserRole.cashier,
          email: 'staff@shop.lk',
          password: '654321',
        ),
        isNotNull,
      );
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: '123456',
        ),
        isNull,
      );
      expect(
        await store.toggleStaffActive(
          store.staffAccounts.firstWhere((a) => !a.isAdmin),
        ),
        isNull,
      );
      final raw = await db.readSetting('local_accounts_v1');
      expect(raw, isNot(contains('123456')));
      expect(raw, isNot(contains('654321')));
      store.dispose();
      await db.close();

      final reopenedDb = LocalDbService.atDirectory(directory);
      final reopened = ErpStore.withLocalDb(reopenedDb);
      await reopened.init();
      expect(reopened.needsLocalSetup, isFalse);
      expect(
        await reopened.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: 'wrong-password',
        ),
        isNotNull,
      );
      expect(
        await reopened.loginLocally(
          role: UserRole.admin,
          email: 'staff@shop.lk',
          password: '654321',
        ),
        isNotNull,
      );
      expect(reopened.isAuthenticated, isFalse);
      expect(
        await reopened.loginLocally(
          role: UserRole.cashier,
          email: 'STAFF@shop.lk',
          password: '654321',
        ),
        isNull,
      );
      expect(reopened.currentRole, UserRole.cashier);
      expect(reopened.isTaxDemo, isFalse);
      expect(reopened.isReducedStockCashier, isFalse);
      expect(
        await reopened.createCashierAccount(
          name: 'Blocked',
          email: 'blocked@shop.lk',
          password: 'blocked-secret',
        ),
        isNotNull,
      );
      reopened.dispose();
      await reopenedDb.close();
      await directory.delete(recursive: true);
    },
  );

  test(
    'rapid business saves persist records and pending changes across restart',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'erp-offline-data-',
      );
      final db = LocalDbService.atDirectory(directory);
      final store = ErpStore.withLocalDb(db);
      await store.init();
      for (var i = 0; i < 5; i++) {
        store.addProduct(
          sku: 'OFF-$i',
          name: 'Offline product $i',
          category: ProductCategory.bathware,
          unitPrice: 100,
          costPrice: 50,
          stockQty: 10,
          minStockLevel: 1,
          location: 'Rack A',
          itemsPerBox: 1,
          boxBarcode: '',
        );
      }
      store.addSingleItemToCart(store.products.first);
      final sale = store.completeCheckout(isCreditBill: false, paidAmount: 100);
      expect(sale, isNotNull);
      await store.flushLocalWrites();
      expect(store.localSaveError, isNull);
      final pending = store.pendingSyncChanges;
      store.dispose();
      await db.close();
      final reopenedDb = LocalDbService.atDirectory(directory);
      final reopened = ErpStore.withLocalDb(reopenedDb);
      await reopened.init();
      expect(reopened.products, hasLength(5));
      expect(reopened.bills.single.id, sale!.id);
      expect(reopened.bills.single.grandTotal, 100);
      expect(reopened.products.firstWhere((p) => p.sku == 'OFF-4').stockQty, 9);
      expect(reopened.products.map((p) => p.sku).toSet(), {
        'OFF-0',
        'OFF-1',
        'OFF-2',
        'OFF-3',
        'OFF-4',
      });
      expect(reopened.pendingSyncChanges, pending);
      expect(reopened.dirtyCollections, contains('products'));
      expect(await reopened.syncNow(), contains('Saved on this device'));
      reopened.dispose();
      await reopenedDb.close();
      await directory.delete(recursive: true);
    },
  );

  test('JSON fallback remains authoritative on subsequent launches', () async {
    final directory = await Directory.systemTemp.createTemp(
      'erp-offline-json-',
    );
    await File('${directory.path}/bathware_erp_local.json').writeAsString('{}');
    final db = LocalDbService.atDirectory(directory);
    await db.init();
    await db.writeSetting('marker', 'saved offline');
    await db.close();
    final reopened = LocalDbService.atDirectory(directory);
    await reopened.init();
    expect(await reopened.readSetting('marker'), 'saved offline');
    expect(await File('${directory.path}/bathware_erp.db').exists(), isFalse);
    await reopened.close();
    await directory.delete(recursive: true);
  });
}
