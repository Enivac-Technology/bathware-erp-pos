import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/invoice_print_service.dart';
import 'package:bathware_shop_erp/services/label_print_service.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/thermal_print_service.dart';
import 'package:bathware_shop_erp/screens/inventory_screen.dart';
import 'package:bathware_shop_erp/screens/pos_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart' show OutputType, PdfRaster, Printer;

import 'invoice_print_test.dart' show pdfContents;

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
      location: 'Old Rack',
      itemsPerBox: 3,
      boxBarcode: 'BOX-TILE',
    );
  store.restockProduct(
    productId: store.products.single.id,
    addedPieces: 5,
    buyingPrice: 87654.32,
    sellingPrice: 150,
    newLocation: 'New Rack',
  );
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('net.nfet.printing');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    InvoiceLetterheadConfig.labelSize = StockLabelSize.mm30x50;
  });

  test('saved label sizes control thermal pages and sheet pagination without location', () async {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    for (final size in StockLabelSize.values) {
      InvoiceLetterheadConfig.labelSize = size;
      final content = pdfContents(
        await LabelPrintService.buildThermalPdf(
          product: product,
          batch: product.batches.last,
          count: 1,
          startSequence: 1,
        ),
      );
      final expectedMediaBox = switch (size) {
        StockLabelSize.mm25x38 => '/MediaBox[0 0 107.71654 70.86614]',
        StockLabelSize.mm30x50 => '/MediaBox[0 0 141.73228 85.03937]',
        StockLabelSize.mm40x60 => '/MediaBox[0 0 170.07874 113.38583]',
      };
      expect(content, contains(expectedMediaBox));
      expect(content, isNot(contains('Loc:')));
      expect(content, isNot(contains('Rack')));
      final sheet = pdfContents(
        await LabelPrintService.buildPdf(
          product: product,
          batch: product.batches.last,
          count: 10,
          startSequence: 1,
        ),
      );
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(sheet),
        hasLength(size == StockLabelSize.mm40x60 ? 2 : 1),
      );
    }
  });

  test('compact labels preserve batch identity and have two-dot barcode modules with quiet zones', () {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final batch = product.batches.last;
    final restored = ProductItem.fromMap(product.toMap());
    for (final box in [false, true]) {
      final code = product.stockLabelCode(batch, 17, box: box);
      expect(code, matches(r'^[0-9]{24}$'));
      expect(
        restored.stockLabelCode(restored.batches.last, 17, box: box),
        code,
      );
      expect(product.batchIdForBarcode(code), batch.id);
      expect(product.isBoxBarcode(code), box);
      expect(product.stockLabelCode(batch, 18, box: box), isNot(code));
      expect(
        product.stockLabelCode(product.batches.first, 17, box: box),
        isNot(code),
      );
      final width = LabelPrintService.barcodeWidth(code);
      final dots = width * 203 / PdfPageFormat.inch;
      expect(dots, closeTo(334, 0.0001));
      expect(
        (LabelPrintService.labelWidth - width) * 203 / PdfPageFormat.inch / 2,
        greaterThanOrEqualTo(20),
      );
      for (final bar in pw.Barcode.code128(
        useCode128A: false,
        useCode128B: false,
      ).make(code, width: dots, height: 64, drawText: false)) {
        final dynamic element = bar;
        final double barDots = element.width;
        expect(barDots, closeTo((barDots / 2).round() * 2, 0.0001));
        expect(barDots, greaterThanOrEqualTo(2));
      }
      final legacy =
          '${box ? product.boxBarcode : product.labelCode}-${batch.id}-${box ? 'B' : 'S'}0017';
      expect(product.batchIdForBarcode(legacy), batch.id);
      expect(product.isBoxBarcode(legacy), box);
    }
  });

  test('TSPL prints each label image exactly once and preserves black pixel polarity', () {
    final image = PdfRaster(
      2,
      2,
      Uint8List.fromList([
        0,
        0,
        0,
        255,
        255,
        255,
        255,
        255,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        255,
      ]),
    );
    final data = latin1.decode(
      ThermalPrintService.encodeLabels(
        [image, image],
        widthMm: 50,
        heightMm: 30,
        gapMm: 3,
      ),
    );
    expect(data, startsWith('SIZE 50.00 mm,30.00 mm\r\nGAP 3.00 mm,0 mm\r\n'));
    expect(
      data,
      contains('DIRECTION 0,0\r\nREFERENCE 0,0\r\nSHIFT 0\r\nOFFSET 0 mm\r\n'),
    );
    expect('PRINT 1,1\r\n'.allMatches(data), hasLength(2));
    expect(data, contains('DENSITY 10\r\n'));
    expect('CLS\r\n'.allMatches(data), hasLength(2));
    expect('BITMAP 0,0,1,2,0,\x7f\xbf\r\n'.allMatches(data), hasLength(2));
    expect(data, endsWith('PRINT 1,1\r\n'));
  });

  Future<dynamic> callback(String method, Map<String, dynamic> args) {
    final result = Completer<dynamic>();
    messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall(method, args)),
      (reply) => result.complete(codec.decodeEnvelope(reply!)),
    );
    return result.future;
  }

  test('thermal stock labels have one fixed-size row per code and stop at the last gap', () async {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final batch = product.batches.last;
    for (final box in [false, true]) {
      final content = pdfContents(
        await LabelPrintService.buildThermalPdf(
          product: product,
          batch: batch,
          count: 3,
          startSequence: 7,
          boxMode: box,
        ),
      );
      expect(RegExp(r'/Type\s*/Page\b').allMatches(content), hasLength(3));
      expect(
        RegExp(r'/MediaBox\s*\[0 0 141\.73228 85\.03937\]').allMatches(content),
        hasLength(3),
      );
      for (var i = 7; i <= 9; i++) {
        expect(content, contains(product.stockLabelCode(batch, i, box: box)));
      }
      expect(content, contains('150.00'));
      expect(content, isNot(contains('New')));
      expect(content, isNot(contains('Rack')));
      expect(content, isNot(contains('87654.32')));
    }
  });

  for (final scenario in [
    (accepted: false, size: StockLabelSize.mm30x50),
    (accepted: true, size: StockLabelSize.mm25x38),
    (accepted: true, size: StockLabelSize.mm30x50),
    (accepted: true, size: StockLabelSize.mm40x60),
  ]) {
    final accepted = scenario.accepted;
    testWidgets(
      'thermal one-label printing advances sequence only when accepted ($scenario)',
      (tester) async {
        InvoiceLetterheadConfig.labelSize = scenario.size;
        tester.view.physicalSize = const Size(1500, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = createStore();
        addTearDown(store.dispose);
        final product = store.products.single;
        final before = product.lastLabelSequence;
        var submitted = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listPrinters')
            return [
              {'name': 'MHT-L80G', 'url': 'THERMAL', 'available': true},
            ];
          expect(call.method, 'rasterPdf');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final content = pdfContents(args['doc'] as Uint8List);
          expect(RegExp(r'/Type\s*/Page\b').allMatches(content), hasLength(1));
          expect(
            content,
            contains(
              product.stockLabelCode(
                product.batches.last,
                before + 1,
                box: true,
              ),
            ),
          );
          await callback('onPageRasterized', {
            'job': args['job'],
            'width': 8,
            'height': 2,
            'image': Uint8List.fromList(List.filled(8 * 2 * 4, 255)),
          });
          await callback('onPageRasterEnd', {'job': args['job']});
          return null;
        });
        messenger.setMockMethodCallHandler(ThermalPrintService.channel, (
          call,
        ) async {
          expect(call.method, 'printRaw');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          expect(args['printer'], 'THERMAL');
          final data = latin1.decode(args['data'] as Uint8List);
          expect(
            data,
            startsWith(
              'SIZE ${scenario.size.widthMm}.00 mm,${scenario.size.heightMm}.00 mm\r\nGAP 3.00 mm,0 mm\r\n',
            ),
          );
          expect(data, contains('BITMAP 0,0,1,2,0,\xff\xff\r\n'));
          expect(data, endsWith('PRINT 1,1\r\n'));
          expect(data, isNot(contains('\x1d\x76\x30')));
          submitted++;
          return accepted;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            ThermalPrintService.channel,
            null,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: InventoryScreen(store: store)),
          ),
        );
        await tester.ensureVisible(find.text('Print Batch Labels').first);
        await tester.tap(find.text('Print Batch Labels').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Test Print 1 Label'));
        await tester.pumpAndSettle();
        expect(
          find.text('TSPL labels · ${scenario.size.description} · 3 mm gap'),
          findsOneWidget,
        );
        // Cancelling the picker must not consume a barcode sequence.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(submitted, 0);
        expect(store.products.single.lastLabelSequence, before);
        await tester.tap(find.text('Test Print 1 Label'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('MHT-L80G'));
        await tester.pumpAndSettle();
        expect(submitted, 1);
        expect(
          store.products.single.lastLabelSequence,
          before + (accepted ? 1 : 0),
        );
        expect(store.products.single.stockQty, 8);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'batch labels contain the selected price, location and unique barcode',
    () async {
      final store = createStore();
      addTearDown(store.dispose);
      final product = store.products.single;
      final batch = product.batches.last;
      final content = pdfContents(
        await LabelPrintService.buildPdf(
          product: product,
          batch: batch,
          count: 2,
          startSequence: 1,
        ),
      );
      expect(content, contains('150.00'));
      expect(content, isNot(contains('New')));
      expect(content, isNot(contains('Rack')));
      expect(content, isNot(contains('Old')));
      expect(content, isNot(contains('87654.32')));
      expect(content, contains(product.stockLabelCode(batch, 1)));
      expect(content, contains(product.stockLabelCode(batch, 2)));
      expect(content, matches(r'/MediaBox\s*\[0 0 595\.27559 419\.52756\]'));
      final boxCode = product.stockLabelCode(batch, 3, box: true);
      expect(product.matchesBarcode(boxCode), isTrue);
      expect(product.batchIdForBarcode(boxCode), batch.id);
      expect(product.batchIdForBarcode('TILE-S0001'), isNull);
      expect(product.matchesBarcode('TILE-S0001'), isTrue);
    },
  );

  test('label sheets paginate without shrinking labels and support actual driver paper', () async {
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    final batch = product.batches.last;
    for (final count in [9, 10, 50]) {
      final content = pdfContents(
        await LabelPrintService.buildPdf(
          product: product,
          batch: batch,
          count: count,
          startSequence: 1,
          boxMode: true,
        ),
      );
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(content).length,
        (count / 12).ceil(),
      );
      expect(
        content,
        contains(product.stockLabelCode(batch, count, box: true)),
      );
      expect(content, contains('BOX:'));
      expect(content, contains('PCS'));
    }
    final actual = pdfContents(
      await LabelPrintService.buildPdf(
        product: product,
        batch: batch,
        count: 1,
        startSequence: 1,
        paperFormat: PdfPageFormat.a4.landscape,
      ),
    );
    expect(actual, matches(r'/MediaBox\s*\[0 0 841\.88976 595\.27559\]'));
  });

  test(
    'rejects invalid label counts and paper too small for a label',
    () async {
      final store = createStore();
      addTearDown(store.dispose);
      final product = store.products.single;
      for (final count in [0, 51]) {
        await expectLater(
          LabelPrintService.buildPdf(
            product: product,
            batch: product.batches.last,
            count: count,
            startSequence: 1,
          ),
          throwsArgumentError,
        );
      }
      await expectLater(
        LabelPrintService.buildPdf(
          product: product,
          batch: product.batches.last,
          count: 1,
          startSequence: 1,
          paperFormat: const PdfPageFormat(30, 30),
        ),
        throwsStateError,
      );
    },
  );

  for (final accepted in [true, false]) {
    test(
      'uses Canon grayscale and driver settings, reports native result $accepted',
      () async {
        final store = createStore();
        addTearDown(store.dispose);
        final product = store.products.single;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listPrinters')
            return [
              {
                'name': 'Microsoft Print to PDF',
                'url': 'PDF',
                'default': true,
                'available': true,
              },
              {
                'name': 'Canon LBP6030/6040/6018L',
                'url': 'CANON',
                'available': true,
              },
            ];
          expect(call.method, 'printPdf');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          expect(args['printer'], 'CANON');
          expect(args['usePrinterSettings'], isTrue);
          expect(args['dynamic'], isTrue);
          expect(args['outputType'], OutputType.grayscale.index);
          final pdf = await callback('onLayout', {
            ...args,
            'width': PdfPageFormat.a5.landscape.width,
            'height': PdfPageFormat.a5.landscape.height,
            'marginLeft': 10.0,
            'marginRight': 10.0,
            'marginTop': 10.0,
            'marginBottom': 10.0,
          }) as Uint8List;
          expect(pdfContents(pdf), contains('150.00'));
          await callback('onCompleted', {
            'job': args['job'],
            'completed': accepted,
          });
          return 1;
        });
        expect(
          await LabelPrintService.printLabels(
            product: product,
            batch: product.batches.last,
            count: 1,
            startSequence: 1,
          ),
          accepted,
        );
      },
    );
  }

  testWidgets(
    'batch button preselects correct price; failed test print keeps sequence unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      final initialSequence = store.products.single.lastLabelSequence;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(
          code: 'OFFLINE',
          message: 'Printer offline',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryScreen(store: store)),
        ),
      );
      await tester.ensureVisible(find.text('Print Batch Labels').first);
      await tester.tap(find.text('Print Batch Labels').first);
      await tester.pumpAndSettle();
      expect(find.text('Rs.150.00/pc'), findsNWidgets(3));
      await tester.tap(find.text('Test Print 1 Label'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not print labels.'), findsOneWidget);
      expect(store.products.single.lastLabelSequence, initialSequence);
      expect(find.text('Test Print 1 Label'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one-label test prints one barcode and advances sequence only after acceptance',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = createStore();
      addTearDown(store.dispose);
      final product = store.products.single;
      final start = product.lastLabelSequence + 1;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listPrinters')
          return [
            {'name': 'Canon LBP6030', 'url': 'CANON', 'available': true},
          ];
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final pdf = await callback('onLayout', {
          ...args,
          'width': PdfPageFormat.a5.landscape.width,
          'height': PdfPageFormat.a5.landscape.height,
          'marginLeft': 0.0,
          'marginRight': 0.0,
          'marginTop': 0.0,
          'marginBottom': 0.0,
        }) as Uint8List;
        final content = pdfContents(pdf);
        expect(
          content,
          contains(
            product.stockLabelCode(product.batches.last, start, box: true),
          ),
        );
        expect(
          content,
          isNot(
            contains(
              product.stockLabelCode(
                product.batches.last,
                start + 1,
                box: true,
              ),
            ),
          ),
        );
        await callback('onCompleted', {'job': args['job'], 'completed': true});
        return 1;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryScreen(store: store)),
        ),
      );
      await tester.ensureVisible(find.text('Print Batch Labels').first);
      await tester.tap(find.text('Print Batch Labels').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Print 1 Label'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Canon LBP6030'));
      await tester.pumpAndSettle();
      expect(store.products.single.lastLabelSequence, start);
      expect(store.products.single.stockQty, 8);
      expect(
        find.textContaining('submitted to the Canon LBP6030 print queue'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('scanning an old batch label uses that batch price in billing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = createStore();
    addTearDown(store.dispose);
    final product = store.products.single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PosScreen(store: store)),
      ),
    );
    await tester.enterText(
      find.byType(TextField).first,
      product.stockLabelCode(product.batches.first, 1),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    expect(store.cartLines.single.stockBatchId, product.batches.first.id);
    expect(store.cartLines.single.unitPrice, 100);
    expect(tester.takeException(), isNull);
  });

  test('TSPL horizontal offset shifts REFERENCE dots and 58mm Milestone printers are detected', () {
    final image = PdfRaster(
      2,
      2,
      Uint8List.fromList(List.filled(2 * 2 * 4, 255)),
    );
    final shifted = latin1.decode(
      ThermalPrintService.encodeLabels(
        [image],
        widthMm: 50,
        heightMm: 30,
        gapMm: 3,
        horizontalOffsetMm: 2.0,
      ),
    );
    expect(shifted, contains('REFERENCE 16,0\r\n'));
    expect(
      InvoicePrintService.isThermalLabelPrinter(
        const Printer(url: 'M58', name: 'Milestone 58mm Label'),
      ),
      isTrue,
    );
    expect(
      InvoicePrintService.isThermalLabelPrinter(
        const Printer(url: 'CANON', name: 'Canon LBP6030'),
      ),
      isFalse,
    );
  });
}
