import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/painting.dart' as f;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import 'invoice_settings_service.dart';
import 'thermal_print_service.dart';

class InvoiceLetterhead {
  final String companyName;
  final String tagline;
  final String address;
  final String phone;
  final String email;
  final String footerNote;
  // Nullable storage also handles objects retained across a Flutter hot reload
  // from before these optional fields existed.
  final String? _billConditions;
  final String? _returnNotice;
  String get billConditions => _billConditions ?? '';
  String get returnNotice => _returnNotice ?? '';

  const InvoiceLetterhead({
    required this.companyName,
    required this.tagline,
    required this.address,
    required this.phone,
    required this.email,
    required this.footerNote,
    String? billConditions,
    String? returnNotice,
  }) : _billConditions = billConditions,
       _returnNotice = returnNotice;
}

class InvoicePrintService {
  static final pageFormat = PdfPageFormat.a5;
  static final receiptFormat = PdfPageFormat(
    80 * PdfPageFormat.mm,
    297 * PdfPageFormat.mm,
  );

  static bool isReceiptPrinter(Printer printer) {
    if (isDedicatedLabelPrinter(printer)) return false;
    final identity = '${printer.name} ${printer.model ?? ''}';
    if (RegExp(
      r'mht|l80g|l80|80\s*mm|pos[- _]?80|receipt|\bxp[- _]?(80|q200|q260|q300)(c|ii|iii|plus)?\b',
      caseSensitive: false,
    ).hasMatch(identity)) {
      return true;
    }
    return RegExp(r'xprinter|\bxp[- _]', caseSensitive: false).hasMatch(identity);
  }

  /// Dedicated barcode / sticker / TSPL label printers (never 80mm receipt Xprinters).
  static bool isDedicatedLabelPrinter(Printer printer) {
    final identity = '${printer.name} ${printer.model ?? ''}';
    final explicitReceipt = RegExp(
      r'receipt|\bxp[- _]?(80|q200|q260|q300)(c|ii|iii|plus)?\b|\bpos[- _]?80\b|\bmp[- _]?pos80\b|\b80\s*mm\b',
      caseSensitive: false,
    ).hasMatch(identity);
    if (explicitReceipt) return false;
    return RegExp(
      r'milestone|l58|58\s*mm|pos[- _]?58|label|sticker|barcode|tspl|\btsc\b|zebra|godex|rongta|gprinter|\bxp[- _]?(235|350|360|365)(b|plus)?\b',
      caseSensitive: false,
    ).hasMatch(identity);
  }

  /// True for printers that accept TSPL raw label commands (dedicated label
  /// printers + legacy MHT-L80G test hardware; strictly excludes Xprinter/POS-80 receipts).
  static bool isThermalLabelPrinter(Printer printer) {
    if (isDedicatedLabelPrinter(printer)) return true;
    final identity = '${printer.name} ${printer.model ?? ''}';
    return RegExp(r'\bmht\b|\bl80g\b', caseSensitive: false).hasMatch(identity);
  }

  static bool isCanonLaserPrinter(Printer printer) {
    if (isDedicatedLabelPrinter(printer) || isReceiptPrinter(printer)) {
      return false;
    }
    return RegExp(
      r'lbp\s*(6030|6040|6018|3060)|f166400',
      caseSensitive: false,
    ).hasMatch('${printer.name} ${printer.model ?? ''}');
  }

  static bool supportsBillPrinter(Printer printer) {
    if (isDedicatedLabelPrinter(printer)) return false;
    return isReceiptPrinter(printer) || isCanonLaserPrinter(printer);
  }

