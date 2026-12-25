import 'dart:io' show Directory, File, Platform, Process, ProcessResult, ProcessStartMode;

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/erp_models.dart';
import 'invoice_print_service.dart';

class EBillShareResult {
  final Uri uri;
  final String pdfPath;
  final bool pdfCopiedToClipboard;
  final bool openedDesktopApp;

  const EBillShareResult({
    required this.uri,
    required this.pdfPath,
    required this.pdfCopiedToClipboard,
    required this.openedDesktopApp,
  });
}

class EBillShareService {
  /// Converts Sri Lankan local phone numbers (e.g. `077-123 4567`, `771234567`,
  /// `+94 77 123 4567`) into digits-only WhatsApp format (`94771234567`).
  /// Returns an empty string if no valid phone number is provided.
  static String normalizeWhatsAppPhone(String? raw) {
    final digits = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('00')) {
      return digits.substring(2);
    }
    if (digits.length == 10 && digits.startsWith('0')) {
      return '94${digits.substring(1)}';
    }
    if (digits.length == 9 && !digits.startsWith('0')) {
      return '94$digits';
    }
    return digits;
  }

  static String _fmtDate(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  /// Formats a clean digital e-Bill ready to send to the customer on WhatsApp.
  static String buildWhatsAppEBillText(
    SaleBill bill,
    InvoiceLetterhead letterhead,
  ) {
    String clean(String v) => InvoicePrintService.sanitizePdfText(v);
    String money(double v) => v.toStringAsFixed(2);

    final status = bill.status != BillStatus.completed
        ? bill.status.name.toUpperCase()
        : bill.isCreditBill
        ? 'CREDIT BILL'
        : 'PAID';
    final customer =
        (bill.customerName != null && bill.customerName!.trim().isNotEmpty)
        ? clean(bill.customerName!)
        : 'Walk-in Customer';
    final subtotal = bill.lines.fold<double>(
      0,
      (sum, line) => sum + (line.isPackageChild ? 0 : line.lineTotal),
    );

    final buf = StringBuffer();
    buf.writeln('*${clean(letterhead.companyName)}*');
    if (letterhead.tagline.trim().isNotEmpty) {
      buf.writeln(clean(letterhead.tagline));
    }
    final contactParts = <String>[
      if (letterhead.address.trim().isNotEmpty) clean(letterhead.address),
      if (letterhead.phone.trim().isNotEmpty) 'Tel: ${clean(letterhead.phone)}',
    ];
    if (contactParts.isNotEmpty) {
      buf.writeln(contactParts.join(' | '));
    }
    buf.writeln('--------------------------------');
    buf.writeln('*DIGITAL E-BILL ($status)*');
    buf.writeln('Invoice No: *${clean(bill.invoiceNo)}*');
    buf.writeln('Date: ${_fmtDate(bill.createdAt)}');
    buf.writeln('Customer: $customer');
    if (bill.customerPhone != null && bill.customerPhone!.trim().isNotEmpty) {
      buf.writeln('Phone: ${clean(bill.customerPhone!)}');
    }
    buf.writeln('Cashier: ${clean(bill.cashierDisplayName)}');
    buf.writeln('--------------------------------');

    var idx = 1;
    for (final line in bill.lines) {
      final lineName = clean(line.name);
      if (line.isPackageChild) {
        buf.writeln('   - $lineName x${line.quantity} (INCLUDED)');
      } else {
        final discNote = line.discountAmount > 0
            ? ' (Disc -Rs. ${money(line.discountAmount)})'
            : '';
        final retNote = line.returnedQty > 0
            ? ' [Returned: ${line.returnedQty}]'
            : '';
        buf.writeln(
          '$idx. $lineName$retNote\n'
          '   ${line.quantity} x Rs. ${money(line.unitPrice)}$discNote = *Rs. ${money(line.lineTotal)}*',
        );
        idx++;
      }
    }

    buf.writeln('--------------------------------');
    if (bill.billDiscount > 0) {
      buf.writeln('Subtotal: Rs. ${money(subtotal)}');
      buf.writeln('Bill Discount: -Rs. ${money(bill.billDiscount)}');
    }
    buf.writeln('*GRAND TOTAL: Rs. ${money(bill.grandTotal)}*');
    buf.writeln(
      '${bill.isCreditBill ? 'Total Paid' : 'Paid Cash'}: Rs. ${money(bill.paidAmount)}',
    );
    if (bill.isCreditBill) {
      buf.writeln('*Balance Due: Rs. ${money(bill.creditBalance)}*');
      if (bill.creditDueDate != null) {
        buf.writeln('Credit Due Date: ${_fmtDate(bill.creditDueDate!)}');
      }
    }
    if (letterhead.footerNote.trim().isNotEmpty) {
      buf.writeln('--------------------------------');
      buf.writeln(clean(letterhead.footerNote));
    }
    return buf.toString().trim();
  }

  /// Builds a safe `https://wa.me/...` URI. If an extremely long invoice would
  /// exceed Windows URL launch length limits, the URL carries a clean summary
  /// while the full e-Bill text is also placed on the clipboard.
  static Uri buildWhatsAppUri(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    String? phoneOverride,
  }) {
    final phone = normalizeWhatsAppPhone(phoneOverride ?? bill.customerPhone);
    var message = buildWhatsAppEBillText(bill, letterhead);
    if (Uri.encodeQueryComponent(message).length > 1750) {
      final shortBuf = StringBuffer()
        ..writeln('*${InvoicePrintService.sanitizePdfText(letterhead.companyName)}*')
        ..writeln('Invoice No: *${InvoicePrintService.sanitizePdfText(bill.invoiceNo)}*')
        ..writeln('Date: ${_fmtDate(bill.createdAt)}')
        ..writeln(
          'Customer: ${InvoicePrintService.sanitizePdfText(bill.customerName?.trim().isNotEmpty == true ? bill.customerName! : 'Walk-in Customer')}',
        )
        ..writeln('Items: ${bill.lines.length} line(s)')
        ..writeln('*GRAND TOTAL: Rs. ${bill.grandTotal.toStringAsFixed(2)}*')
        ..writeln('Paid: Rs. ${bill.paidAmount.toStringAsFixed(2)}');
      if (bill.isCreditBill) {
        shortBuf.writeln(
          '*Balance Due: Rs. ${bill.creditBalance.toStringAsFixed(2)}*',
        );
      }
      shortBuf.writeln('(Full itemized e-Bill copied to clipboard / attach PDF)');
      message = shortBuf.toString().trim();
    }

    return Uri(
      scheme: 'https',
      host: 'wa.me',
      path: phone.isEmpty ? '/' : '/$phone',
      queryParameters: {'text': message},
    );
  }

  /// Builds a native `whatsapp://send?...` URI for Windows WhatsApp Desktop.
  static Uri buildWhatsAppDesktopUri(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    String? phoneOverride,
  }) {
    final phone = normalizeWhatsAppPhone(phoneOverride ?? bill.customerPhone);
    final webUri = buildWhatsAppUri(
      bill,
      letterhead,
      phoneOverride: phoneOverride,
    );
    return Uri(
      scheme: 'whatsapp',
      host: 'send',
      queryParameters: {
        if (phone.isNotEmpty) 'phone': phone,
        'text': webUri.queryParameters['text'] ?? '',
      },
    );
  }

  /// Generates and writes the customer's A5 e-Bill PDF directly into
  /// `Downloads\Enivac_Bathware_eBills\` (no blocking Save dialog) so it can be
  /// attached immediately in WhatsApp or opened cleanly.
  static Future<String> exportEBillPdfFile(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    Directory? targetDirectory,
  }) async {
    final pdfBytes = await InvoicePrintService.buildPdf(bill, letterhead);
    final safeNo = bill.invoiceNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    Directory dir;
    if (targetDirectory != null) {
      dir = targetDirectory;
    } else {
      final home =
          Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        final downloads = Directory(
          '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}Enivac_Bathware_eBills',
        );
        dir = downloads;
      } else {
        dir = Directory.systemTemp;
      }
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final filePath =
        '${dir.path}${Platform.pathSeparator}Enivac_Invoice_$safeNo.pdf';
    final file = File(filePath);
    await file.writeAsBytes(pdfBytes, flush: true);
    return file.path;
  }

  /// Places the generated e-Bill PDF file directly onto the Windows Clipboard
  /// (`CF_HDROP`) so pressing `Ctrl+V` in WhatsApp attaches and sends the PDF.
  static Future<bool> copyFileToWindowsClipboard(String filePath) async {
    if (kIsWeb || !Platform.isWindows) return false;
    final escaped = filePath.replaceAll("'", "''");
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-WindowStyle',
        'Hidden',
        '-STA',
        '-Command',
        "Add-Type -AssemblyName System.Windows.Forms; "
            "\$c = New-Object System.Collections.Specialized.StringCollection; "
            "[void]\$c.Add('$escaped'); "
            "[System.Windows.Forms.Clipboard]::SetFileDropList(\$c)",
      ]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _hasWindowsWhatsAppProtocol() async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final ProcessResult res = await Process.run('powershell', [
        '-NoProfile',
        '-WindowStyle',
        'Hidden',
        '-Command',
        "if (Test-Path 'Registry::HKEY_CLASSES_ROOT\\whatsapp') { '1' } else { '0' }",
      ]);
      return res.exitCode == 0 && res.stdout.toString().trim() == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> openEBillFolder(String filePath) async {
    if (kIsWeb) return;
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [
        '/select,$filePath',
      ], mode: ProcessStartMode.detached);
    }
  }

  /// Generates the real A5 e-Bill PDF, puts the PDF file onto the Windows
  /// clipboard (ready for instant `Ctrl+V` attach), copies text as fallback,
  /// and opens the customer's WhatsApp Desktop / Web chat directly.
  static Future<EBillShareResult> openWhatsAppEBillWithPdf(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    String? phoneOverride,
  }) async {
    final fullText = buildWhatsAppEBillText(bill, letterhead);
    final webUri = buildWhatsAppUri(
      bill,
      letterhead,
      phoneOverride: phoneOverride,
    );
    final pdfPath = await exportEBillPdfFile(bill, letterhead);
    final copiedFile = await copyFileToWindowsClipboard(pdfPath);
    if (!copiedFile) {
      await Clipboard.setData(ClipboardData(text: fullText));
    }

    var openedDesktop = false;
    if (!kIsWeb) {
      Uri launchUri = webUri;
      if (Platform.isWindows && await _hasWindowsWhatsAppProtocol()) {
        launchUri = buildWhatsAppDesktopUri(
          bill,
          letterhead,
          phoneOverride: phoneOverride,
        );
        openedDesktop = true;
      }
      final url = launchUri.toString();
      if (Platform.isWindows) {
        final psEscaped = url.replaceAll("'", "''");
        await Process.start(
          'powershell',
          [
            '-NoProfile',
            '-WindowStyle',
            'Hidden',
            '-Command',
            "Start-Process '$psEscaped'",
          ],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start('open', [url], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
      }
    }
    return EBillShareResult(
      uri: webUri,
      pdfPath: pdfPath,
      pdfCopiedToClipboard: copiedFile,
      openedDesktopApp: openedDesktop,
    );
  }

  /// Copies the full e-Bill text to the clipboard and opens the WhatsApp chat
  /// for [phoneOverride] (or `bill.customerPhone`).
  static Future<Uri> openWhatsAppEBill(
    SaleBill bill,
    InvoiceLetterhead letterhead, {
    String? phoneOverride,
  }) async {
    final fullText = buildWhatsAppEBillText(bill, letterhead);
    await Clipboard.setData(ClipboardData(text: fullText));
    final uri = buildWhatsAppUri(
      bill,
      letterhead,
      phoneOverride: phoneOverride,
    );
    if (!kIsWeb) {
      var launchUri = uri;
      if (Platform.isWindows && await _hasWindowsWhatsAppProtocol()) {
        launchUri = buildWhatsAppDesktopUri(
          bill,
          letterhead,
          phoneOverride: phoneOverride,
        );
      }
      final url = launchUri.toString();
      if (Platform.isWindows) {
        final psEscaped = url.replaceAll("'", "''");
        await Process.start(
          'powershell',
          [
            '-NoProfile',
            '-WindowStyle',
            'Hidden',
            '-Command',
            "Start-Process '$psEscaped'",
          ],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start('open', [url], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
      }
    }
    return uri;
  }

  /// Builds and saves the crisp toner-saving A5 invoice PDF so it can be
  /// attached directly in WhatsApp or archived.
  static Future<String?> saveEBillPdf(
    SaleBill bill,
    InvoiceLetterhead letterhead,
  ) async {
    final pdfBytes = await InvoicePrintService.buildPdf(bill, letterhead);
    final safeNo = bill.invoiceNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return FileSaver.instance.saveAs(
      name: 'Enivac_Invoice_$safeNo',
      bytes: pdfBytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
      dialogTitle: 'Save e-Bill PDF (${bill.invoiceNo})',
    );
  }
}
