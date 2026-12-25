import 'dart:convert';
import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/login_screen.dart';
import 'package:bathware_shop_erp/screens/settings_screen.dart';
import 'package:bathware_shop_erp/services/backup_export_service.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/widgets/pin_number_pad.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await InvoiceLetterheadConfig.load(LocalDbService.disabled());
    await StationPrinterConfig.load(LocalDbService.disabled());
  });

  test('BackupExportService runs once daily, exports valid JSON, and prunes old backups', () async {
    final tempDir = await Directory.systemTemp.createTemp('erp_backup_test_');
    final db = LocalDbService.atDirectory(tempDir);
    await db.init();
    try {
      await BackupExportService.saveConfig(
        db,
        const BackupConfig(autoDailyBackup: true, retentionCount: 3),
      );

      final day1 = DateTime(2026, 12, 1, 9, 0);
      final first = await BackupExportService.runDailyBackupIfDue(
        db: db,
        snapshotBuilder: () => {
          'products': [
            {'id': 'P1', 'name': 'Basin'},
          ],
        },
        now: day1,
      );
      expect(first, isNotNull);
      expect(await first!.file.exists(), isTrue);
      final decoded =
          jsonDecode(await first.file.readAsString()) as Map<String, dynamic>;
      expect(decoded['backupVersion'], 1);
      expect(decoded['totalRecords'], 1);

      // Running again on the same day without revision change should skip cleanly.
      final sameDaySecond = await BackupExportService.runDailyBackupIfDue(
        db: db,
        snapshotBuilder: () => {'products': []},
        now: day1.add(const Duration(hours: 3)),
      );
      expect(sameDaySecond, isNull);

      // When changeRevision increments (e.g. end of day bills), today's auto backup refreshes.
      final refreshed = await BackupExportService.runDailyBackupIfDue(
        db: db,
        snapshotBuilder: () => {
          'products': [
            {'id': 'P1', 'name': 'Basin'},
          ],
          'bills': [
            {'id': 'B1', 'invoiceNo': 'INV-1'},
          ],
        },
        now: day1.add(const Duration(hours: 10)),
        changeRevision: 5,
      );
      expect(refreshed, isNotNull);
      final refreshedDecoded =
          jsonDecode(await refreshed!.file.readAsString()) as Map<String, dynamic>;
      expect(refreshedDecoded['totalRecords'], 2);

      // Export 4 more manual backups and verify retentionCount = 3 prunes extras.
      for (var i = 0; i < 4; i++) {
        await BackupExportService.exportBackup(
          db: db,
          snapshot: {'products': []},
          automatic: false,
          now: day1.add(Duration(seconds: i + 1)),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final backupDir = await BackupExportService.resolveBackupDirectory(db);
      final kept = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      expect(kept.length, 3);
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('Settings backup/diagnostics and Login cloud sync fit narrow phone screen cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = ErpStore.inMemory();
    addTearDown(store.dispose);

    await tester.pumpWidget(MaterialApp(home: LoginScreen(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('Already have a shop? Sync from Cloud'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsScreen(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Daily Local Backup & Export'), findsOneWidget);
    expect(find.text('Multi-Terminal & Live Sync Diagnostics'), findsOneWidget);
    expect(find.text('Backup Now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Super Admin can update own email/username/password/PIN and assign unique cashier PINs', () async {
    final tempDir = await Directory.systemTemp.createTemp('erp_pin_auth_');
    final db = LocalDbService.atDirectory(tempDir);
    await db.init();
    final store = ErpStore.withLocalDb(db, automaticSync: false);
    try {
      await store.init();
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'oldadmin@shop.lk',
          password: 'password123',
          setup: true,
        ),
        isNull,
      );

      final adminUid = store.currentLocalUserId!;
      expect(
        await store.updateStaffAccount(
          uid: adminUid,
          name: 'Super Owner',
          email: 'owner.strong@starglobal.lk',
          newPassword: 'StrongPassword#2026',
          newPin: '9988',
        ),
        isNull,
      );
      expect(store.currentUserName, 'Super Owner');
      expect(store.staffAccounts.single.email, 'owner.strong@starglobal.lk');
      expect(store.staffAccounts.single.hasPin, isTrue);

      // Cashier created with PIN 1122
      expect(
        await store.createCashierAccount(
          name: 'Kasun POS',
          email: 'kasun@starglobal.lk',
          password: 'cashier123',
          pin: '1122',
        ),
        isNull,
      );

      // Duplicate PIN rejected cleanly
      expect(
        await store.createCashierAccount(
          name: 'Amila POS',
          email: 'amila@starglobal.lk',
          password: 'cashier123',
          pin: '1122',
        ),
        isNotNull,
      );

      // Switch to Kasun by PIN -> tracks Kasun POS and locks role to cashier
      store.logout();
      expect(await store.loginWithPin(pin: '1122'), isNull);
      expect(store.currentRole, UserRole.cashier);
      expect(store.currentUserName, 'Kasun POS');

      // Trying Admin-only login with Kasun's PIN fails
      store.logout();
      expect(
        await store.loginWithPin(pin: '1122', expectedRole: UserRole.admin),
        isNotNull,
      );

      // Switch back via Super Admin PIN 9988 -> Admin role restored cleanly
      expect(await store.loginWithPin(pin: '9988'), isNull);
      expect(store.currentRole, UserRole.admin);
      expect(store.currentUserName, 'Super Owner');
    } finally {
      store.dispose();
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('LoginScreen Quick PIN on-screen number pad supports Admin & Cashier PINs', (tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = ErpStore.inMemory();
    addTearDown(store.dispose);

    await tester.runAsync(() async {
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'admin@demo.com',
          password: 'password123',
          setup: true,
        ),
        isNull,
      );
      expect(
        await store.updateStaffAccount(
          uid: store.currentLocalUserId!,
          name: 'Admin',
          email: 'admin@demo.com',
          newPin: '1234',
        ),
        isNull,
      );
      expect(
        await store.createCashierAccount(
          name: 'Cashier',
          email: 'cashier@demo.com',
          password: 'password123',
          pin: '5678',
        ),
        isNull,
      );
      store.logout();
    });

    await tester.pumpWidget(MaterialApp(home: LoginScreen(store: store)));
    await tester.pumpAndSettle();

    Future<void> tapPad(String digit) => tester.tap(
      find.descendant(
        of: find.byType(PinNumberPad),
        matching: find.text(digit),
      ),
    );
    await tapPad('1');
    await tapPad('2');
    await tapPad('3');
    await tapPad('4');
    await tester.pumpAndSettle();

    final submitBtn = find.text('Sign in to Admin Panel');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.runAsync(() async {
      for (var i = 0; i < 40 && !store.isAuthenticated; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(store.isAuthenticated, isTrue);
    expect(store.currentRole, UserRole.admin);

    // Cashier PIN cannot enter Admin role, but signs into Cashier POS cleanly.
    await tester.runAsync(() async {
      store.logout();
      expect(
        await store.loginWithPin(pin: '5678', expectedRole: UserRole.admin),
        isNotNull,
      );
      expect(await store.loginWithPin(pin: '5678'), isNull);
    });
    expect(store.currentRole, UserRole.cashier);
    expect(tester.takeException(), isNull);
  });

  test('Super Admin recovery key & Admin PIN password reset work offline cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('erp_recovery_test_');
    final db = LocalDbService.atDirectory(tempDir);
    await db.init();
    final store = ErpStore.withLocalDb(db, automaticSync: false);
    try {
      await store.init();
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: 'OldPassword123',
          setup: true,
        ),
        isNull,
      );
      expect(
        await store.updateStaffAccount(
          uid: store.currentLocalUserId!,
          newPin: '2468',
        ),
        isNull,
      );
      expect(store.adminHasRecoveryKey, isFalse);
      final key = await store.generateAdminRecoveryKey();
      expect(key, isNotNull);
      expect(key!.length, 19); // XXXX-XXXX-XXXX-XXXX
      expect(store.adminHasRecoveryKey, isTrue);

      store.logout();
      // Wrong key fails
      expect(
        await store.resetPasswordWithRecoveryKey(
          email: 'owner@shop.lk',
          recoveryKey: 'AAAA-BBBB-CCCC-DDDD',
          newPassword: 'NewPassword456',
        ),
        isNotNull,
      );
      // Correct recovery key resets password
      expect(
        await store.resetPasswordWithRecoveryKey(
          email: 'owner@shop.lk',
          recoveryKey: key,
          newPassword: 'NewPassword456',
        ),
        isNull,
      );
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: 'NewPassword456',
        ),
        isNull,
      );

      // Admin PIN reset works for another reset too
      store.logout();
      expect(
        await store.resetPasswordWithAdminPin(
          adminPin: '2468',
          targetEmail: 'owner@shop.lk',
          newPassword: 'PinResetPass789',
        ),
        isNull,
      );
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'owner@shop.lk',
          password: 'PinResetPass789',
        ),
        isNull,
      );
    } finally {
      store.dispose();
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('PC physical Numpad digits and NumpadEnter sign in via Quick PIN', (tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = ErpStore.inMemory();
    addTearDown(store.dispose);

    await tester.runAsync(() async {
      expect(
        await store.loginLocally(
          role: UserRole.admin,
          email: 'admin@demo.com',
          password: 'password123',
          setup: true,
        ),
        isNull,
      );
      expect(
        await store.updateStaffAccount(
          uid: store.currentLocalUserId!,
          name: 'Admin',
          email: 'admin@demo.com',
          newPin: '1234',
        ),
        isNull,
      );
      store.logout();
    });

    await tester.pumpWidget(MaterialApp(home: LoginScreen(store: store)));
    await tester.pumpAndSettle();

    // Unfocus the text field to verify Numpad keys work even without focusing the field.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.numpad1);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad2);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad3);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.runAsync(() async {
      for (var i = 0; i < 40 && !store.isAuthenticated; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(store.isAuthenticated, isTrue);
    expect(store.currentRole, UserRole.admin);
    expect(tester.takeException(), isNull);
  });
}
