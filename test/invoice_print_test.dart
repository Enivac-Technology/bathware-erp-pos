import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bathware_shop_erp/models/erp_models.dart';
import 'package:bathware_shop_erp/services/ebill_share_service.dart';
import 'package:bathware_shop_erp/services/invoice_print_service.dart';
import 'package:bathware_shop_erp/services/invoice_settings_service.dart';
import 'package:bathware_shop_erp/services/thermal_print_service.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/widgets/barcode_label_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart' show OutputType, Printer, PdfRaster;
import 'package:pdf/pdf.dart';

const letterhead = InvoiceLetterhead(
  companyName: 'Star Global Ceramic',
  tagline: 'Ceramics and Bathware',
  address: 'Colombo',
  phone: '0112345678',
  email: 'sales@example.com',
  footerNote: 'Thank you',
);

SaleBill invoice({int items = 1}) => SaleBill(
  id: 'B1',
  invoiceNo: 'INV123',
  createdAt: DateTime(2026, 11, 30, 10),
  cashierName: 'Cashier',
  grandTotal: 900,
  paidAmount: 400,
  isCreditBill: true,
  billDiscount: 100,
  lines: [
    for (var i = 0; i < items; i++)
      BillLineItem(
        productId: 'P$i',
        sku: 'SKU$i',
        name: i == items - 1 ? 'LastProductXYZ' : 'Product$i',
        quantity: 1,
        unitPrice: 1000,
      ),
    const BillLineItem(
      productId: 'CHILD',
      sku: 'CHILD',
      name: 'PackageChildXYZ',
      quantity: 1,
      unitPrice: 9876543.21,
      isPackageChild: true,
    ),
  ],
);

