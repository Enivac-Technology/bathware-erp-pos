import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

/// Sends a finite ESC/POS image job without the driver's roll/page length.
class ThermalPrintService {
  static const channel = MethodChannel('bathware_shop_erp/receipt_printer');

  static Future<bool> notifyPrintJob({
    required String title,
    required String body,
  }) async {
    try {
      return await channel
              .invokeMethod<bool>('notifyPrintJob', {
                'title': title,
                'body': body,
              })
              .timeout(const Duration(seconds: 5)) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Label mode needs a TSPL PRINT command, not a receipt raster/line feed.
  static Future<bool> printLabelPdf({
    required Printer printer,
    required String name,
    required Uint8List pdf,
    required double widthMm,
    required double heightMm,
    required double gapMm,
    double horizontalOffsetMm = 0,
  }) async {
    final images = await Printing.raster(
      pdf,
      dpi: 203,
    ).toList().timeout(const Duration(seconds: 45));
    final data = encodeLabels(
      images,
      widthMm: widthMm,
      heightMm: heightMm,
      gapMm: gapMm,
      horizontalOffsetMm: horizontalOffsetMm,
    );
    return await channel
            .invokeMethod<bool>('printRaw', {
              'printer': printer.url,
              'name': name,
              'data': data,
            })
            .timeout(const Duration(seconds: 45)) ??
        false;
  }

  static Uint8List encodeLabels(
    List<PdfRaster> images, {
    required double widthMm,
    required double heightMm,
    required double gapMm,
    double horizontalOffsetMm = 0,
  }) {
    if (images.isEmpty ||
        !widthMm.isFinite ||
        !heightMm.isFinite ||
        !gapMm.isFinite ||
        !horizontalOffsetMm.isFinite ||
        widthMm <= 0 ||
        widthMm > 72 ||
        heightMm <= 0 ||
        gapMm < 0) {
      throw ArgumentError('Invalid label images, size or gap.');
    }
    String number(double value) => value.toStringAsFixed(2);
    final refXDots = (horizontalOffsetMm * 8).round();
    final data = BytesBuilder();
    void command(String value) => data.add(ascii.encode('$value\r\n'));
    command('SIZE ${number(widthMm)} mm,${number(heightMm)} mm');
    command('GAP ${number(gapMm)} mm,0 mm');
    command('DIRECTION 0,0');
    command('REFERENCE $refXDots,0');
    command('SHIFT 0');
    command('OFFSET 0 mm');
    command('SET TEAR ON');
    // A moderately dark thermal label without widening the barcode bars.
    command('DENSITY 10');
    for (final image in images) {
      if (image.width < 1 ||
          image.width > (widthMm * 8).ceil() ||
          image.height < 1 ||
          image.height > (heightMm * 8).ceil()) {
        throw StateError('The label image exceeds its configured size.');
      }
      final rowBytes = (image.width + 7) ~/ 8;
      // TSPL uses 1 for white and 0 for black, opposite to ESC/POS.
      // Keep unused bits at the right edge white as well.
      final bitmap = Uint8List(rowBytes * image.height)
        ..fillRange(0, rowBytes * image.height, 0xff);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          final offset = (y * image.width + x) * 4;
          final alpha = image.pixels[offset + 3];
          final luminance =
              (299 * image.pixels[offset] +
                  587 * image.pixels[offset + 1] +
                  114 * image.pixels[offset + 2]) ~/
              1000;
          if (255 - ((255 - luminance) * alpha ~/ 255) < 160) {
            bitmap[y * rowBytes + x ~/ 8] &= ~(0x80 >> (x % 8));
          }
        }
      }
      command('CLS');
      data.add(ascii.encode('BITMAP 0,0,$rowBytes,${image.height},0,'));
      data.add(bitmap);
      command('');
      command('PRINT 1,1');
    }
    return data.takeBytes();
  }

  static Future<bool> printPdf({
    required Printer printer,
    required String name,
    required Uint8List pdf,
    bool cutAtEnd = true,
    int feedLines = 3,
  }) async {
    final images = await Printing.raster(
      pdf,
      dpi: 203,
    ).toList().timeout(const Duration(seconds: 45));
    if (images.isEmpty) throw StateError('The receipt contains no pages.');
    final data = encodeReceipt(
      images,
      cutAtEnd: cutAtEnd,
      feedLines: feedLines,
    );
    return await channel
            .invokeMethod<bool>('printRaw', {
              'printer': printer.url,
              'name': name,
              'data': data,
            })
            .timeout(const Duration(seconds: 45)) ??
        false;
  }

  static Uint8List encodeReceipt(
    List<PdfRaster> images, {
    bool cutAtEnd = true,
    int feedLines = 3,
  }) {
    if (feedLines < 0 || feedLines > 255)
      throw ArgumentError.value(feedLines, 'feedLines');
    final bytes = BytesBuilder();
    bytes.add([0x1b, 0x40]); // Initialize: no form feed or driver page eject.
    for (final image in images) {
      if (image.width < 1 || image.width > 576 || image.height < 1) {
        throw StateError('Receipt image must fit the 576-dot print head.');
      }
      final rowBytes = (image.width + 7) ~/ 8;
      // Small bands fit the thermal printer's receive buffer.
      for (var top = 0; top < image.height; top += 128) {
        final rows = math.min(128, image.height - top);
        bytes.add([
          0x1d,
          0x76,
          0x30,
          0,
          rowBytes & 255,
          rowBytes >> 8,
          rows & 255,
          rows >> 8,
        ]);
        final band = Uint8List(rowBytes * rows);
        for (var y = 0; y < rows; y++) {
          for (var x = 0; x < image.width; x++) {
            final offset = ((top + y) * image.width + x) * 4;
            final alpha = image.pixels[offset + 3];
            final luminance =
                (299 * image.pixels[offset] +
                    587 * image.pixels[offset + 1] +
                    114 * image.pixels[offset + 2]) ~/
                1000;
            if (255 - ((255 - luminance) * alpha ~/ 255) < 160) {
              band[y * rowBytes + x ~/ 8] |= 0x80 >> (x % 8);
            }
          }
        }
        bytes.add(band);
      }
    }
    if (feedLines > 0) bytes.add([0x1b, 0x64, feedLines]);
    if (cutAtEnd) bytes.add([0x1d, 0x56, 1]);
    return bytes.takeBytes();
  }
}
