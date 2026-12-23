import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ErpStore createStore() {
  final store = ErpStore.inMemory()
    ..addProduct(
      sku: 'TILE',
      name: 'Wall Tiles',
      category: ProductCategory.tile,
      unitPrice: 100,
      costPrice: 60,
      stockQty: 3,
      minStockLevel: 1,
      location: 'Rack A',
      itemsPerBox: 3,
      boxBarcode: 'BOX-TILE',
    );
  store.restockProduct(
    productId: store.products.single.id,
    addedPieces: 5,
    buyingPrice: 80,
    sellingPrice: 150,
    newLocation: 'Rack B',
  );
  return store;
}

Future<void> confirmQuantity(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
  final field = tester.widget<TextField>(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    ),
  );
  expect(field.focusNode!.hasFocus, isTrue);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'BW-54 box scanner opens its price and focused quantity without activating search',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      store.products.add(
        const ProductItem(
          id: 'PRD-1794830490063',
          sku: 'BW-54',
          name: 'Wall Tiles',
          category: ProductCategory.tile,
          unitPrice: 4800,
          costPrice: 3400,
          stockQty: 8,
          minStockLevel: 3,
          location: 'Rack A1',
          itemsPerBox: 3,
          boxBarcode: 'BOX-BW-54',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      tester.widget<TextField>(input).focusNode!.unfocus();
      await tester.pump();
      for (final character in 'BOX-BW-54-OPEN-PRD-1794830490063-B0025'.split(
        '',
      )) {
        final key = LogicalKeyboardKey.findKeyByKeyId(
          character.toLowerCase().codeUnitAt(0),
        )!;
        await tester.sendKeyEvent(key, character: character);
        await tester.pump(const Duration(milliseconds: 5));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Box Quantity — Wall Tiles'), findsOneWidget);
      expect(find.textContaining('4800.00 / pc'), findsOneWidget);
      expect(find.textContaining('1 full box = 3 pcs'), findsOneWidget);
      expect(store.cartLines, isEmpty);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.text, '3');
      expect(
        field.controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      tester.testTextInput.enterText('6');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.cartLines.single.quantity, 6);
      expect(store.cartLines.single.isFromBox, isTrue);
      expect(store.cartLines.single.unitPrice, 4800);
      expect(store.cartTotal, 28800);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'product quantity popup accepts typing and Enter without clicking its field',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      await tester.tap(find.text('Wall Tiles'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('150.00 / pc'));
      await tester.pumpAndSettle();
      final quantityField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      final field = tester.widget<TextField>(quantityField);
      expect(field.focusNode!.hasFocus, isTrue);
      expect(
        field.controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      tester.testTextInput.enterText('6');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.cartLines, isEmpty);
      expect(
        find.textContaining('Cannot exceed available stock'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(quantityField).focusNode!.hasFocus,
        isTrue,
      );
      tester.testTextInput.enterText('3');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.cartLines.single.quantity, 3);
      expect(store.cartLines.single.unitPrice, 150);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('Qty: 3'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(quantityField).focusNode!.hasFocus,
        isTrue,
      );
      expect(
        tester.widget<TextField>(quantityField).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      tester.testTextInput.enterText('2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.cartLines.single.quantity, 2);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('scanners without Enter open a full-box quantity popup once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final code = product.stockLabelCode(product.batches.last, 1, box: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PosScreen(store: store)),
      ),
    );
    final input = find.byKey(const ValueKey('pos-barcode-input'));
    await tester.enterText(input, code);
    await tester.pump(const Duration(milliseconds: 400));
    expect(store.cartLines, isEmpty);
    await confirmQuantity(tester);
    expect(store.cartLines.single.quantity, 3);
    expect(store.cartLines.single.unitPrice, 150);
    expect(store.cartTotal, 450);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(seconds: 1));
    expect(store.cartLines, hasLength(1));
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'slow manual SKU search does not add an item and pending scans stop on disposal',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      for (var i = 1; i <= 4; i++) {
        await tester.enterText(input, 'TILE'.substring(0, i));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(store.cartLines, isEmpty);
      await tester.enterText(input, 'BOX-TILE');
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 1));
      expect(store.cartLines, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rapid scanner keys work after search loses focus, with or without Enter',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      await tester.pumpAndSettle();
      for (final terminator in [false, true]) {
        tester.widget<TextField>(input).focusNode!.unfocus();
        await tester.pump();
        for (final character in 'TILE'.split('')) {
          final key = LogicalKeyboardKey.findKeyByKeyId(
            character.toLowerCase().codeUnitAt(0),
          )!;
          await tester.sendKeyEvent(key, character: character);
          await tester.pump(const Duration(milliseconds: 15));
        }
        if (terminator) await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 400));
        await confirmQuantity(tester);
      }
      expect(store.cartLines.single.quantity, 2);
      expect(store.cartLines.single.unitPrice, 100);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hardware Enter adds exactly once and cancels automatic submission',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      await tester.enterText(input, 'TILE');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(seconds: 1));
      expect(store.cartLines, isEmpty);
      await confirmQuantity(tester);
      expect(store.cartLines.single.quantity, 1);
      expect(tester.takeException(), isNull);
    },
  );

  test('item labels add one piece from the correct batch and repeat scans increase quantity', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final old = product.stockLabelCode(product.batches.first, 1);
    final newer = product.stockLabelCode(product.batches.last, 9);
    expect(store.addBarcodeToCart(' $newer\r\n'), isNull);
    expect(store.addBarcodeToCart(newer.toLowerCase()), isNull);
    expect(store.addBarcodeToCart(old), isNull);
    expect(store.cartLines.map((l) => l.quantity), [2, 1]);
    expect(store.cartLines.map((l) => l.unitPrice), [150, 100]);
    expect(store.cartTotal, 400);
    expect(store.products.single.stockQty, 8);
  });

  test('box labels automatically add a full box using its batch price', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final code = product.stockLabelCode(product.batches.last, 1, box: true);
    expect(store.addBarcodeToCart(code), isNull);
    expect(store.cartLines.single.quantity, 3);
    expect(store.cartLines.single.isFromBox, isTrue);
    expect(store.cartLines.single.unitPrice, 150);
    expect(store.cartTotal, 450);
    expect(store.addBarcodeToCart(code), isNotNull);
    expect(store.cartLines.single.quantity, 3);
    final bill = store.completeCheckout(paidAmount: 450, isCreditBill: false)!;
    expect(bill.lines.single.quantity, 3);
    expect(bill.lines.single.unitPrice, 150);
    expect(bill.lines.single.lineTotal, 450);
    expect(bill.grandTotal, 450);
    expect(store.products.single.batches.map((b) => b.quantity), [3, 2]);
  });

  test('legacy labels and exact SKU or box codes work; partial and unknown codes do not sell', () {
    final store = createStore();
    addTearDown(store.dispose);
    expect(store.addBarcodeToCart('TILE-S0001'), isNull);
    expect(store.addBarcodeToCart('tile'), isNull);
    expect(store.addBarcodeToCart('BOX-TILE-B0001'), isNull);
    expect(store.cartLines.map((l) => l.quantity), [2, 3]);
    expect(store.addBarcodeToCart('TI'), isNotNull);
    expect(store.addBarcodeToCart('UNKNOWN'), isNotNull);
    expect(store.addBarcodeToCart(''), isNotNull);
    expect(store.cartLines, hasLength(2));
    store.clearCart();
    expect(store.addBarcodeToCart('BOX-TILE'), isNull);
    expect(store.cartLines.single.quantity, 3);
  });

  test('sold-out selected batches never silently switch to another batch', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final code = product.stockLabelCode(product.batches.first, 1);
    for (var i = 0; i < 3; i++) expect(store.addBarcodeToCart(code), isNull);
    expect(store.addBarcodeToCart(code), isNotNull);
    expect(store.cartLines.single.quantity, 3);
    expect(store.cartLines.single.unitPrice, 100);
    expect(store.remainingStockForProduct(product), 5);
  });

  test('shared model codes require a specific part label', () {
    final store = ErpStore.inMemory()
      ..addProductWithParts(
        sku: 'WC',
        name: 'Commode Set',
        category: ProductCategory.bathware,
        sellingPrice: 5000,
        location: 'Main',
        parts: const [
          ProductPartInput(
            name: 'Tank',
            sellingPrice: 2000,
            costPrice: 1000,
            stockQty: 4,
            quantityPerProduct: 1,
          ),
          ProductPartInput(
            name: 'Bowl',
            sellingPrice: 3000,
            costPrice: 1500,
            stockQty: 4,
            quantityPerProduct: 1,
          ),
        ],
      );
    addTearDown(store.dispose);
    expect(store.addBarcodeToCart('WC'), isNotNull);
    expect(store.cartLines, isEmpty);
    final part = store.products.first;
    expect(
      store.addBarcodeToCart(part.stockLabelCode(part.batches.single, 1)),
      isNull,
    );
    expect(store.cartLines.single.productId, part.id);
    expect(store.cartLines.single.quantity, 1);
    expect(store.cartLines.single.unitPrice, part.unitPrice);
  });

  testWidgets(
    'Enter scans open quantity and restore scanner focus after confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      final product = store.products.single;
      final code = product.stockLabelCode(product.batches.last, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      for (var i = 0; i < 2; i++) {
        await tester.enterText(input, code);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await confirmQuantity(tester);
        final field = tester.widget<TextField>(input);
        expect(field.controller!.text, isEmpty);
        expect(field.focusNode!.hasFocus, isTrue);
        expect(store.cartLines.single.quantity, i + 1);
      }
      expect(store.cartLines.single.unitPrice, 150);
      expect(find.text('Select Stock - Wall Tiles'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Tab scanner opens box quantity and unknown scans leave the bill unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PosScreen(store: store)),
        ),
      );
      final input = find.byKey(const ValueKey('pos-barcode-input'));
      final product = store.products.single;
      await tester.enterText(
        input,
        product.stockLabelCode(product.batches.last, 1, box: true),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(store.cartLines, isEmpty);
      await confirmQuantity(tester);
      expect(store.cartLines.single.quantity, 3);
      expect(store.cartLines.single.unitPrice, 150);
      expect(store.cartTotal, 450);
      expect(
        find.textContaining('3 pcs x Rs. 150.00 = Rs. 450.00'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(input, 'UNKNOWN');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No product found for barcode'),
        findsOneWidget,
      );
      expect(store.cartLines.single.quantity, 3);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