// Read the PDF content streams so tests check printed content, not just bytes.
String pdfContents(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final result = StringBuffer(raw);
  for (final match in RegExp(
    r'<<(.*?)>>\s*stream\r?\n',
    dotAll: true,
  ).allMatches(raw)) {
    if (!match[1]!.contains('/FlateDecode')) continue;
    final length = RegExp(r'/Length\s+(\d+)').firstMatch(match[1]!);
    if (length == null) continue;
    final data = bytes.sublist(match.end, match.end + int.parse(length[1]!));
    result.write(latin1.decode(zlib.decode(data)));
  }
  return result.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('net.nfet.printing');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<dynamic> nativeCallback(
    String method,
    Map<String, dynamic> arguments,
  ) {
    final reply = Completer<dynamic>();
    messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall(method, arguments)),
      (data) => reply.complete(codec.decodeEnvelope(data!)),
    );
    return reply.future;
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'complete Sinhala photo footer renders compactly on Canon laser last page and thermal uses short notice only',
    () async {
      // Laser Canon invoice: full compact terms & conditions + closure notice
      final laserPdf = await InvoicePrintService.buildPdf(
        invoice(),
        InvoiceLetterheadConfig.defaults,
      );
      final laserContent = pdfContents(laserPdf);
      expect(
        RegExp(r'/Subtype\s*/Image\b').allMatches(laserContent).length,
        greaterThanOrEqualTo(9),
      );
      expect(laserContent, contains('[(Customer)]'));
      expect(laserContent, contains('[(Issued)]'));
      expect(laserContent, contains('900.00'));
      expect(
        laserContent,
        matches(r'/MediaBox\s*\[0 0 419\.52756 595\.27559\]'),
      );

      // Multi-page Laser invoice puts Terms & Conditions on the final page.
      final longLaserPdf = await InvoicePrintService.buildPdf(
        invoice(items: 35),
        InvoiceLetterheadConfig.defaults,
      );
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(longLaserPdf)).length,
        greaterThan(1),
      );
      final longLaserContent = pdfContents(longLaserPdf);
      expect(longLaserContent, contains('[(TERMS)]'));

      // 80mm Thermal receipt: only logo + short 1-line closure notice (no full conditions)
      final thermalPdf = await InvoicePrintService.buildReceiptPdf(
        invoice(),
        InvoiceLetterheadConfig.defaults,
      );
      final thermalContent = pdfContents(thermalPdf);
      expect(
        RegExp(r'/Subtype\s*/Image\b').allMatches(thermalContent).length,
        lessThanOrEqualTo(3),
      );
      expect(thermalContent, contains('[(Customer)]'));
      expect(thermalContent, contains('[(Issued)]'));
      expect(thermalContent, contains('900.00'));
      expect(thermalContent, isNot(contains('[(CONDITIONS)]')));
      final height = double.parse(
        RegExp(r'/MediaBox\s*\[0 0 [\d.]+ ([\d.]+)\]')
            .firstMatch(latin1.decode(thermalPdf))![1]!,
      );
      expect(height / PdfPageFormat.mm, lessThan(260));
    },
  );

  test(
    'laser bill includes compact conditions and thermal bill omits long conditions',
    () async {
      const details = InvoiceLetterhead(
        companyName: 'Shop',
        tagline: '',
        address: 'Colombo',
        phone: '0771234567',
        email: '',
        footerNote: 'Thank you',
        billConditions: 'භාණ්ඩ පරීක්ෂා කර රැගෙන යන්න.',
        returnNotice: 'Collect goods within 20 days.',
      );
      final laserContent = pdfContents(
        await InvoicePrintService.buildPdf(invoice(), details),
      );
      expect(laserContent, contains('[(Customer)]'));
      expect(laserContent, contains('[(Issued)]'));
      expect(laserContent, contains('[(CONDITIONS)]'));
      expect(laserContent, contains('[(Collect)]'));
      expect(
        RegExp(r'/Subtype\s*/Image\b').allMatches(laserContent).length,
        greaterThanOrEqualTo(2),
      );

      final thermalContent = pdfContents(
        await InvoicePrintService.buildReceiptPdf(invoice(), details),
      );
      expect(thermalContent, contains('[(Customer)]'));
      expect(thermalContent, contains('[(Issued)]'));
      expect(thermalContent, isNot(contains('[(CONDITIONS)]')));
      expect(thermalContent, isNot(contains('[(Collect)]')));
      // Shop logo plus 1 short closure notice image.
      expect(
        RegExp(r'/Subtype\s*/Image\b').allMatches(thermalContent).length,
        lessThanOrEqualTo(3),
      );
    },
  );

  test(
    'Canon queue spellings are recognized for portrait invoice printing',
    () {
      for (final name in ['Canon LBP6030', 'Canon LBP3060']) {
        expect(
          InvoicePrintService.supportsBillPrinter(
            Printer(url: name, name: name),
          ),
          isTrue,
        );
      }
    },
  );

  test(
    'landscape Canon paper reports an error even without native completion',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'printPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['usePrinterSettings'], isTrue);
        final paper = PdfPageFormat.a5.landscape;
        final bytes = await nativeCallback('onLayout', {
          ...args,
          'width': paper.width,
          'height': paper.height,
          'marginLeft': 0.0,
          'marginRight': 0.0,
          'marginTop': 0.0,
          'marginBottom': 0.0,
        }) as Uint8List;
        expect(bytes, isEmpty); // Abort without a blank or sideways invoice.
        // Reproduce the Windows plugin never calling onCompleted.
        return 1;
      });
      await expectLater(
        InvoicePrintService.printBill(
          invoice(),
          letterhead,
          printer: Printer(url: 'USB', name: 'Canon LBP6030'),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('portrait'),
          ),
        ),
      );
    },
  );

  test(
    '80 mm receipt preserves totals, package privacy and long bills',
    () async {
      final bytes = await InvoicePrintService.buildReceiptPdf(
        invoice(items: 100),
        letterhead,
      );
      final content = pdfContents(bytes);
      expect(content, matches(r'/MediaBox\s*\[0 0 204\.09449 [\d.]+\]'));
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length,
        1,
      );
      for (final value in [
        'LastProductXYZ',
        'PackageChildXYZ',
        'INCLUDED',
        '900.00',
        '400.00',
        '500.00',
      ]) {
        expect(content, contains(value));
      }
      expect(content, isNot(contains('9876543.21')));
    },
  );

  for (final accepted in [true, false]) {
    test(
      'thermal job bypasses driver page length and returns $accepted',
      () async {
        const printer = Printer(url: 'THERMAL-USB', name: 'MP-POS80');
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'rasterPdf'); // No GDI job or driver page eject.
          final args = Map<String, dynamic>.from(call.arguments as Map);
          expect(
            pdfContents(args['doc'] as Uint8List),
            contains('LastProductXYZ'),
          );
          await nativeCallback('onPageRasterized', {
            'job': args['job'],
            'width': 8,
            'height': 2,
            'image': Uint8List.fromList(List.filled(8 * 2 * 4, 255)),
          });
          await nativeCallback('onPageRasterEnd', {'job': args['job']});
          return null;
        });
        messenger.setMockMethodCallHandler(ThermalPrintService.channel, (
          call,
        ) async {
          expect(call.method, 'printRaw');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          expect(args['printer'], printer.url);
          final data = args['data'] as Uint8List;
          expect(data.sublist(data.length - 6), [0x1b, 0x64, 3, 0x1d, 0x56, 1]);
          return accepted;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            ThermalPrintService.channel,
            null,
          ),
        );
        expect(
          await InvoicePrintService.printBill(
            invoice(),
            letterhead,
            printer: printer,
          ),
          accepted,
        );
      },
    );
  }

  test(
    'receipt length fits content and ignores the three metre driver page',
    () async {
      Future<double> height(SaleBill bill, {PdfPageFormat? paper}) async {
        final pdf = await InvoicePrintService.buildReceiptPdf(
          bill,
          letterhead,
          paperFormat: paper,
        );
        return double.parse(
          RegExp(r'/MediaBox\s*\[0 0 [\d.]+ ([\d.]+)\]')
              .firstMatch(latin1.decode(pdf))![1]!,
        );
      }

      final short = await height(invoice());
      expect(short, lessThan(297 * PdfPageFormat.mm));
      expect(
        await height(
          invoice(),
          paper: PdfPageFormat(72 * PdfPageFormat.mm, 3275 * PdfPageFormat.mm),
        ),
        closeTo(short, .01),
      );
      expect(await height(invoice(items: 100)), greaterThan(short));
    },
  );

  test(
    'thermal bytes contain only image rows, three feed lines and one cut',
    () {
      final pixels = Uint8List.fromList([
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
      ]);
      expect(ThermalPrintService.encodeReceipt([PdfRaster(2, 2, pixels)]), [
        0x1b,
        0x40,
        0x1d,
        0x76,
        0x30,
        0,
        1,
        0,
        2,
        0,
        0x80,
        0x40,
        0x1b,
        0x64,
        3,
        0x1d,
        0x56,
        1,
      ]);
    },
  );

  test('thermal raster bands have a finite length and one final feed', () {
    final image = PdfRaster(
      8,
      257,
      Uint8List.fromList(List.filled(8 * 257 * 4, 255)),
    );
    final data = ThermalPrintService.encodeReceipt([image]);
    expect(data.length, 2 + 3 * 8 + 257 + 6);
    expect(data.sublist(data.length - 6), [0x1b, 0x64, 3, 0x1d, 0x56, 1]);
  });

  test(
    'PDF uses A5 portrait and preserves totals and package price privacy',
    () async {
      final bytes = await InvoicePrintService.buildPdf(invoice(), letterhead);
      expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
      final content = pdfContents(bytes);
      expect(content, contains('LastProductXYZ'));
      expect(content, contains('PackageChildXYZ'));
      expect(content, contains('INCLUDED'));
      expect(content, isNot(contains('9876543.21')));
      expect(content, contains('900.00'));
      expect(content, contains('400.00'));
      expect(content, contains('500.00'));
      expect(content, matches(r'/MediaBox\s*\[0 0 419\.52756 595\.27559\]'));
    },
  );

  test('long invoice paginates and preserves the last product', () async {
    final bytes = await InvoicePrintService.buildPdf(
      invoice(items: 100),
      letterhead,
    );
    final raw = latin1.decode(bytes);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length, greaterThan(1));
    expect(pdfContents(bytes), contains('LastProductXYZ'));
  });

  test(
    'toner-saving monochrome invoice uses black text on white backgrounds without solid black bars',
    () async {
      final content = pdfContents(
        await InvoicePrintService.buildPdf(invoice(), letterhead),
      );
      final textColors = RegExp(r'([\d.]+) ([\d.]+) ([\d.]+) rg BT')
          .allMatches(content);
      expect(textColors, isNotEmpty);
      final colors = textColors
          .map(
            (match) => [
              match[1],
              match[2],
              match[3],
            ].map((value) => double.parse(value!)).toList(),
          )
          .toList();
      expect(colors, contains(equals([0.0, 0.0, 0.0])));
      // No white-on-black header text; all headings and body text are black.
      for (final color in colors) {
        expect(color, equals([0.0, 0.0, 0.0]));
      }
      expect(content, contains('1 1 1 rg'));
      final fontSizes = RegExp(r'/F\d+ ([\d.]+) Tf').allMatches(content);
      expect(fontSizes, isNotEmpty);
      expect(
        fontSizes
            .map((match) => double.parse(match[1]!))
            .where((size) => size != 7.5),
        everyElement(greaterThanOrEqualTo(9.5)),
      );
      expect(content, isNot(contains('/Shading')));
    },
  );

  test(
    'preview-style cash invoice includes branding and fits A5 portrait',
    () async {
      final bill = SaleBill(
        id: 'reference',
        invoiceNo: 'INV-1012-34',
        createdAt: DateTime(2026, 11, 30, 19, 34),
        cashierName: 'admin',
        customerName: 'sandun',
        customerPhone: '0713892928',
        grandTotal: 50900,
        paidAmount: 50900,
        lines: const [
          BillLineItem(
            productId: '1',
            sku: '1',
            name: 'Wall Tiles',
            quantity: 1,
            unitPrice: 4500,
          ),
          BillLineItem(
            productId: '2',
            sku: '2',
            name: 'Bulbs',
            quantity: 1,
            unitPrice: 1000,
            discountAmount: 100,
          ),
          BillLineItem(
            productId: '3',
            sku: '3',
            name: 'Etto wc',
            quantity: 1,
            unitPrice: 48500,
            discountAmount: 3000,
          ),
        ],
      );
      final bytes = await InvoicePrintService.buildPdf(
        bill,
        InvoiceLetterhead(
          companyName: InvoiceLetterheadConfig.companyName,
          tagline: InvoiceLetterheadConfig.tagline,
          address: InvoiceLetterheadConfig.address,
          phone: InvoiceLetterheadConfig.phone,
          email: InvoiceLetterheadConfig.email,
          footerNote: InvoiceLetterheadConfig.footerNote,
        ),
      );
      if (const bool.fromEnvironment('EXPORT_INVOICE_SAMPLE')) {
        await File('build/invoice-preview.pdf').writeAsBytes(bytes);
      }
      final raw = latin1.decode(bytes);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(raw), hasLength(1));
      expect(raw, matches(r'/Subtype\s*/Image\b')); // Embedded shop logo.
      final content = pdfContents(bytes);
      for (final value in [
        'sandun',
        '0713892928',
        'INV-1012-34',
        'PAID',
        '50900.00',
        '-100',
        '-3000',
      ]) {
        expect(content, contains(value));
      }
      expect(content, contains('[(Cash)]')); // Cash-specific payment label.
      expect(content, contains('[(QTY)]')); // Column heading stays on one line.
      expect(content, contains('[(DESCRIPTION)]'));
      expect(content, contains('[(Invoice)]'));
      expect(content, contains('[(No:)]'));
      expect(content, contains('[(Customer)]'));
      expect(content, contains('[(Issued)]'));
      expect(content, contains('[(www.enivac.com)]'));
      expect(content, contains('[(071-3892928)]'));
    },
  );

  for (final accepted in [true, false]) {
    test('native print result $accepted is returned accurately', () async {
      var printCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listPrinters') {
          return [
            {
              'name': 'Microsoft Print to PDF',
              'url': 'PDF',
              'default': true,
              'available': true,
            },
            {
              'name': 'Canon LBP6030/6040/6018L',
              'url': 'CANON-USB003',
              'available': true,
            },
          ];
        }
        expect(call.method, 'printPdf');
        printCalls++;
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['name'], 'Invoice INV123');
        expect(args['outputType'], OutputType.grayscale.index);
        expect(
          args['printer'],
          'CANON-USB003',
        ); // Direct queue, no setup dialog.
        expect(args['width'], PdfPageFormat.a5.width);
        expect(args['height'], PdfPageFormat.a5.height);
        expect(args['usePrinterSettings'], isTrue);
        expect(args['dynamic'], isTrue);
        final pdf = await nativeCallback('onLayout', {
          ...args,
          'marginLeft': 0.0,
          'marginTop': 0.0,
          'marginRight': 0.0,
          'marginBottom': 0.0,
        }) as Uint8List;
        expect(pdfContents(pdf), contains('LastProductXYZ'));
        await nativeCallback('onCompleted', {
          'job': args['job'],
          'completed': accepted,
        });
        return 1;
      });
      expect(
        await InvoicePrintService.printBill(invoice(), letterhead),
        accepted,
      );
      expect(printCalls, 1);
    });
  }

  test(
    'print layout follows actual driver paper instead of leaving half blank',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listPrinters') {
          return [
            {'name': 'Canon LBP6030', 'url': 'CANON', 'available': true},
          ];
        }
        expect(call.method, 'printPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final driverPaper = PdfPageFormat.a4;
        final pdf = await nativeCallback('onLayout', {
          ...args,
          'width': driverPaper.width,
          'height': driverPaper.height,
          'marginLeft': 12.0,
          'marginTop': 12.0,
          'marginRight': 12.0,
          'marginBottom': 12.0,
        }) as Uint8List;
        final content = pdfContents(pdf);
        expect(content, matches(r'/MediaBox\s*\[0 0 595\.27559 841\.88976\]'));
        expect(content, contains('LastProductXYZ'));
        expect(content, contains('500.00'));
        await nativeCallback('onCompleted', {
          'job': args['job'],
          'completed': true,
        });
        return 1;
      });
      expect(
        await InvoicePrintService.printBill(invoice(), letterhead),
        isTrue,
      );
    },
  );

  for (final unavailable in [false, true]) {
    test(
      'missing or unavailable Canon does not print to another device ($unavailable)',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(
            call.method,
            'listPrinters',
          ); // No print request or setup dialog.
          return [
            {
              'name': 'Microsoft Print to PDF',
              'url': 'PDF',
              'default': true,
              'available': true,
            },
            if (unavailable)
              {
                'name': 'Canon LBP6030/6040/6018L',
                'url': 'CANON',
                'available': false,
              },
          ];
        });
        await expectLater(
          InvoicePrintService.printBill(invoice(), letterhead),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('Canon LBP6030'),
            ),
          ),
        );
      },
    );
  }

  testWidgets(
    'printer picker offers both queues and cancellation sends no job',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var printCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'printingInfo') return {'canListPrinters': true};
        if (call.method == 'listPrinters')
          return [
            {'name': 'Canon LBP6030', 'url': 'CANON', 'available': true},
            {'name': 'MHT-L80G', 'url': 'THERMAL', 'available': true},
            {'name': 'LABEL 3', 'url': 'LABEL', 'available': true},
          ];
        printCalls++;
        return null;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showBillReceiptDialog(context, invoice()),
                child: const Text('Open invoice'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Print Invoice'));
      await tester.pumpAndSettle();
      expect(find.text('Canon LBP6030'), findsOneWidget);
      expect(find.text('MHT-L80G'), findsOneWidget);
      expect(find.text('LABEL 3'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Print Invoice'), findsOneWidget);
      expect(printCalls, 0);
    },
  );

  testWidgets(
    'printer failure is shown and the invoice remains available to retry',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'PRINT_FAILED',
          message: 'Printer offline',
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showBillReceiptDialog(context, invoice()),
                child: const Text('Open invoice'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Print Invoice'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not print invoice.'), findsOneWidget);
      expect(find.text('Print Invoice'), findsOneWidget);
      expect(find.textContaining('submitted to the print queue'), findsNothing);
    },
  );

  test(
    'sanitizePdfText strips emojis and unsupported symbols so no black boxes print',
    () async {
      expect(
        InvoicePrintService.sanitizePdfText('📦 Luxury Bath Set 🛁🔥 ✅'),
        'Luxury Bath Set',
      );
      expect(
        InvoicePrintService.sanitizePdfText('   ↳ Ceramic Basin — Glossy • White'),
        '- Ceramic Basin - Glossy · White',
      );
      final emojiBill = SaleBill(
        id: 'EMOJI1',
        invoiceNo: 'INV-EMOJI-1',
        createdAt: DateTime(2026, 12, 4, 12, 30),
        cashierName: 'Admin 🔥',
        customerName: 'Kasun 😊',
        customerPhone: '077-123 4567',
        grandTotal: 15000,
        paidAmount: 15000,
        lines: const [
          BillLineItem(
            productId: 'P1',
            sku: 'PKG1',
            name: '📦 Bathware Bundle 🚿',
            quantity: 1,
            unitPrice: 15000,
            isPackageHeader: true,
          ),
          BillLineItem(
            productId: 'P2',
            sku: 'C1',
            name: '   ↳ Ceramic Sink ✅',
            quantity: 1,
            unitPrice: 8000,
            isPackageChild: true,
            parentPackageId: 'P1',
          ),
        ],
      );
      final content = pdfContents(
        await InvoicePrintService.buildPdf(emojiBill, letterhead),
      );
      expect(content, contains('Bathware'));
      expect(content, contains('Ceramic'));
      expect(content, contains('Kasun'));
      expect(content, isNot(contains('📦')));
      expect(content, isNot(contains('🚿')));
      expect(content, isNot(contains('↳')));
    },
  );

  test(
    'WhatsApp e-Bill formats Sri Lankan numbers and hides package child prices',
    () {
      expect(EBillShareService.normalizeWhatsAppPhone('077-123 4567'), '94771234567');
      expect(EBillShareService.normalizeWhatsAppPhone('771234567'), '94771234567');
      expect(EBillShareService.normalizeWhatsAppPhone('+94 71 389 2928'), '94713892928');
      expect(EBillShareService.normalizeWhatsAppPhone(''), '');

      final bill = invoice();
      final text = EBillShareService.buildWhatsAppEBillText(bill, letterhead);
      expect(text, contains('INV123'));
      expect(text, contains('GRAND TOTAL: Rs. 900.00'));
      expect(text, contains('INCLUDED'));
      expect(text, isNot(contains('9876543.21')));

      final uri = EBillShareService.buildWhatsAppUri(
        bill,
        letterhead,
        phoneOverride: '071 389 2928',
      );
      expect(uri.host, 'wa.me');
      expect(uri.path, '/94713892928');
      expect(uri.queryParameters['text'], contains('INV123'));

      final desktopUri = EBillShareService.buildWhatsAppDesktopUri(
        bill,
        letterhead,
        phoneOverride: '077 123 4567',
      );
      expect(desktopUri.scheme, 'whatsapp');
      expect(desktopUri.host, 'send');
      expect(desktopUri.queryParameters['phone'], '94771234567');
      expect(desktopUri.queryParameters['text'], contains('INV123'));
    },
  );

  test(
    'exportEBillPdfFile generates a valid PDF e-Bill file automatically',
    () async {
      final dir = await Directory.systemTemp.createTemp('ebill_pdf_');
      try {
        final pdfPath = await EBillShareService.exportEBillPdfFile(
          invoice(),
          letterhead,
          targetDirectory: dir,
        );
        expect(pdfPath, endsWith('StarGlobal_Invoice_INV123.pdf'));
        final bytes = await File(pdfPath).readAsBytes();
        expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
        expect(pdfContents(bytes), contains('LastProductXYZ'));
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test('Super Admin checkout never auto-sends remote prints without Print click', () {
    final store = ErpStore.inMemory();
    expect(store.shouldAutoSendCheckoutToCashier, isFalse);
  });
}
