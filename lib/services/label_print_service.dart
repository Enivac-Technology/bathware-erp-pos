import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import 'invoice_print_service.dart';
import 'invoice_settings_service.dart';
import 'thermal_print_service.dart';

class LabelPrintService {
  static double get labelWidth =>
      InvoiceLetterheadConfig.labelSize.widthMm * PdfPageFormat.mm;
  static double get labelHeight =>
      InvoiceLetterheadConfig.labelSize.heightMm * PdfPageFormat.mm;
  static String get sizeDescription =>
      InvoiceLetterheadConfig.labelSize.description;
  static const gap = 3 * PdfPageFormat.mm;

  /// Whole 203 dpi dots per narrow bar; never squeeze a barcode to fit.
  /// Uses 2 dots/module on >=50 mm labels and 1 dot/module on compact 38 mm labels.
  static double barcodeWidth(String code) {
    if (!RegExp(r'^[0-9]+$').hasMatch(code) || code.length.isOdd) {
      throw ArgumentError('Stock barcode must contain numeric pairs.');
    }
    final modules = (code.length ~/ 2 + 2) * 11 + 13;
    for (final dotsPerModule in [2, 1]) {
      final width = modules * dotsPerModule * PdfPageFormat.inch / 203;
      final quietZone = 10 * dotsPerModule * PdfPageFormat.inch / 203;
      if (width + 2 * quietZone <= labelWidth) {
        return width;
      }
    }
    throw StateError(
      'Stock barcode is too long for a $sizeDescription label.',
    );
  }

  static Future<bool> printLabels({
    required ProductItem product,
    required StockBatch batch,
    required int count,
    required int startSequence,
    bool boxMode = false,
    Printer? printer,
  }) async {
    _validate(count, startSequence);
    if (printer != null &&
        InvoicePrintService.isReceiptPrinter(printer) &&
        !InvoicePrintService.isThermalLabelPrinter(printer)) {
      throw StateError(
        'Cannot print barcode sticker labels on receipt printer "${printer.name}". Select your barcode label printer instead.',
      );
    }
    if (printer != null && InvoicePrintService.isThermalLabelPrinter(printer)) {
      return ThermalPrintService.printLabelPdf(
        printer: printer,
        name: 'Stock labels ${product.sku} ${batch.id}',
        pdf: await buildThermalPdf(
          product: product,
          batch: batch,
          count: count,
          startSequence: startSequence,
          boxMode: boxMode,
        ),
        widthMm: labelWidth / PdfPageFormat.mm,
        heightMm: labelHeight / PdfPageFormat.mm,
        gapMm: gap / PdfPageFormat.mm,
        horizontalOffsetMm: InvoiceLetterheadConfig.labelHorizontalOffsetMm,
      );
    }
    return InvoicePrintService.printDocument(
      printer: printer,
      name: 'Labels ${product.sku} ${batch.id}',
      onLayout: (format) => buildPdf(
        product: product,
        batch: batch,
        count: count,
        startSequence: startSequence,
        boxMode: boxMode,
        paperFormat: format,
      ),
    );
  }

