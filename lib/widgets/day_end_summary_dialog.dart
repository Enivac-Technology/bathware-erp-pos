import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import '../services/day_end_summary_service.dart';
import '../services/invoice_print_service.dart';
import '../services/invoice_settings_service.dart';
import '../state/erp_store.dart';
import 'erp_button.dart';

/// Opens the interactive, printable Cashier / Shop Final Day-End Closing Report
/// (Z-Report) dialog for both Cashier and Super Admin logins.
Future<void> showDayEndSummaryDialog(
  BuildContext context,
  ErpStore store, {
  DateTime? initialDate,
}) async {
  var selectedDate = (initialDate ?? DateTime.now()).toLocal();
  selectedDate = DateTime(
    selectedDate.year,
    selectedDate.month,
    selectedDate.day,
  );
  String? selectedCashier; // null = All Staff
  var isPrinting = false;
  var isSavingPdf = false;

  String money(double v) {
    final neg = v < 0;
    final fixed = v.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final raw = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final posFromRight = raw.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    return '${neg ? '-' : ''}Rs. ${buf.toString()}.${parts[1]}';
  }

  String timeOnly(DateTime dt) {
    final l = dt.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  Future<Printer?> chooseDayEndPrinter(
    BuildContext ctx, {
    required bool forcePicker,
    bool preferCanon = false,
    bool preferReceipt = false,
  }) async {
    final allPrinters = await Printing.listPrinters();
    final available = allPrinters
        .where(
          (p) =>
              p.isAvailable && !InvoicePrintService.isDedicatedLabelPrinter(p),
        )
        .toList();
    if (available.isEmpty) {
      throw StateError(
        'No Canon or receipt printer found. Connect your Canon F166400 / LBP6030 or 80mm receipt printer and retry.',
      );
    }

    if (preferCanon) {
      final canons = available
          .where(InvoicePrintService.isCanonLaserPrinter)
          .toList();
      if (canons.isNotEmpty) {
        return canons.firstWhere(
          (p) => p.isDefault,
          orElse: () => canons.first,
        );
      }
    }

    if (preferReceipt) {
      final receipts = available
          .where(InvoicePrintService.isReceiptPrinter)
          .toList();
      if (receipts.isNotEmpty) {
        return receipts.firstWhere(
          (p) => p.isDefault,
          orElse: () => receipts.first,
        );
      }
    }

    if (!forcePicker &&
        !preferCanon &&
        !preferReceipt &&
        StationPrinterConfig.defaultPrinterName.isNotEmpty) {
      final lower = StationPrinterConfig.defaultPrinterName.toLowerCase();
      final matched = available.where(
        (p) =>
            p.name.toLowerCase() == lower ||
            p.name.toLowerCase().contains(lower),
      );
      if (matched.isNotEmpty) return matched.first;
    }

    final supported = available
        .where(InvoicePrintService.supportsBillPrinter)
        .toList();
    final choices = supported.isNotEmpty ? supported : available;
    if (!forcePicker && !preferCanon && !preferReceipt && choices.length == 1) {
      return choices.first;
    }
    if (!ctx.mounted) return null;

    return showDialog<Printer>(
      context: ctx,
      builder: (pickerCtx) => AlertDialog(
        title: const Text('Select Printer for Final Day-End Report'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final printer in choices)
                  ListTile(
                    leading: Icon(
                      InvoicePrintService.isReceiptPrinter(printer)
                          ? Icons.receipt_long_rounded
                          : Icons.print_rounded,
                      color: const Color(0xFFC4161C),
                    ),
                    title: Text(printer.name),
                    subtitle: Text(
                      InvoicePrintService.isReceiptPrinter(printer)
                          ? '80mm Thermal Receipt Summary'
                          : 'Canon / Laser Full Detailed Final Report (A5 / A4)',
                    ),
                    onTap: () => Navigator.pop(pickerCtx, printer),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(pickerCtx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final summary = DayEndSummaryService.build(
          store,
          date: selectedDate,
          cashierFilter: selectedCashier,
        );
        final cashiers = DayEndSummaryService.availableCashiers(store);
        final now = DateTime.now();
        final isToday =
            selectedDate.year == now.year &&
            selectedDate.month == now.month &&
            selectedDate.day == now.day;

        Future<void> triggerPrint({
          bool forcePicker = false,
          bool preferCanon = false,
          bool preferReceipt = false,
        }) async {
          if (isPrinting) return;
          setDialogState(() => isPrinting = true);
          try {
            final printer = await chooseDayEndPrinter(
              ctx,
              forcePicker: forcePicker,
              preferCanon: preferCanon,
              preferReceipt: preferReceipt,
            );
            if (printer == null || !ctx.mounted) return;
            final ok = await DayEndSummaryService.printSummary(
              summary,
              InvoiceLetterheadConfig.current,
              printer: printer,
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  ok
                      ? 'Final Day-End Report (${summary.formattedDate}) sent to ${printer.name}.'
                      : 'Day-End Report was not accepted by ${printer.name}.',
                ),
              ),
            );
          } catch (error) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Could not print Day-End Report: $error'),
              ),
            );
          } finally {
            if (ctx.mounted) setDialogState(() => isPrinting = false);
          }
        }

        Future<void> savePdf() async {
          if (isSavingPdf) return;
          setDialogState(() => isSavingPdf = true);
          try {
            final bytes = await DayEndSummaryService.buildA5Pdf(
              summary,
              InvoiceLetterheadConfig.current,
            );
            await FileSaver.instance.saveFile(
              name: 'Final_DayEnd_Report_${summary.formattedDate}',
              bytes: bytes,
              fileExtension: 'pdf',
              mimeType: MimeType.pdf,
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Saved Final_DayEnd_Report_${summary.formattedDate}.pdf',
                ),
              ),
            );
          } catch (error) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not save PDF: $error')),
            );
          } finally {
            if (ctx.mounted) setDialogState(() => isSavingPdf = false);
          }
        }

        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820, maxHeight: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF111114),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(18),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.summarize_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Cashier Day-End Summary (Z-Report)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${summary.formattedDate} • Full Detailed Closing Report • Generated by ${summary.generatedBy}',
                              style: const TextStyle(
                                color: Color(0xFFA1A1AA),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        color: Colors.white,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),

                // Date & Cashier Controls
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  color: const Color(0xFFF8FAFC),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Previous Day',
                            icon: const Icon(Icons.chevron_left_rounded),
                            onPressed: () => setDialogState(() {
                              selectedDate = selectedDate.subtract(
                                const Duration(days: 1),
                              );
                            }),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.calendar_today_rounded,
                              size: 15,
                            ),
                            label: Text(
                              summary.formattedDate,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  selectedDate = DateTime(
                                    picked.year,
                                    picked.month,
                                    picked.day,
                                  );
                                });
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Next Day',
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: () => setDialogState(() {
                              selectedDate = selectedDate.add(
                                const Duration(days: 1),
                              );
                            }),
                          ),
                          if (!isToday)
                            TextButton(
                              onPressed: () => setDialogState(() {
                                selectedDate = DateTime(
                                  now.year,
                                  now.month,
                                  now.day,
                                );
                              }),
                              child: const Text('Today'),
                            ),
                        ],
                      ),
                      if (cashiers.isNotEmpty)
                        SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<String?>(
                            isExpanded: true,
                            initialValue:
                                cashiers.contains(selectedCashier)
                                ? selectedCashier
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Cashier Scope',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Staff (Full Counter)'),
                              ),
                              for (final c in cashiers)
                                DropdownMenuItem<String?>(
                                  value: c,
                                  child: Text(
                                    c,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (val) =>
                                setDialogState(() => selectedCashier = val),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // Scrollable Body
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top 4 KPI Tiles
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _kpiTile(
                              label: 'Total Sales (${summary.completedBillsCount} bills)',
                              value: money(summary.totalSalesRevenue),
                              sub:
                                  'Cash: ${summary.cashBillsCount} • Credit: ${summary.creditBillsCount}',
                              color: const Color(0xFF0F766E),
                            ),
                            _kpiTile(
                              label: 'Total Cash Collected',
                              value: money(summary.totalCashCollected),
                              sub:
                                  'Incl. Credit Paid: ${money(summary.creditInitialPayments + summary.creditCollectionsLater)}',
                              color: const Color(0xFF0284C7),
                            ),
                            _kpiTile(
                              label: 'Refunds & Expenses',
                              value: money(
                                summary.totalReturnsRefunds +
                                    summary.totalExpenses,
                              ),
                              sub:
                                  'Ret: ${money(summary.totalReturnsRefunds)} • Exp: ${money(summary.totalExpenses)}',
                              color: const Color(0xFFDC2626),
                            ),
                            _kpiTile(
                              label: 'NET CASH IN DRAWER',
                              value: money(summary.netCashInDrawer),
                              sub:
                                  'New Credit Due: ${money(summary.newCreditOutstanding)}',
                              color: summary.netCashInDrawer < 0
                                  ? const Color(0xFFB91C1C)
                                  : const Color(0xFF059669),
                              highlight: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Detailed Cash Reconciliation Card
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFE4E4E7),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Sales & Cash Reconciliation',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: Color(0xFF111114),
                                ),
                              ),
                              const Divider(height: 16),
                              _lineRow(
                                'Cash Bills (${summary.cashBillsCount})',
                                money(summary.cashBillsTotal),
                              ),
                              _lineRow(
                                'Credit Bills (${summary.creditBillsCount})',
                                money(summary.creditBillsTotal),
                              ),
                              _lineRow(
                                'Total Discounts Given',
                                money(summary.totalDiscounts),
                              ),
                              _lineRow(
                                'Credit Initial Payments Collected Today',
                                money(summary.creditInitialPayments),
                              ),
                              _lineRow(
                                'Previous Credit Collections Collected Today',
                                money(summary.creditCollectionsLater),
                              ),
                              const Divider(height: 14),
                              _lineRow(
                                'Total Cash Collected',
                                money(summary.totalCashCollected),
                                bold: true,
                              ),
                              _lineRow(
                                'Less: Product Return Refunds (${summary.returnEventsCount})',
                                '-${money(summary.totalReturnsRefunds)}',
                                valueColor: const Color(0xFFDC2626),
                              ),
                              _lineRow(
                                'Less: Daily Shop Expenses (${summary.expensesForDay.length})',
                                '-${money(summary.totalExpenses)}',
                                valueColor: const Color(0xFFDC2626),
                              ),
                              const Divider(height: 14),
                              _lineRow(
                                'NET CASH IN DRAWER',
                                money(summary.netCashInDrawer),
                                bold: true,
                                valueColor: const Color(0xFF059669),
                              ),
                              if (summary.cancelledBillsCount > 0)
                                _lineRow(
                                  'Cancelled Bills Today',
                                  '${summary.cancelledBillsCount}',
                                  valueColor: const Color(0xFF991B1B),
                                ),
                              if (summary.includeAdminProfit) ...[
                                const Divider(height: 18),
                                const Text(
                                  'Admin Profit Summary (Hidden from Cashiers)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _lineRow(
                                  'Gross Profit (Sales − Cost)',
                                  money(summary.grossProfit),
                                ),
                                _lineRow(
                                  'Net Profit (After Expenses)',
                                  money(summary.netProfit),
                                  bold: true,
                                  valueColor: summary.netProfit < 0
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF059669),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Cashier Breakdown Table
                        if (summary.cashierBreakdown.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Breakdown by Cashier / Staff',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final row in summary.cashierBreakdown)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: Text(
                                            row.cashierName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            '${row.billCount} bills (${row.cashBillsCount}C / ${row.creditBillsCount}Cr)',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            'Cash: ${money(row.cashCollected)}',
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],

                        // Itemized Bills Issued on Date (included in Canon Full Report)
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE4E4E7)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                summary.includeAdminProfit
                                    ? 'Itemized Invoices with Profit on ${summary.formattedDate} (${summary.billDetailsForDay.length}) — Included on Canon Report'
                                    : 'Itemized Bills on ${summary.formattedDate} (${summary.billDetailsForDay.length}) — Included on Canon Report',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (summary.billDetailsForDay.isEmpty)
                                const Text(
                                  'No bills issued on this date.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                  ),
                                )
                              else
                                for (final row in summary.billDetailsForDay)
                                  Builder(
                                    builder: (_) {
                                      final b = row.bill;
                                      final isCompleted =
                                          b.status == BillStatus.completed;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: Color(0xFFF1F5F9),
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: 3,
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${b.invoiceNo} • ${timeOnly(b.createdAt)} • ${b.customerName?.trim().isNotEmpty == true ? b.customerName! : 'Walk-in'}',
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 12.5,
                                                    ),
                                                  ),
                                                  if (row
                                                      .itemsSummary
                                                      .isNotEmpty)
                                                    Text(
                                                      '${row.itemsSummary} (${b.cashierDisplayName})',
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        color: Color(
                                                          0xFF64748B,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: !isCompleted
                                                    ? const Color(0xFFFEE2E2)
                                                    : b.isCreditBill
                                                    ? const Color(0xFFFEF3C7)
                                                    : const Color(0xFFDCFCE7),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                !isCompleted
                                                    ? b.status.name
                                                          .toUpperCase()
                                                    : b.isCreditBill
                                                    ? 'CREDIT'
                                                    : 'CASH',
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                  money(b.grandTotal),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                                if (summary
                                                        .includeAdminProfit &&
                                                    isCompleted)
                                                  Text(
                                                    'Cost: ${money(row.cost)} • Profit: ${money(row.profit)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: row.profit < 0
                                                          ? const Color(
                                                              0xFFDC2626,
                                                            )
                                                          : const Color(
                                                              0xFF059669,
                                                            ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                            ],
                          ),
                        ),

                        // Credit Collections & Returns & Expenses Preview
                        if (summary.creditCollectionsForDay.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Credit Collections Received (${summary.creditCollectionsForDay.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final c in summary.creditCollectionsForDay)
                                  _lineRow(
                                    '${c.invoiceNo} • ${c.customerName} (${timeOnly(c.paidAt)}, ${c.recordedBy})',
                                    money(c.amount),
                                    valueColor: const Color(0xFF059669),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        if (summary.returnsForDay.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Returns & Refunds (${summary.returnsForDay.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final r in summary.returnsForDay)
                                  _lineRow(
                                    '${r.invoiceNo} • ${r.itemsSummary} (${r.reason})',
                                    '-${money(r.refundAmount)}',
                                    valueColor: const Color(0xFFDC2626),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Footer Print Actions
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    border: Border(
                      top: BorderSide(color: Color(0xFFE4E4E7)),
                    ),
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(18),
                    ),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: isSavingPdf ? null : savePdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                        label: Text(isSavingPdf ? 'Saving...' : 'Save PDF'),
                      ),
                      OutlinedButton.icon(
                        onPressed: isPrinting
                            ? null
                            : () => triggerPrint(forcePicker: true),
                        icon: const Icon(Icons.print_outlined, size: 17),
                        label: const Text('Choose Printer'),
                      ),
                      OutlinedButton.icon(
                        onPressed: isPrinting
                            ? null
                            : () => triggerPrint(preferReceipt: true),
                        icon: const Icon(Icons.receipt_long_rounded, size: 17),
                        label: const Text('Print Receipt (80mm)'),
                      ),
                      ErpButton(
                        icon: Icons.print_rounded,
                        label: isPrinting
                            ? 'Printing...'
                            : 'Print Final Report (Canon)',
                        onPressed: isPrinting
                            ? null
                            : () => triggerPrint(preferCanon: true),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _kpiTile({
  required String label,
  required String value,
  required String sub,
  required Color color,
  bool highlight = false,
}) {
  return Container(
    width: 184,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: highlight ? color.withValues(alpha: 0.08) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: highlight ? color : const Color(0xFFE4E4E7),
        width: highlight ? 1.5 : 1,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: highlight ? color : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          sub,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
      ],
    ),
  );
}

Widget _lineRow(
  String label,
  String value, {
  bool bold = false,
  Color? valueColor,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3.5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: const Color(0xFF1E293B),
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: valueColor ?? const Color(0xFF111114),
          ),
        ),
      ],
    ),
  );
}
