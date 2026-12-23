import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    InvoiceLetterheadConfig.hideStockFromCashier = false;
  });

  testWidgets(
    'PosScreen displays tile size & shade and obeys hideStockFromCashier for normal Cashier while preserving reduced-stock demo 7788',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = ErpStore.inMemory();
      addTearDown(store.dispose);

      store.addProduct(
        sku: 'TILE-MARB-01',
        name: 'Marble Gloss Tile',
        category: ProductCategory.tile,
        unitPrice: 2200,
        costPrice: 1600,
        stockQty: 20,
        minStockLevel: 2,
        location: 'Bay T2',
        itemsPerBox: 4,
        boxBarcode: 'BOX-TILE-MARB-01',
        tileSize: '60x60 cm',
        shadeBatch: 'SH-A',
      );

      // 1. Normal Cashier sees real stock & tile size by default
      store.isAuthenticated = true;
      store.currentRole = UserRole.cashier;
      store.currentUserName = 'Cashier Counter';
      store.isReducedStockCashier = false;
      InvoiceLetterheadConfig.hideStockFromCashier = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: store,
              builder: (_, _) => PosScreen(store: store),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Size: 60x60 cm • SH-A'), findsOneWidget);
      expect(find.text('Stock: 20'), findsOneWidget);

      // 2. Enabling hideStockFromCashier hides exact piece count for normal Cashier
      InvoiceLetterheadConfig.hideStockFromCashier = true;
      store.notifyListeners();
      await tester.pumpAndSettle();

      expect(find.text('Size: 60x60 cm • SH-A'), findsOneWidget);
      expect(find.text('Stock: 20'), findsNothing);
      expect(find.text('In Stock'), findsOneWidget);

      // 3. Demo Low-Stock Cashier (7788) keeps its reduced display (ceil(20/2) = 10)
      store.loginToLowStockCashier();
      await tester.pumpAndSettle();

      expect(find.text('Size: 60x60 cm • SH-A'), findsOneWidget);
      expect(find.text('Stock: 10'), findsOneWidget);
    },
  );
}
