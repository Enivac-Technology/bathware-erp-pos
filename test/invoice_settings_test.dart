import 'dart:io';
import 'dart:convert';

import 'package:bathware_shop_erp/screens/settings_screen.dart';
import 'package:bathware_shop_erp/services/invoice_print_service.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/local_db_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await InvoiceLetterheadConfig.load(LocalDbService.disabled());
  });

  test(
    'old saved headers with absent or null conditions keep their details',
    () async {
      final storage = LocalDbService.disabled();
      for (final extra in [
        <String, dynamic>{},
        {'billConditions': null, 'returnNotice': null},
      ]) {
        await storage.writeSetting(
          InvoiceLetterheadConfig.storageKey,
          jsonEncode({
            'companyName': 'Existing Shop',
            'phone': '0771234567',
            ...extra,
          }),
        );
        await InvoiceLetterheadConfig.load(storage);
        expect(InvoiceLetterheadConfig.companyName, 'Existing Shop');
        expect(InvoiceLetterheadConfig.phone, '0771234567');
        expect(
          InvoiceLetterheadConfig.current.billConditions,
          InvoiceLetterheadConfig.sinhalaConditions,
        );
        expect(
          InvoiceLetterheadConfig.current.returnNotice,
          InvoiceLetterheadConfig.sinhalaCollectionNotice,
        );
      }
    },
  );

  test('Sinhala footer upgrade preserves custom terms and later intentional clearing', () async {
    final storage = LocalDbService.disabled();
    await storage.writeSetting(
      InvoiceLetterheadConfig.storageKey,
      jsonEncode({
        'companyName': 'My shop',
        'billConditions': 'Custom shop conditions',
        'returnNotice': '',
      }),
    );
    await InvoiceLetterheadConfig.load(storage);
    expect(
      InvoiceLetterheadConfig.current.billConditions,
      'Custom shop conditions',
    );
    expect(
      InvoiceLetterheadConfig.current.returnNotice,
      InvoiceLetterheadConfig.sinhalaCollectionNotice,
    );
    await InvoiceLetterheadConfig.save(
      const InvoiceLetterhead(
        companyName: 'My shop',
        tagline: '',
        address: '',
        phone: '',
        email: '',
        footerNote: '',
        billConditions: '',
        returnNotice: '',
      ),
    );
    await InvoiceLetterheadConfig.load(storage);
    expect(InvoiceLetterheadConfig.current.billConditions, '');
    expect(InvoiceLetterheadConfig.current.returnNotice, '');
  });

  test('nullable optional conditions always expose printable strings', () {
    const value = InvoiceLetterhead(
      companyName: 'Shop',
      tagline: '',
      address: '',
      phone: '',
      email: '',
      footerNote: '',
      billConditions: null,
      returnNotice: null,
    );
    expect(value.billConditions, '');
    expect(value.returnNotice, '');
  });

  test('bill header survives closing and reopening local storage', () async {
    final folder = await Directory.systemTemp.createTemp('erp_bill_settings_');
    var storage = LocalDbService.atDirectory(folder);
    try {
      await storage.init();
      await InvoiceLetterheadConfig.load(storage);
      expect(InvoiceLetterheadConfig.labelSize, StockLabelSize.mm30x50);
      await InvoiceLetterheadConfig.save(
        const InvoiceLetterhead(
          companyName: 'New Ceramic Shop',
          tagline: 'Quality bathware',
          address: '42 Main Street',
          phone: '0771234567',
          email: 'shop@example.com',
          footerNote: 'Keep this receipt for warranty.',
          billConditions: 'භාණ්ඩ පරීක්ෂා කර රැගෙන යන්න.',
          returnNotice: 'Collect goods within 20 days.',
        ),
        stockLabelSize: StockLabelSize.mm40x60,
        horizontalOffsetMm: 2.0,
      );
      await storage.close();
      await InvoiceLetterheadConfig.load(LocalDbService.disabled());
      storage = LocalDbService.atDirectory(folder);
      await storage.init();
      await InvoiceLetterheadConfig.load(storage);
      expect(InvoiceLetterheadConfig.labelSize, StockLabelSize.mm40x60);
      expect(InvoiceLetterheadConfig.labelHorizontalOffsetMm, 2.0);
      expect(InvoiceLetterheadConfig.companyName, 'New Ceramic Shop');
      expect(InvoiceLetterheadConfig.tagline, 'Quality bathware');
      expect(InvoiceLetterheadConfig.address, '42 Main Street');
      expect(InvoiceLetterheadConfig.phone, '0771234567');
      expect(InvoiceLetterheadConfig.email, 'shop@example.com');
      expect(
        InvoiceLetterheadConfig.current.billConditions,
        'භාණ්ඩ පරීක්ෂා කර රැගෙන යන්න.',
      );
      expect(
        InvoiceLetterheadConfig.current.returnNotice,
        'Collect goods within 20 days.',
      );
      expect(
        InvoiceLetterheadConfig.footerNote,
        'Keep this receipt for warranty.',
      );
    } finally {
      await storage.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('settings validates, previews edits and saves the header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await InvoiceLetterheadConfig.load(LocalDbService.disabled());
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SettingsScreen())),
    );
    await tester.tap(find.byType(DropdownButtonFormField<StockLabelSize>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(StockLabelSize.mm40x60.settingLabel).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '');
    await tester.ensureVisible(find.text('Save settings'));
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a shop / company name.'), findsOneWidget);
    expect(
      InvoiceLetterheadConfig.companyName,
      InvoiceLetterheadConfig.defaults.companyName,
    );
    await tester.enterText(find.byType(TextField).at(0), 'My Bathware Shop');
    expect(find.text('My Bathware Shop'), findsWidgets);
    await tester.ensureVisible(find.text('Save settings'));
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings saved.'), findsOneWidget);
    expect(InvoiceLetterheadConfig.companyName, 'My Bathware Shop');
    expect(InvoiceLetterheadConfig.labelSize, StockLabelSize.mm40x60);
  });
}
