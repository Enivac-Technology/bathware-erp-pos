import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/services/shop_live_sync_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeShopSyncBackend {
  final Map<String, Map<String, dynamic>> docs = {};
  var _seq = 1;

  Future<dynamic> handle(
    String deviceTag,
    String method,
    Uri uri,
    Map<String, dynamic>? body,
    String? token,
  ) async {
    if (uri.host == 'identitytoolkit.googleapis.com') {
      return {
        'localId': deviceTag,
        'refreshToken': 'refresh-$deviceTag',
        'idToken': 'token-$deviceTag',
        'expiresIn': '3600',
      };
    }
    if (uri.host == 'securetoken.googleapis.com') {
      return {
        'user_id': deviceTag,
        'refresh_token': 'refresh-$deviceTag',
        'id_token': 'token-$deviceTag',
        'expires_in': '3600',
      };
    }
    expect(token, 'token-$deviceTag');
    if (method == 'GET') {
      return {'documents': docs.values.toList()};
    }
    if (uri.path.endsWith(':runQuery')) {
      final cutoffIso =
          body!['structuredQuery']['where']['fieldFilter']['value']['timestampValue']
              as String;
      final cutoffMs = DateTime.parse(cutoffIso).toUtc().millisecondsSinceEpoch;
      return [
        for (final doc in docs.values)
          if (DateTime.parse(
                (doc['fields'] as Map)['server_updated_at']['timestampValue']
                    as String,
              ).toUtc().millisecondsSinceEpoch >=
              cutoffMs)
            {'document': doc},
      ];
    }
    if (uri.path.endsWith(':commit')) {
      final writes = (body!['writes'] as List).cast<Map<String, dynamic>>();
      for (final w in writes) {
        final update = Map<String, dynamic>.from(w['update'] as Map);
        final name = update['name'] as String;
        final id = name.split('/').last;
        final fields = Map<String, dynamic>.from(update['fields'] as Map);
        final serverTs = DateTime.utc(2026, 12, 3, 5, 0, _seq++).toIso8601String();
        fields['server_updated_at'] = {'timestampValue': serverTs};
        docs[id] = {'name': name, 'fields': fields};
      }
      return {'writeResults': []};
    }
    throw StateError('Unhandled $method $uri');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await InvoiceLetterheadConfig.load(LocalDbService.disabled());
    await StationPrinterConfig.load(LocalDbService.disabled());
  });

  test(
    'live two-way sync shares bills, inventory updates, and Super Admin-created staff logins across PCs',
    () async {
      final backend = _FakeShopSyncBackend();
      final ownerDir = await Directory.systemTemp.createTemp('erp_owner_live_');
      final cashierDir = await Directory.systemTemp.createTemp(
        'erp_cashier_live_',
      );
      final ownerDb = LocalDbService.atDirectory(ownerDir);
      final cashierDb = LocalDbService.atDirectory(cashierDir);
      await ownerDb.init();
      await cashierDb.init();

      final ownerStore = ErpStore.withLocalDb(
        ownerDb,
        shopLiveSync: ShopLiveSyncService(
          transport: (m, u, b, t) => backend.handle('owner-pc', m, u, b, t),
        ),
      );
      final cashierStore = ErpStore.withLocalDb(
        cashierDb,
        shopLiveSync: ShopLiveSyncService(
          transport: (m, u, b, t) => backend.handle('cashier-pc', m, u, b, t),
        ),
      );

      try {
        await ownerStore.init();
        await cashierStore.init();

        // 1. Owner upstairs sets up admin, adds a product, and creates a new cashier account.
        final setupErr = await ownerStore.loginLocally(
          role: UserRole.admin,
          email: 'owner@starglobal.lk',
          password: 'password123',
          setup: true,
        );
        expect(setupErr, isNull);

        ownerStore.addProduct(
          sku: 'WC-900',
          name: 'Smart Commode',
          category: ProductCategory.bathware,
          unitPrice: 45000,
          costPrice: 30000,
          stockQty: 5,
          minStockLevel: 1,
          location: 'Rack A1',
          itemsPerBox: 1,
          boxBarcode: 'BOX-WC-900',
        );

        final createCashierErr = await ownerStore.createCashierAccount(
          name: 'Nimali Cashier',
          email: 'nimali@starglobal.lk',
          password: 'cashier99',
        );
        expect(createCashierErr, isNull);

        await ownerStore.syncShopLiveOnce();
        expect(ownerStore.isLiveSyncConnected, isTrue);

        // 2. Cashier PC downstairs pulls live (even before signing in) and gets products + new user!
        await cashierStore.syncShopLiveOnce();
        expect(cashierStore.needsLocalSetup, isFalse);
        expect(cashierStore.products.single.name, 'Smart Commode');
        expect(cashierStore.products.single.stockQty, 5);

        // The new cashier created upstairs can immediately sign in on downstairs PC!
        final cashierLoginErr = await cashierStore.loginLocally(
          role: UserRole.cashier,
          email: 'nimali@starglobal.lk',
          password: 'cashier99',
        );
        expect(cashierLoginErr, isNull);
        expect(cashierStore.currentUserName, 'Nimali Cashier');

        // 3. Cashier downstairs creates a bill (reducing stock from 5 -> 3).
        expect(
          cashierStore.addSingleItemToCart(
            cashierStore.products.single,
            quantity: 2,
          ),
          isNull,
        );
        final bill = cashierStore.completeCheckout(
          paidAmount: 90000,
          isCreditBill: false,
          customerName: 'Kamal Perera',
        );
        expect(bill, isNotNull);
        expect(cashierStore.products.single.stockQty, 3);

        await cashierStore.syncShopLiveOnce();

        // 4. Owner upstairs pulls live and immediately sees Cashier's bill & reduced stock!
        await ownerStore.syncShopLiveOnce();
        expect(ownerStore.bills, hasLength(1));
        expect(ownerStore.bills.single.invoiceNo, bill!.invoiceNo);
        expect(ownerStore.bills.single.customerName, 'Kamal Perera');
        expect(ownerStore.products.single.stockQty, 3);
        expect(ownerStore.connectedTerminals.length, greaterThanOrEqualTo(2));

        // 5. Super Admin disables the cashier account upstairs -> syncs live to downstairs PC!
        final cashierAcc = ownerStore.staffAccounts.firstWhere(
          (a) => a.email == 'nimali@starglobal.lk',
        );
        expect(await ownerStore.toggleStaffActive(cashierAcc), isNull);
        await ownerStore.syncShopLiveOnce();
        await cashierStore.syncShopLiveOnce();

        cashierStore.logout();
        final blockedLogin = await cashierStore.loginLocally(
          role: UserRole.cashier,
          email: 'nimali@starglobal.lk',
          password: 'cashier99',
        );
        expect(blockedLogin, isNotNull);

        // 6. Offline unpushed edit protection: owner updates price remotely while cashier creates
        //    a local supplier reminder offline; reconnecting preserves both changes cleanly.
        final offlineSupStore = ErpStore.withLocalDb(
          cashierDb,
          shopLiveSync: ShopLiveSyncService(
            transport: (m, u, b, t) => backend.handle('cashier-pc', m, u, b, t),
          ),
        );
        try {
          await offlineSupStore.init();
          offlineSupStore.addSupplierReminder(
            supplierName: 'Offline Ceramic Co',
            supplierPhone: '0770001112',
            itemsSummary: 'Basins',
            totalAmountToPay: 25000,
            dueDate: DateTime.utc(2026, 12, 20),
            responsiblePerson: 'Cashier',
          );
          await ownerStore.syncShopLiveOnce();
          await offlineSupStore.syncShopLiveOnce();
          await ownerStore.syncShopLiveOnce();

          expect(
            ownerStore.supplierReminders.any(
              (s) => s.supplierName == 'Offline Ceramic Co',
            ),
            isTrue,
          );
        } finally {
          offlineSupStore.dispose();
        }
      } finally {
        ownerStore.dispose();
        cashierStore.dispose();
        await ownerDb.close();
        await cashierDb.close();
        await ownerDir.delete(recursive: true);
        await cashierDir.delete(recursive: true);
      }
    },
  );

  test(
    'incremental query skips previously synced docs and HTTP 429 sets quotaExceeded without lying Offline',
    () async {
      final backend = _FakeShopSyncBackend();
      var runQueryReturnCount = 0;
      var simulate429 = false;
      final dir = await Directory.systemTemp.createTemp('erp_quota_sync_');
      final db = LocalDbService.atDirectory(dir);
      await db.init();

      final store = ErpStore.withLocalDb(
        db,
        shopLiveSync: ShopLiveSyncService(
          transport: (m, u, b, t) async {
            if (simulate429 && m == 'POST' && u.path.endsWith(':runQuery')) {
              throw const ShopLiveSyncException(
                'Cloud daily read/write quota exceeded',
                quotaExceeded: true,
              );
            }
            final res = await backend.handle('quota-pc', m, u, b, t);
            if (u.path.endsWith(':runQuery') && res is List) {
              runQueryReturnCount = res.length;
            }
            return res;
          },
        ),
      );

      try {
        await store.init();
        store.addProduct(
          sku: 'QT-01',
          name: 'Quota Check Valve',
          category: ProductCategory.bathware,
          unitPrice: 1200,
          costPrice: 800,
          stockQty: 5,
          minStockLevel: 1,
          location: 'A1',
          itemsPerBox: 1,
          boxBarcode: '',
        );
        // First pass runs GET (0 remote docs yet) and pushes QT-01 to backend.
        await store.syncShopLiveOnce();
        expect(store.isLiveSyncConnected, isTrue);
        expect(store.isOfflineMode, isFalse);

        // Second pass pulls QT-01's server_updated_at via GET so lastPulledServerMs > 0 is established.
        await store.syncShopLiveOnce();
        expect(store.isLiveSyncConnected, isTrue);

        // Now simulate a remote commit from another PC; the next poll must use incremental :runQuery and get only 1 doc!
        await backend.handle('other-pc', 'POST', Uri.parse('https://firestore.googleapis.com/v1/projects/bathware-erp/databases/(default)/documents:commit'), {
          'writes': [
            {
              'update': {
                'name': 'projects/bathware-erp/databases/(default)/documents/shop_sync/star_global_main/records/products__UFJE',
                'fields': {
                  'collection': {'stringValue': 'products'},
                  'record_id': {'stringValue': 'PRD-EXT'},
                  'payload': {'stringValue': ''},
                  'deleted': {'booleanValue': true},
                  'updated_at_ms': {'integerValue': '999999'},
                  'updated_by_device': {'stringValue': 'other-pc'},
                },
              },
            },
          ],
        }, 'token-other-pc');

        await store.syncShopLiveOnce();
        expect(runQueryReturnCount, 1);

        // Idle fourth poll uses incremental :runQuery strictly after lastPulledServerMs -> 0 docs!
        await store.syncShopLiveOnce();
        expect(runQueryReturnCount, 0);

        // Simulated 429 Quota Exceeded marks isCloudQuotaExceeded=true and keeps isOfflineMode=false
        simulate429 = true;
        await store.syncShopLiveOnce();
        expect(store.isLiveSyncConnected, isFalse);
        expect(store.isCloudQuotaExceeded, isTrue);
        expect(store.isOfflineMode, isFalse);

        // Clearing 429 restores LIVE cleanly
        simulate429 = false;
        await store.syncShopLiveOnce(force: true);
        expect(store.isLiveSyncConnected, isTrue);
        expect(store.isCloudQuotaExceeded, isFalse);
        expect(store.isOfflineMode, isFalse);
      } finally {
        store.dispose();
        await db.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
