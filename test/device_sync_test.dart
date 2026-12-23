import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/device_sync_service.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> identity({bool refresh = false}) => refresh
    ? {
        'user_id': 'device-one',
        'refresh_token': 'refresh-one',
        'id_token': 'token-one',
        'expires_in': '3600',
      }
    : {
        'localId': 'device-one',
        'refreshToken': 'refresh-one',
        'idToken': 'token-one',
        'expiresIn': '3600',
      };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sync sends changed records and deletions and refreshes saved identity after restart', () async {
    final db = LocalDbService.disabled();
    final calls = <Uri>[];
    final commits = <Map<String, dynamic>>[];
    Future<Map<String, dynamic>> request(
      Uri uri,
      Map<String, dynamic> body,
      String? token,
    ) async {
      calls.add(uri);
      if (uri.host == 'identitytoolkit.googleapis.com') {
        expect(body, {'returnSecureToken': true});
        return identity();
      }
      if (uri.host == 'securetoken.googleapis.com') {
        expect(body['refresh_token'], 'refresh-one');
        return identity(refresh: true);
      }
      expect(token, 'token-one');
      commits.add(body);
      return {};
    }

    final service = DeviceSyncService(request: request);
    final snapshot = <String, List<Map<String, dynamic>>>{
      'products': [
        {'id': 'one', 'stockQty': 10},
        {'id': 'two', 'stockQty': 20},
      ],
    };
    expect(await service.upload(db, snapshot), 2);
    expect(await service.upload(db, snapshot), 0);
    expect(commits, hasLength(1));
    snapshot['products'] = [
      {'id': 'one', 'stockQty': 9},
    ];
    expect(await service.upload(db, snapshot), 2);
    final changed = commits.last['writes'] as List;
    expect(
      changed.where((w) => (w as Map).containsKey('update')),
      hasLength(1),
    );
    expect(
      changed.where((w) => (w as Map).containsKey('delete')),
      hasLength(1),
    );
    expect(
      jsonEncode(commits),
      contains('/offline_devices/device-one/tables/products/records/'),
    );
    final reopened = DeviceSyncService(request: request);
    expect(await reopened.upload(db, snapshot), 0);
    expect(
      calls.where((u) => u.host == 'identitytoolkit.googleapis.com'),
      hasLength(1),
    );
    expect(
      calls.where((u) => u.host == 'securetoken.googleapis.com'),
      hasLength(1),
    );
    expect(await db.readSetting('device_cloud_manifest_v1'), isNotNull);
    expect(await db.readSetting('device_cloud_inflight_v1'), '[]');
    service.dispose();
    reopened.dispose();
  });

  test(
    'partial uploads retain deletion journal until successful retry',
    () async {
      final db = LocalDbService.disabled();
      var attempts = 0;
      final uploadedWrites = <Map>[];
      Future<Map<String, dynamic>> request(
        Uri uri,
        Map<String, dynamic> body,
        String? token,
      ) async {
        if (uri.host == 'identitytoolkit.googleapis.com') return identity();
        if (uri.host == 'securetoken.googleapis.com')
          return identity(refresh: true);
        attempts++;
        if (attempts == 2)
          throw const DeviceSyncException('Connection lost', offline: true);
        uploadedWrites.addAll((body['writes'] as List).cast<Map>());
        return {};
      }

      final service = DeviceSyncService(request: request);
      final snapshot = <String, List<Map<String, dynamic>>>{
        'products': List.generate(
          201,
          (i) => <String, dynamic>{'id': 'product-$i', 'stockQty': i},
        ),
      };
      await expectLater(
        service.upload(db, snapshot),
        throwsA(isA<DeviceSyncException>()),
      );
      expect(await db.readSetting('device_cloud_manifest_v1'), isNull);
      expect(
        jsonDecode((await db.readSetting('device_cloud_inflight_v1'))!) as List,
        hasLength(201),
      );
      uploadedWrites.clear();
      final reopened = DeviceSyncService(request: request);
      expect(await reopened.upload(db, {'products': []}), 201);
      expect(uploadedWrites.every((w) => w.containsKey('delete')), isTrue);
      expect(await db.readSetting('device_cloud_inflight_v1'), '[]');
      service.dispose();
      reopened.dispose();
    },
  );

  test('failed authentication preserves existing device identity', () async {
    final db = LocalDbService.disabled();
    await db.writeSetting(
      'device_cloud_identity_v1',
      jsonEncode({'uid': 'device-one', 'refreshToken': 'saved-refresh'}),
    );
    final service = DeviceSyncService(
      request: (uri, body, token) async {
        expect(uri.host, 'securetoken.googleapis.com');
        throw const DeviceSyncException('Device access revoked');
      },
    );
    await expectLater(
      service.upload(db, {'products': []}),
      throwsA(isA<DeviceSyncException>()),
    );
    expect(
      jsonDecode((await db.readSetting('device_cloud_identity_v1'))!)['uid'],
      'device-one',
    );
    service.dispose();
  });

  test(
    'offline edits survive failed upload and edits during sync remain pending',
    () async {
      final directory = await Directory.systemTemp.createTemp('erp-sync-race-');
      final db = LocalDbService.atDirectory(directory);
      var offline = true;
      var holdCommit = false;
      final entered = Completer<void>();
      final release = Completer<void>();
      final service = DeviceSyncService(
        request: (uri, body, token) async {
          if (offline)
            throw const DeviceSyncException('No internet', offline: true);
          if (uri.host == 'identitytoolkit.googleapis.com') return identity();
          if (uri.host == 'securetoken.googleapis.com')
            return identity(refresh: true);
          if (holdCommit) {
            holdCommit = false;
            entered.complete();
            await release.future;
          }
          return {};
        },
      );
      final store = ErpStore.withLocalDb(db, deviceSync: service);
      await store.init();
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: 'owner-secret',
          setup: true,
        ),
        isNull,
      );
      void add(String sku) => store.addProduct(
        sku: sku,
        name: sku,
        category: ProductCategory.bathware,
        unitPrice: 100,
        costPrice: 50,
        stockQty: 10,
        minStockLevel: 1,
        location: 'Rack A',
        itemsPerBox: 1,
        boxBarcode: '',
      );
      add('FIRST');
      final pending = store.pendingSyncChanges;
      await store.syncNow();
      expect(store.isOfflineMode, isTrue);
      expect(store.pendingSyncChanges, pending);
      expect((await db.loadAll()).products, hasLength(1));
      offline = false;
      holdCommit = true;
      final sync = store.syncNow();
      await entered.future;
      add('DURING-SYNC');
      release.complete();
      await sync;
      expect(store.pendingSyncChanges, greaterThan(0));
      expect(store.dirtyCollections, contains('products'));
      expect(store.localSaveError, isNull);
      await store.syncNow();
      expect(store.pendingSyncChanges, 0);
      expect(store.dirtyCollections, isEmpty);
      final saved = await db.loadAll();
      expect(saved.products, hasLength(2));
      expect(saved.pendingSyncChanges, 0);
      expect(store.lastSyncError, isNull);
      store.dispose();
      await db.close();
      await directory.delete(recursive: true);
    },
  );

  test(
    'background timer retries after reconnect without manual sync',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'erp-sync-reconnect-',
      );
      final db = LocalDbService.atDirectory(directory);
      var offline = true;
      final failed = Completer<void>();
      final synced = Completer<void>();
      final service = DeviceSyncService(
        request: (uri, body, token) async {
          if (offline)
            throw const DeviceSyncException('No internet', offline: true);
          if (uri.host == 'identitytoolkit.googleapis.com') return identity();
          return {};
        },
      );
      final store = ErpStore.withLocalDb(
        db,
        deviceSync: service,
        automaticSync: true,
        syncRetryInterval: const Duration(milliseconds: 50),
      );
      await store.init();
      store.addListener(() {
        if (store.lastSyncError != null && !failed.isCompleted)
          failed.complete();
        if (store.syncService.lastSyncedAt != null &&
            !store.isSyncing &&
            !synced.isCompleted)
          synced.complete();
      });
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'auto@shop.lk',
          password: 'auto-secret',
          setup: true,
        ),
        isNull,
      );
      await failed.future.timeout(const Duration(seconds: 5));
      expect(store.pendingSyncChanges, greaterThan(0));
      offline = false;
      await synced.future.timeout(const Duration(seconds: 5));
      expect(store.pendingSyncChanges, 0);
      expect(store.isOfflineMode, isFalse);
      expect(store.lastSyncError, isNull);
      store.dispose();
      await db.close();
      await directory.delete(recursive: true);
    },
  );
}