  /// The caller selects the queue; its model determines the portrait layout.
  static Future<bool> printBill(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    Printer? printer,
    int? copies,
  }) async {
    printer ??= await _canonPrinter();
    if (isReceiptPrinter(printer)) {
      return ThermalPrintService.printPdf(
        printer: printer,
        name: 'Receipt ${bill.invoiceNo}',
        pdf: await buildReceiptPdf(bill, letterhead),
      );
    }
    final effectiveCopies = copies ??
        (StationPrinterConfig.canonDoubleCopy && isCanonLaserPrinter(printer)
            ? 2
            : 1);
    final layoutFailure = Completer<bool>();
    final printJob = Printing.directPrintPdf(
      printer: printer,
      name: 'Invoice ${bill.invoiceNo}',
      format: pageFormat,
      outputType: OutputType.grayscale,
      dynamicLayout: true,
      // Preserve the driver's validated settings, required by Canon CAPT.
      usePrinterSettings: true,
      onLayout: (format) async {
        try {
          if (format.width > format.height) {
            throw StateError(
              'The printer returned landscape paper. Select portrait in its Windows printing preferences and retry.',
            );
          }
          return await buildPdf(
            bill,
            letterhead,
            paperFormat: format,
            copies: effectiveCopies,
          );
        } catch (error, stack) {
          if (!layoutFailure.isCompleted) {
            layoutFailure.completeError(error, stack);
          }
          // Windows drops thrown layout errors without completing the job.
          // Return empty data so native printing aborts without printing a page.
          return Uint8List(0);
        }
      },
    );
    final safePrintJob = Future<bool>.value(printJob).catchError((Object _) {
      return false;
    });
    return Future.any<bool>([
      safePrintJob,
      layoutFailure.future,
    ]).timeout(
      const Duration(seconds: 45),
      onTimeout: () {
        throw TimeoutException(
          'The printer did not confirm the job. Check the Windows print queue before retrying to avoid a duplicate invoice.',
        );
      },
    );
  }

  /// Shared Canon driver handling for invoices and label sheets.
  static Future<bool> printDocument({
    required String name,
    required Future<Uint8List> Function(PdfPageFormat) onLayout,
    Printer? printer,
  }) async {
    printer ??= await _canonPrinter();
    return Printing.directPrintPdf(
      printer: printer,
      name: name,
      format: PdfPageFormat.a5.landscape,
      outputType: OutputType.grayscale,
      // Labels continue to use the Canon driver's validated paper settings.
      dynamicLayout: true,
      usePrinterSettings: true,
      onLayout: onLayout,
    );
  }

  static Future<Printer> _canonPrinter() async {
    final printers = await Printing.listPrinters();
    final matches = printers.where(isCanonLaserPrinter).toList();
    if (matches.isEmpty) {
      throw StateError(
        'Canon LBP6030 / F166400 printer was not found. Check its Windows driver and USB connection.',
      );
    }
    final available = matches.where((printer) => printer.isAvailable).toList();
    if (available.isEmpty) {
      throw StateError(
        'Canon LBP6030 / F166400 is unavailable. Connect the printer and try again.',
      );
    }
    return available.firstWhere(
      (printer) => printer.isDefault,
      orElse: () => available.first,
    );
  }

  /// Prints on portrait paper. Long invoices continue onto further pages.
  /// When [copies] > 1 (e.g. Canon F166400 Double Copy), appends both
  /// CUSTOMER COPY and SHOP / OFFICE COPY in a single Canon print job.
  static Future<Uint8List> buildPdf(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    PdfPageFormat? paperFormat,
    int copies = 1,
  }) async {
    final actualPaper = paperFormat ?? pageFormat;
    const safeMargin = 5.5 * PdfPageFormat.mm;
    final contentWidth =
        actualPaper.width -
        math.max(safeMargin, actualPaper.marginLeft) -
        math.max(safeMargin, actualPaper.marginRight);
    final terms = await _billTerms(letterhead, contentWidth);
    final logoData = await rootBundle.load('assets/star_global_logo.jpg');
    final logo = pw.MemoryImage(
      logoData.buffer.asUint8List(
        logoData.offsetInBytes,
        logoData.lengthInBytes,
      ),
    );
    final document = pw.Document(title: 'Invoice ${bill.invoiceNo}');
    String money(double amount) => amount.toStringAsFixed(2);
    String date(DateTime value) {
      final local = value.toLocal();
      return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
          '${local.day.toString().padLeft(2, '0')} '
          '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
    }

    pw.Widget total(String label, double amount, {bool bold = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: _text(label, size: bold ? 10.5 : 9.5, bold: bold),
              ),
              pw.SizedBox(width: 6),
              _text(
                'Rs. ${money(amount)}',
                size: bold ? 11.5 : 9.5,
                bold: bold,
                color: _ink,
              ),
            ],
          ),
        );

    final subtotal = bill.lines.fold<double>(
      0,
      (sum, line) => sum + (line.isPackageChild ? 0 : line.lineTotal),
    );
    final status = bill.status != BillStatus.completed
        ? bill.status.name.toUpperCase()
        : bill.isCreditBill
        ? 'CREDIT BILL'
        : 'PAID';

    pw.Widget metadata(String label, String value) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.RichText(
        text: pw.TextSpan(
          children: [
            pw.TextSpan(
              text: '${sanitizePdfText(label)}:  ',
              style: pw.TextStyle(color: _ink, fontSize: 9.5),
            ),
            pw.TextSpan(
              text: sanitizePdfText(value),
              style: pw.TextStyle(
                color: _ink,
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );

    pw.Widget cell(
      String value,
      int column, {
      bool header = false,
      bool bold = false,
      PdfColor? color,
    }) => pw.Padding(
      padding: pw.EdgeInsets.symmetric(
        horizontal: 3,
        vertical: header ? 3 : 2.3,
      ),
      child: pw.Align(
        alignment: column == 0 || column == 2
            ? pw.Alignment.center
            : column > 2
            ? pw.Alignment.centerRight
            : pw.Alignment.centerLeft,
        child: _text(
          value,
          size: 9.5,
          bold: header || bold,
          color: color ?? _ink,
        ),
      ),
    );

    final totalCopies = copies < 1 ? 1 : copies;
    for (var copyIdx = 0; copyIdx < totalCopies; copyIdx++) {
      final copyBadge = totalCopies > 1
          ? (copyIdx == 0
                ? 'CUSTOMER COPY'
                : copyIdx == 1
                ? 'SHOP / OFFICE COPY'
                : 'COPY ${copyIdx + 1}')
          : null;
      document.addPage(
        pw.MultiPage(
          pageFormat: actualPaper,
          margin: pw.EdgeInsets.fromLTRB(
            math.max(safeMargin, paperFormat?.marginLeft ?? 0),
            math.max(safeMargin, paperFormat?.marginTop ?? 0),
            math.max(safeMargin, paperFormat?.marginRight ?? 0),
            math.max(safeMargin, paperFormat?.marginBottom ?? 0),
          ),
          theme: pw.ThemeData.base().copyWith(
            defaultTextStyle: pw.TextStyle(fontSize: 9.5, color: _ink),
          ),
          header: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: 36,
                    height: 36,
                    padding: const pw.EdgeInsets.all(2),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: _ink, width: .6),
                      borderRadius: pw.BorderRadius.circular(5),
                    ),
                    child: pw.Image(logo, fit: pw.BoxFit.contain),
                  ),
                  pw.SizedBox(width: 9),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        _text(letterhead.companyName, size: 13.5, bold: true),
                        pw.SizedBox(height: 1.5),
                        _text(letterhead.tagline, size: 9.5, color: _ink),
                        pw.SizedBox(height: 2),
                        _text(
                          [
                            if (letterhead.address.trim().isNotEmpty)
                              letterhead.address.trim(),
                            if (letterhead.phone.trim().isNotEmpty)
                              'Tel: ${letterhead.phone.trim()}',
                          ].join(' · '),
                          size: 9.5,
                        ),
                        if (letterhead.email.trim().isNotEmpty) ...[
                          pw.SizedBox(height: 1),
                          _text(letterhead.email.trim(), size: 9.5, color: _ink),
                        ],
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 10),
                  pw.SizedBox(
                    width: 92,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        _text('INVOICE', size: 17, bold: true),
                        pw.SizedBox(height: 4),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.white,
                            border: pw.Border.all(color: _ink, width: 1),
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: _text(
                            status,
                            size: 9.5,
                            bold: true,
                            color: _ink,
                          ),
                        ),
                        if (copyBadge != null) ...[
                          pw.SizedBox(height: 3),
                          _text(copyBadge, size: 7.5, bold: true, color: _ink),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            pw.SizedBox(height: 5),
            pw.Container(height: 1.2, color: _ink),
            pw.SizedBox(height: 6),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: _panel([
                    _text('BILL TO', size: 9.5, bold: true),
                    pw.SizedBox(height: 2),
                    _text(
                      bill.customerName?.trim().isNotEmpty == true
                          ? bill.customerName!
                          : 'Walk-in Customer',
                      size: 10.5,
                      bold: true,
                    ),
                    if (bill.customerPhone?.trim().isNotEmpty == true) ...[
                      pw.SizedBox(height: 2),
                      _text(
                        'Tel: ${bill.customerPhone}',
                        size: 9.5,
                        color: _ink,
                      ),
                    ],
                  ], minHeight: 42),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: _panel([
                    metadata('Invoice No', bill.invoiceNo),
                    metadata('Date & Time', date(bill.createdAt)),
                    metadata('Cashier', bill.cashierDisplayName),
                    if (bill.creditDueDate != null)
                      metadata('Credit Due', date(bill.creditDueDate!)),
                  ], minHeight: 42),
                ),
              ],
            ),
            pw.SizedBox(height: 5),
          ],
        ),
        footer: (context) => pw.Column(
          children: [
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Text(
                'powered by www.enivac.com  071-3892928',
                style: const pw.TextStyle(fontSize: 7.5, color: _ink),
              ),
            ),
            if (context.pagesCount > 1)
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: _text(
                  'Page ${context.pageNumber} of ${context.pagesCount}',
                  size: 7.5,
                  color: _ink,
                ),
              ),
          ],
        ),
        build: (_) => [
          pw.Table(
            columnWidths: {
              0: const pw.FixedColumnWidth(22),
              1: const pw.FlexColumnWidth(3),
              2: const pw.FixedColumnWidth(32),
              3: const pw.FlexColumnWidth(1.4),
              4: const pw.FlexColumnWidth(1.3),
              5: const pw.FlexColumnWidth(1.7),
            },
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              pw.TableRow(
                repeat: true,
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  border: pw.Border.all(color: _ink, width: 1.0),
                ),
                children: [
                  cell('#', 0, header: true),
                  cell('ITEM / PACKAGE DESCRIPTION', 1, header: true),
                  cell('QTY', 2, header: true),
                  cell('RATE', 3, header: true),
                  cell('DISC.', 4, header: true),
                  cell('AMOUNT', 5, header: true),
                ],
              ),
              for (var i = 0; i < bill.lines.length; i++)
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    border: pw.Border(
                      bottom: pw.BorderSide(color: _border, width: .6),
                    ),
                  ),
                  children: [
                    cell('${i + 1}', 0, color: _ink),
                    cell(
                      '${bill.lines[i].name}'
                      '${bill.lines[i].returnedQty > 0 ? ' (Returned: ${bill.lines[i].returnedQty})' : ''}',
                      1,
                      bold: bill.lines[i].isPackageHeader,
                      color: _ink,
                    ),
                    cell('${bill.lines[i].quantity}', 2),
                    cell(
                      bill.lines[i].isPackageChild
                          ? '-'
                          : _compactNumber(bill.lines[i].unitPrice),
                      3,
                    ),
                    cell(
                      bill.lines[i].isPackageChild ||
                              bill.lines[i].discountAmount <= 0
                          ? '-'
                          : '-${_compactNumber(bill.lines[i].discountAmount)}',
                      4,
                      color: _ink,
                    ),
                    cell(
                      bill.lines[i].isPackageChild
                          ? 'INCLUDED'
                          : money(bill.lines[i].lineTotal),
                      5,
                      bold: true,
                      color: _ink,
                    ),
                  ],
                ),
            ],
          ),
          if (bill.isCreditBill && bill.paymentHistory.isNotEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.only(top: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  _text('PAYMENT HISTORY', size: 9.5, bold: true),
                  pw.SizedBox(height: 2),
                  pw.TableHelper.fromTextArray(
                    headers: ['Date / Time', 'Received by', 'Amount (Rs.)'],
                    data: [
                      for (final payment in bill.paymentHistory)
                        [
                          date(payment.paidAt),
                          sanitizePdfText(payment.recordedByDisplayName),
                          money(payment.amount),
                        ],
                    ],
                    cellStyle: const pw.TextStyle(fontSize: 9.5, color: _ink),
                    headerStyle: pw.TextStyle(
                      fontSize: 9.5,
                      color: _ink,
                      fontWeight: pw.FontWeight.bold,
                    ),
                    headerDecoration: const pw.BoxDecoration(
                      color: PdfColors.white,
                    ),
                    cellPadding: const pw.EdgeInsets.all(2.5),
                  ),
                ],
              ),
            ),
          pw.SizedBox(height: 5),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 5,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _text(letterhead.footerNote, size: 9.5, italic: true),
                  ],
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(
                flex: 4,
                child: _panel([
                  if (bill.billDiscount > 0) ...[
                    total('Subtotal', subtotal),
                    total('Bill Discount', -bill.billDiscount),
                    pw.Divider(color: _border, height: 5),
                  ],
                  total('GRAND TOTAL', bill.grandTotal, bold: true),
                  total(
                    bill.isCreditBill ? 'Total Paid' : 'Paid Cash',
                    bill.paidAmount,
                  ),
                  if (bill.isCreditBill)
                    total('Balance Due', bill.creditBalance),
                ], summary: true),
              ),
            ],
          ),
          _signatureLines(),
          ...terms,
        ],
      ),
    );
    }
    return document.save();
  }

  /// A narrow receipt with item descriptions above quantities and amounts.
  /// The roll page ends immediately after the bill, independent of driver length.
  static Future<Uint8List> buildReceiptPdf(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    PdfPageFormat? paperFormat,
  }) async {
    // 72 mm at 203 dpi fits the 576-dot head inside an 80 mm roll.
    final paper = PdfPageFormat(
      math.min(
        paperFormat?.width ?? 72 * PdfPageFormat.mm,
        72 * PdfPageFormat.mm,
      ),
      double.infinity,
    );
    const margin = 3 * PdfPageFormat.mm;
    final thermalNotice = await _thermalClosureNotice(
      letterhead,
      paper.width - 2 * margin,
    );
    final document = pw.Document(title: 'Receipt ${bill.invoiceNo}');
    final logoData = await rootBundle.load('assets/star_global_logo.jpg');
    final logo = pw.MemoryImage(
      logoData.buffer.asUint8List(
        logoData.offsetInBytes,
        logoData.lengthInBytes,
      ),
    );
    String money(double amount) => amount.toStringAsFixed(2);
    String date(DateTime value) => value.toLocal().toString().substring(0, 16);
    pw.Widget row(String label, String value, {bool bold = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(child: _text(label, bold: bold)),
              pw.SizedBox(width: 5),
              _text(value, bold: bold),
            ],
          ),
        );
    final status = bill.status != BillStatus.completed
        ? bill.status.name.toUpperCase()
        : bill.isCreditBill
        ? 'CREDIT BILL'
        : 'PAID';
    document.addPage(
      pw.Page(
        pageFormat: paper,
        margin: pw.EdgeInsets.fromLTRB(
          math.max(margin, paper.marginLeft),
          math.max(margin, paper.marginTop),
          math.max(margin, paper.marginRight),
          math.max(margin, paper.marginBottom),
        ),
        build: (_) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Center(
              child: pw.Column(
                children: [
                  pw.Image(logo, width: 30, height: 30, fit: pw.BoxFit.contain),
                  pw.SizedBox(height: 3),
                  _text(letterhead.companyName, size: 14, bold: true),
                  for (final detail in [
                    letterhead.tagline,
                    letterhead.address,
                    letterhead.phone,
                    letterhead.email,
                  ])
                    if (detail.trim().isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 1),
                        child: pw.Text(
                          sanitizePdfText(detail),
                          textAlign: pw.TextAlign.center,
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                ],
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              decoration: pw.BoxDecoration(
                border: pw.Border(
                  top: const pw.BorderSide(width: 1.2),
                  bottom: const pw.BorderSide(width: 1.2),
                ),
              ),
              child: pw.Center(
                child: _text('SALES RECEIPT', size: 11, bold: true),
              ),
            ),
            pw.SizedBox(height: 3),
            row('Invoice', bill.invoiceNo, bold: true),
            row('Date', date(bill.createdAt)),
            row('Cashier', bill.cashierDisplayName),
            row('Payment status', status, bold: true),
            pw.Divider(height: 6, thickness: .5),
            _text(
              bill.customerName?.trim().isNotEmpty == true
                  ? bill.customerName!
                  : 'Walk-in Customer',
            ),
            if (bill.customerPhone?.trim().isNotEmpty == true)
              _text('Tel: ${bill.customerPhone}'),
            if (bill.creditDueDate != null)
              _text('Credit Due: ${date(bill.creditDueDate!)}'),
            pw.Divider(height: 6, thickness: .5),
            row('ITEM / QTY x RATE', 'AMOUNT', bold: true),
            pw.SizedBox(height: 3),
            for (final line in bill.lines)
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text(line.name, bold: !line.isPackageChild),
                  if (line.returnedQty > 0)
                    _text('Returned: ${line.returnedQty}'),
                  row(
                    line.isPackageChild
                        ? 'Qty: ${line.quantity}'
                        : '${line.quantity} x ${money(line.unitPrice)}',
                    line.isPackageChild ? 'INCLUDED' : money(line.lineTotal),
                  ),
                  if (!line.isPackageChild && line.discountAmount > 0)
                    row('Item discount', '-${money(line.discountAmount)}'),
                  pw.Divider(thickness: .3, height: 2),
                ],
              ),
            pw.Divider(height: 6, thickness: .5),
            if (bill.billDiscount > 0) ...[
              row(
                'Subtotal',
                money(
                  bill.lines.fold<double>(
                    0,
                    (sum, line) =>
                        sum + (line.isPackageChild ? 0 : line.lineTotal),
                  ),
                ),
              ),
              row('Bill Discount', '-${money(bill.billDiscount)}'),
            ],
            pw.SizedBox(height: 2),
            pw.Container(
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                border: pw.Border.all(color: _ink, width: 1.2),
              ),
              padding: const pw.EdgeInsets.all(5),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    child: _text(
                      'TOTAL Rs.',
                      size: 11,
                      bold: true,
                      color: _ink,
                    ),
                  ),
                  _text(
                    money(bill.grandTotal),
                    size: 14,
                    bold: true,
                    color: _ink,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 3),
            row(
              bill.isCreditBill ? 'Total Paid' : 'Paid Cash',
              money(bill.paidAmount),
            ),
            if (bill.isCreditBill)
              row('Balance Due', money(bill.creditBalance), bold: true),
            if (!bill.isCreditBill && bill.paidAmount > bill.grandTotal)
              row('Change', money(bill.paidAmount - bill.grandTotal)),
            if (bill.isCreditBill && bill.paymentHistory.isNotEmpty) ...[
              pw.Divider(height: 6, thickness: .5),
              _text('PAYMENT HISTORY', bold: true),
              for (final payment in bill.paymentHistory)
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _text(date(payment.paidAt)),
                    row(payment.recordedByDisplayName, money(payment.amount)),
                  ],
                ),
            ],
            pw.Divider(height: 6, thickness: .5),
            if (letterhead.footerNote.trim().isNotEmpty)
              pw.Text(
                sanitizePdfText(letterhead.footerNote),
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            _signatureLines(compact: true),
            if (thermalNotice != null) ...[
              thermalNotice,
              pw.SizedBox(height: 4),
            ],
            pw.Divider(height: 6, thickness: .5),
            pw.Center(
              child: pw.Column(
                children: [
                  _text('powered by www.enivac.com'),
                  _text('071-3892928'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return document.save();
  }

  // Toner-saving black-on-white monochrome styling with crisp black borders.
  static pw.Widget _signatureLines({bool compact = false}) => pw.Padding(
    padding: pw.EdgeInsets.only(
      top: compact ? 10 : 11,
      bottom: compact ? 4 : 4,
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final label in ['Customer / Dealer Sig.', 'Issued By'])
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 5),
              child: pw.Column(
                children: [
                  pw.Container(height: .6, color: PdfColors.black),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    label,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  static Future<pw.Widget?> _thermalClosureNotice(
    InvoiceLetterhead head,
    double width,
  ) async {
    final firstLine = head.billConditions
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^\s*[•·*-]\s*'), '').trim())
        .where((l) => l.isNotEmpty)
        .firstOrNull;
    if (firstLine == null || firstLine.isEmpty) return null;
    final rendered = await _shapedText(
      firstLine,
      width - 8,
      bold: true,
      fontSize: 9.0,
    );
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        border: pw.Border.all(color: _ink, width: .8),
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Center(child: rendered),
    );
  }

  static Future<List<pw.Widget>> _billTerms(
    InvoiceLetterhead head,
    double width,
  ) async {
    final hasConditions = head.billConditions.trim().isNotEmpty;
    final hasNotice = head.returnNotice.trim().isNotEmpty;
    if (!hasConditions && !hasNotice) return const [];

    final innerWidth = width - 10;
    final lines = <pw.Widget>[];
    if (hasConditions) {
      lines.add(
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.2),
          decoration: const pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border(bottom: pw.BorderSide(color: _ink, width: 0.7)),
          ),
          child: _text('TERMS & CONDITIONS', size: 7.5, bold: true),
        ),
      );
      lines.add(pw.SizedBox(height: 1));
      for (final line in head.billConditions.split('\n')) {
        if (line.trim().isEmpty) continue;
        lines.add(
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 0.18),
            child: await _shapedText(
              line.trim(),
              innerWidth,
              fontSize: 6.7,
            ),
          ),
        );
      }
    }
    if (hasNotice) {
      lines.add(pw.SizedBox(height: 1.2));
      lines.add(
        pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.fromLTRB(4, 0, 4, 2.5),
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border: pw.Border.all(color: _ink, width: 0.9),
            borderRadius: pw.BorderRadius.circular(3),
          ),
          child: await _shapedText(
            head.returnNotice.trim(),
            innerWidth - 10,
            bold: true,
            fontSize: 7.0,
          ),
        ),
      );
    }

    return [
      pw.Container(
        width: double.infinity,
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          border: pw.Border.all(color: _ink, width: .8),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: lines,
        ),
      ),
    ];
  }

  /// Flutter shapes Sinhala conjuncts; the basic PDF fonts cannot do this.
  /// Rendered at high DPI (432 DPI) with Nirmala UI SemiBold/Bold on pure
  /// white so Canon monochrome laser printers keep every Sinhala stroke sharp.
  static Future<pw.Widget> _shapedText(
    String text,
    double width, {
    bool bold = false,
    double fontSize = 8.0,
  }) async {
    if (!RegExp(r'[\u0D80-\u0DFF]').hasMatch(text)) {
      return _text(text, size: fontSize <= 8.5 ? 7.5 : fontSize, bold: bold);
    }
    final painter = f.TextPainter(
      text: f.TextSpan(
        text: text,
        style: f.TextStyle(
          fontFamily: 'Nirmala UI',
          fontFamilyFallback: const [
            'Iskoola Pota',
            'Noto Sans Sinhala',
            'sans-serif',
          ],
          fontSize: fontSize,
          height: 1.12,
          fontWeight: bold ? f.FontWeight.w700 : f.FontWeight.w600,
          color: const ui.Color(0xff000000),
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    );
    ui.Picture? picture;
    ui.Image? image;
    try {
      painter.layout(maxWidth: width);
      const scale = 6.0;
      const topPad = 0.3;
      const bottomPad = 0.8;
      final totalHeight = painter.height + topPad + bottomPad;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(scale);
      final bounds = ui.Rect.fromLTWH(0, 0, width, totalHeight);
      // High-contrast monochrome sharpening keeps every Sinhala stroke jet-black
      // without faint gray anti-aliasing speckles on Canon laser printers.
      canvas.saveLayer(
        bounds,
        ui.Paint()
          ..colorFilter = const ui.ColorFilter.matrix(<double>[
            2.4, 0, 0, 0, -240,
            0, 2.4, 0, 0, -240,
            0, 0, 2.4, 0, -240,
            0, 0, 0, 1, 0,
          ]),
      );
      canvas.drawRect(
        bounds,
        ui.Paint()..color = const ui.Color(0xffffffff),
      );
      painter.paint(canvas, const ui.Offset(0, topPad));
      canvas.restore();
      picture = recorder.endRecording();
      image = await picture.toImage(
        (width * scale).ceil(),
        (totalHeight * scale).ceil(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        throw StateError('Could not render Sinhala bill conditions.');
      }
      return pw.Image(pw.MemoryImage(bytes.buffer.asUint8List()), width: width);
    } finally {
      image?.dispose();
      picture?.dispose();
      painter.dispose();
    }
  }

  static const _ink = PdfColors.black;
  static const _border = PdfColor(.55, .55, .55);

  static String _compactNumber(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  /// Strips emojis and non-Latin-1 Unicode symbols that built-in Helvetica PDF
  /// fonts cannot render (preventing solid black tofu boxes on printed bills).
  static String sanitizePdfText(String value) {
    if (value.isEmpty) return value;
    final normalized = value
        .replaceAll('\u2022', '\u00b7')
        .replaceAll('\u2014', '-')
        .replaceAll('\u2013', '-')
        .replaceAll('\u2212', '-')
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201c', '"')
        .replaceAll('\u201d', '"')
        .replaceAll('\u2026', '...')
        .replaceAll('\u21b3', '-')
        .replaceAll('\u2192', '->')
        .replaceAll('\u00d7', 'x')
        .replaceAll('\u2713', '')
        .replaceAll('\u2714', '');
    final out = StringBuffer();
    for (final rune in normalized.runes) {
      if (rune == 0x0A ||
          rune == 0x0D ||
          (rune >= 0x20 && rune <= 0x7E) ||
          (rune >= 0xA0 && rune <= 0xFF)) {
        out.writeCharCode(rune);
      }
    }
    return out
        .toString()
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .trim();
  }

  static pw.Widget _text(
    String value, {
    double size = 8.5,
    bool bold = false,
    bool italic = false,
    PdfColor color = _ink,
  }) => pw.Text(
    sanitizePdfText(value),
    style: pw.TextStyle(
      fontSize: size == 7.5 ? 7.5 : (size < 9.5 ? 9.5 : size),
      color: color,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
    ),
  );

  static pw.Widget _panel(
    List<pw.Widget> children, {
    double minHeight = 0,
    bool summary = false,
  }) => pw.Container(
    constraints: pw.BoxConstraints(minHeight: minHeight),
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: pw.BoxDecoration(
      color: PdfColors.white,
      border: pw.Border.all(
        color: summary ? _ink : _border,
        width: summary ? 1.0 : .8,
      ),
      borderRadius: pw.BorderRadius.circular(summary ? 5 : 4),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: children,
    ),
  );
}