  /// One page per label at the saved size. TSPL handles the physical gap.
  static Future<Uint8List> buildThermalPdf({
    required ProductItem product,
    required StockBatch batch,
    required int count,
    required int startSequence,
    bool boxMode = false,
  }) async {
    _validate(count, startSequence);
    final document = pw.Document(title: 'Stock labels ${product.sku}');
    for (var i = 0; i < count; i++) {
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(labelWidth, labelHeight),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(
            child: _label(product, batch, startSequence + i, boxMode),
          ),
        ),
      );
    }
    return document.save();
  }

  static void _validate(int count, int sequence) {
    if (count < 1 || count > 50 || sequence < 1) {
      throw ArgumentError(
        'Choose between 1 and 50 labels and a valid sequence.',
      );
    }
  }

  /// Fixed-size labels on the actual Canon driver paper, with safe margins.
  static Future<Uint8List> buildPdf({
    required ProductItem product,
    required StockBatch batch,
    required int count,
    required int startSequence,
    bool boxMode = false,
    PdfPageFormat? paperFormat,
  }) async {
    _validate(count, startSequence);
    final paper =
        paperFormat ??
        PdfPageFormat(
          PdfPageFormat.a5.landscape.width,
          PdfPageFormat.a5.landscape.height,
        );
    const margin = 8 * PdfPageFormat.mm;
    final left = math.max(margin, paper.marginLeft);
    final right = math.max(margin, paper.marginRight);
    final top = math.max(margin, paper.marginTop);
    final bottom = math.max(margin, paper.marginBottom);
    final columns = ((paper.width - left - right + gap) / (labelWidth + gap))
        .floor();
    final rows = ((paper.height - top - bottom + gap) / (labelHeight + gap))
        .floor();
    if (columns < 1 || rows < 1)
      throw StateError(
        'Printer paper is too small for $sizeDescription labels. Select A5 or A4 paper.',
      );
    final perPage = columns * rows;
    final document = pw.Document(title: 'Stock batch labels ${product.sku}');
    for (var offset = 0; offset < count; offset += perPage) {
      final end = math.min(count, offset + perPage);
      document.addPage(
        pw.Page(
          pageFormat: paper,
          margin: pw.EdgeInsets.fromLTRB(left, top, right, bottom),
          build: (_) => pw.Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = offset; i < end; i++)
                _label(product, batch, startSequence + i, boxMode),
            ],
          ),
        ),
      );
    }
    return document.save();
  }

  static pw.Widget _label(
    ProductItem product,
    StockBatch batch,
    int sequence,
    bool box,
  ) {
    final code = product.stockLabelCode(batch, sequence, box: box);
    final labelSize = InvoiceLetterheadConfig.labelSize;
    final large = labelSize == StockLabelSize.mm40x60;
    final compact = labelSize == StockLabelSize.mm25x38;
    final bw = barcodeWidth(code);
    // Keep all text and the barcode aligned inside a safe horizontal margin
    // so thermal printers never clip the left or right edge.
    final horizontalMarginMm = large ? 9 : (compact ? 5 : 8);
    final contentWidth = math.max(
      bw,
      labelWidth - horizontalMarginMm * PdfPageFormat.mm,
    );
    return pw.Container(
      width: labelWidth,
      height: labelHeight,
      alignment: pw.Alignment.center,
      padding: pw.EdgeInsets.symmetric(
        vertical: (large ? 2.4 : (compact ? 1.1 : 1.5)) * PdfPageFormat.mm,
      ),
      child: pw.SizedBox(
        width: contentWidth,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    InvoicePrintService.sanitizePdfText(product.displayName),
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(
                      fontSize: large ? 9.5 : (compact ? 6.2 : 7.2),
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(width: compact ? 2.5 : 4),
                pw.Container(
                  padding: pw.EdgeInsets.symmetric(
                    horizontal: large ? 5 : (compact ? 2.5 : 3.5),
                    vertical: large ? 2 : (compact ? 0.9 : 1.2),
                  ),
                  decoration: const pw.BoxDecoration(
                    color: PdfColors.black,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(2)),
                  ),
                  child: pw.Text(
                    box
                        ? 'BOX: ${product.itemsPerBox} PCS'
                        : 'ITEM #${sequence.toString().padLeft(4, '0')}',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: large ? 7 : (compact ? 4.6 : 5.4),
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: large ? 2 : (compact ? 1.0 : 1.5)),
            pw.Container(height: 0.6, color: PdfColors.black),
            pw.SizedBox(height: large ? 2.5 : (compact ? 1.2 : 1.8)),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Rs. ${batch.sellingPrice.toStringAsFixed(2)} / pc',
                  style: pw.TextStyle(
                    fontSize: large ? 13 : (compact ? 8.0 : 9.6),
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(width: compact ? 2.5 : 4),
                pw.Flexible(
                  child: pw.Text(
                    InvoicePrintService.sanitizePdfText(
                      batch.label.replaceAll('•', '-'),
                    ),
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      fontSize: large ? 7.5 : (compact ? 4.8 : 5.6),
                    ),
                  ),
                ),
              ],
            ),
            pw.Spacer(),
            pw.Center(
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.code128(
                  useCode128A: false,
                  useCode128B: false,
                ),
                data: code,
                width: bw,
                height: (large ? 13 : (compact ? 7.2 : 8.5)) * PdfPageFormat.mm,
                color: PdfColors.black,
                backgroundColor: PdfColors.white,
                drawText: false,
              ),
            ),
            pw.SizedBox(height: compact ? 1.0 : 1.5),
            pw.Center(
              child: pw.SizedBox(
                width: compact ? contentWidth : bw,
                height: large ? 9.5 : (compact ? 5.6 : 6.8),
                child: pw.FittedBox(
                  fit: pw.BoxFit.scaleDown,
                  child: pw.Text(
                    code,
                    style: pw.TextStyle(
                      fontSize: large ? 8 : (compact ? 5.2 : 6),
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: compact ? 0.25 : 0.4,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
