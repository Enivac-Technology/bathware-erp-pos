import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import 'invoice_print_service.dart';
import 'thermal_print_service.dart';

class CashierDayEndRow {
  final String cashierName;
  final int billCount;
  final int cashBillsCount;
  final int creditBillsCount;
  final double totalSales;
  final double cashCollected;

  const CashierDayEndRow({
    required this.cashierName,
    required this.billCount,
    required this.cashBillsCount,
    required this.creditBillsCount,
    required this.totalSales,
    required this.cashCollected,
  });
}

class DayEndCreditCollectionRow {
  final String invoiceNo;
  final String customerName;
  final DateTime paidAt;
  final double amount;
  final String recordedBy;

  const DayEndCreditCollectionRow({
    required this.invoiceNo,
    required this.customerName,
    required this.paidAt,
    required this.amount,
    required this.recordedBy,
  });
}

class DayEndReturnRow {
  final String invoiceNo;
  final String customerName;
  final DateTime returnedAt;
  final double refundAmount;
  final String itemsSummary;
  final String reason;
  final String processedBy;

  const DayEndReturnRow({
    required this.invoiceNo,
    required this.customerName,
    required this.returnedAt,
    required this.refundAmount,
    required this.itemsSummary,
    required this.reason,
    required this.processedBy,
  });
}

class DayEndBillDetailRow {
  final SaleBill bill;
  final int itemCount;
  final String itemsSummary;
  final double cost;
  final double profit;
  final double discount;
  final double paidToday;
  final double balanceDue;

  const DayEndBillDetailRow({
    required this.bill,
    required this.itemCount,
    required this.itemsSummary,
    required this.cost,
    required this.profit,
    required this.discount,
    required this.paidToday,
    required this.balanceDue,
  });
}

class DayEndSummary {
  final DateTime date;
  final DateTime generatedAt;
  final String generatedBy;
  final String? cashierFilter;
  final int completedBillsCount;
  final int cashBillsCount;
  final int creditBillsCount;
  final int cancelledBillsCount;
  final int returnedBillsCount;
  final int returnEventsCount;
  final double totalSalesRevenue;
  final double cashBillsTotal;
  final double creditBillsTotal;
  final double creditInitialPayments;
  final double creditCollectionsLater;
  final double totalCashCollected;
  final double newCreditOutstanding;
  final double totalDiscounts;
  final double totalReturnsRefunds;
  final double totalExpenses;
  final double netCashInDrawer;
  final bool includeAdminProfit;
  final double totalCostOfGoods;
  final double totalDamageLoss;
  final double grossProfit;
  final double netProfit;
  final List<CashierDayEndRow> cashierBreakdown;
  final List<SaleBill> billsForDay;
  final List<DayEndBillDetailRow> billDetailsForDay;
  final List<DayEndCreditCollectionRow> creditCollectionsForDay;
  final List<DayEndReturnRow> returnsForDay;
  final List<ShopExpense> expensesForDay;

  const DayEndSummary({
    required this.date,
    required this.generatedAt,
    required this.generatedBy,
    required this.cashierFilter,
    required this.completedBillsCount,
    required this.cashBillsCount,
    required this.creditBillsCount,
    required this.cancelledBillsCount,
    required this.returnedBillsCount,
    required this.returnEventsCount,
    required this.totalSalesRevenue,
    required this.cashBillsTotal,
    required this.creditBillsTotal,
    required this.creditInitialPayments,
    required this.creditCollectionsLater,
    required this.totalCashCollected,
    required this.newCreditOutstanding,
    required this.totalDiscounts,
    required this.totalReturnsRefunds,
    required this.totalExpenses,
    required this.netCashInDrawer,
    required this.includeAdminProfit,
    required this.totalCostOfGoods,
    required this.totalDamageLoss,
    required this.grossProfit,
    required this.netProfit,
    required this.cashierBreakdown,
    required this.billsForDay,
    required this.billDetailsForDay,
    required this.creditCollectionsForDay,
    required this.returnsForDay,
    required this.expensesForDay,
  });

  String get formattedDate =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class DayEndSummaryService {
  static bool _isSameDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  static String _cleanStaffName(String raw) {
    final trimmed = raw
        .replaceFirst(RegExp(r'@gmail\.com$', caseSensitive: false), '')
        .trim();
    return trimmed.isEmpty ? 'Staff' : trimmed;
  }

  /// Collects all distinct cashier display names present in visible bills.
  static List<String> availableCashiers(ErpStore store) {
    final set = <String>{};
    for (final b in store.dashboardBills) {
      final name = b.cashierDisplayName.trim();
      if (name.isNotEmpty) set.add(name);
    }
    final list = set.toList()..sort();
    return list;
  }

  /// Builds an accurate Day-End Summary (Z-Report) with complete itemized details for a date.
  static DayEndSummary build(
    ErpStore store, {
    DateTime? date,
    String? cashierFilter,
  }) {
    final target = (date ?? DateTime.now()).toLocal();
    final day = DateTime(target.year, target.month, target.day);
    final filter = cashierFilter?.trim().isNotEmpty == true
        ? cashierFilter!.trim()
        : null;

    bool matchesCashier(String rawName) {
      if (filter == null) return true;
      final normalized = _cleanStaffName(rawName);
      return normalized.toLowerCase() == filter.toLowerCase();
    }

    final visibleBills = store.dashboardBills;
    final billsForDay = visibleBills
        .where(
          (b) => _isSameDay(b.createdAt, day) && matchesCashier(b.cashierName),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    var completedBillsCount = 0;
    var cashBillsCount = 0;
    var creditBillsCount = 0;
    var cancelledBillsCount = 0;
    var returnedBillsCount = 0;
    var totalSalesRevenue = 0.0;
    var cashBillsTotal = 0.0;
    var creditBillsTotal = 0.0;
    var creditInitialPayments = 0.0;
    var newCreditOutstanding = 0.0;
    var totalDiscounts = 0.0;
    var dayCostOfGoods = 0.0;

    final perCashier = <String, _CashierAcc>{};
    final billDetailsForDay = <DayEndBillDetailRow>[];

    for (final bill in billsForDay) {
      final topLines = bill.lines.where((l) => !l.isPackageChild).toList();
      final itemsSummary = topLines
          .take(4)
          .map((l) => '${l.name.replaceFirst('PKG: ', '').trim()} x${l.quantity}')
          .join(', ') +
          (topLines.length > 4 ? ' +${topLines.length - 4} more' : '');

      if (bill.status == BillStatus.cancelled) {
        cancelledBillsCount++;
        billDetailsForDay.add(
          DayEndBillDetailRow(
            bill: bill,
            itemCount: topLines.length,
            itemsSummary: itemsSummary,
            cost: 0.0,
            profit: 0.0,
            discount: 0.0,
            paidToday: 0.0,
            balanceDue: 0.0,
          ),
        );
        continue;
      }
      if (bill.status == BillStatus.returned) {
        returnedBillsCount++;
        billDetailsForDay.add(
          DayEndBillDetailRow(
            bill: bill,
            itemCount: topLines.length,
            itemsSummary: itemsSummary,
            cost: 0.0,
            profit: 0.0,
            discount: 0.0,
            paidToday: 0.0,
            balanceDue: 0.0,
          ),
        );
        continue;
      }
      if (bill.status != BillStatus.completed) continue;

      completedBillsCount++;
      final billDisc = store.billDiscountTotal(bill);
      final bCost = store.billCost(bill);
      final bProfit = bill.grandTotal - bCost;
      final bPaidToday = bill.isCreditBill
          ? bill.initialPaymentAmount
          : bill.grandTotal;
      totalSalesRevenue += bill.grandTotal;
      totalDiscounts += billDisc;
      dayCostOfGoods += bCost;

      billDetailsForDay.add(
        DayEndBillDetailRow(
          bill: bill,
          itemCount: topLines.length,
          itemsSummary: itemsSummary,
          cost: bCost,
          profit: bProfit,
          discount: billDisc,
          paidToday: bPaidToday,
          balanceDue: bill.isCreditBill ? bill.creditBalance : 0.0,
        ),
      );

      final cName = bill.cashierDisplayName.trim().isEmpty
          ? 'Cashier'
          : bill.cashierDisplayName.trim();
      final acc = perCashier.putIfAbsent(cName, _CashierAcc.new);
      acc.billCount++;
      acc.totalSales += bill.grandTotal;

      if (bill.isCreditBill) {
        creditBillsCount++;
        creditBillsTotal += bill.grandTotal;
        creditInitialPayments += bill.initialPaymentAmount;
        newCreditOutstanding += bill.creditBalance;
        acc.creditBillsCount++;
        acc.cashCollected += bill.initialPaymentAmount;
      } else {
        cashBillsCount++;
        cashBillsTotal += bill.grandTotal;
        acc.cashBillsCount++;
        acc.cashCollected += bill.grandTotal;
      }
    }

    // Credit installment payments collected on `day` (including on older bills).
    var creditCollectionsLater = 0.0;
    final creditCollectionsForDay = <DayEndCreditCollectionRow>[];
    for (final bill in visibleBills) {
      if (bill.status == BillStatus.cancelled) continue;
      for (final payment in bill.creditPayments) {
        if (!_isSameDay(payment.paidAt, day)) continue;
        if (!matchesCashier(payment.recordedBy)) continue;
        creditCollectionsLater += payment.amount;
        final staff = _cleanStaffName(payment.recordedBy);
        perCashier.putIfAbsent(staff, _CashierAcc.new).cashCollected +=
            payment.amount;
        creditCollectionsForDay.add(
          DayEndCreditCollectionRow(
            invoiceNo: bill.invoiceNo,
            customerName: bill.customerName?.trim().isNotEmpty == true
                ? bill.customerName!.trim()
                : 'Walk-in Customer',
            paidAt: payment.paidAt.toLocal(),
            amount: payment.amount,
            recordedBy: staff,
          ),
        );
      }
    }
    creditCollectionsForDay.sort((a, b) => a.paidAt.compareTo(b.paidAt));

    // Product return refunds processed on `day`.
    var totalReturnsRefunds = 0.0;
    var returnEventsCount = 0;
    var dayDamageLoss = 0.0;
    final returnsForDay = <DayEndReturnRow>[];
    for (final bill in visibleBills) {
      for (final ret in bill.returns) {
        if (!_isSameDay(ret.returnedAt, day)) continue;
        if (!matchesCashier(ret.processedBy)) continue;
        returnEventsCount++;
        totalReturnsRefunds += ret.totalRefund;
        dayDamageLoss += ret.damageLoss;
        final itemsDesc = ret.items
            .map((e) => '${e.name} x${e.quantity}')
            .join(', ');
        returnsForDay.add(
          DayEndReturnRow(
            invoiceNo: bill.invoiceNo,
            customerName: bill.customerName?.trim().isNotEmpty == true
                ? bill.customerName!.trim()
                : 'Walk-in Customer',
            returnedAt: ret.returnedAt.toLocal(),
            refundAmount: ret.totalRefund,
            itemsSummary: itemsDesc.isEmpty ? 'Returned items' : itemsDesc,
            reason: ret.reason.trim().isEmpty ? '-' : ret.reason.trim(),
            processedBy: _cleanStaffName(ret.processedBy),
          ),
        );
      }
    }
    returnsForDay.sort((a, b) => a.returnedAt.compareTo(b.returnedAt));

    // Daily shop expenses recorded on `day`.
    final expensesForDay = store.visibleExpenses
        .where((e) => _isSameDay(e.date, day) && matchesCashier(e.recordedBy))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final totalExpenses = expensesForDay.fold<double>(
      0.0,
      (sum, e) => sum + e.amount,
    );

    final totalCashCollected =
        cashBillsTotal + creditInitialPayments + creditCollectionsLater;
    final netCashInDrawer =
        totalCashCollected - totalReturnsRefunds - totalExpenses;

    final includeAdminProfit = store.currentRole == UserRole.admin;
    final grossProfit = totalSalesRevenue - dayCostOfGoods - dayDamageLoss;
    final netProfit = grossProfit - totalExpenses;

    final breakdown = perCashier.entries
        .map(
          (e) => CashierDayEndRow(
            cashierName: e.key,
            billCount: e.value.billCount,
            cashBillsCount: e.value.cashBillsCount,
            creditBillsCount: e.value.creditBillsCount,
            totalSales: e.value.totalSales,
            cashCollected: e.value.cashCollected,
          ),
        )
        .toList()
      ..sort((a, b) => b.totalSales.compareTo(a.totalSales));

    final generatedBy = store.currentUserName.trim().isNotEmpty
        ? store.currentUserName.trim()
        : (store.currentRole == UserRole.admin ? 'Super Admin' : 'Cashier');

    return DayEndSummary(
      date: day,
      generatedAt: DateTime.now(),
      generatedBy: generatedBy,
      cashierFilter: filter,
      completedBillsCount: completedBillsCount,
      cashBillsCount: cashBillsCount,
      creditBillsCount: creditBillsCount,
      cancelledBillsCount: cancelledBillsCount,
      returnedBillsCount: returnedBillsCount,
      returnEventsCount: returnEventsCount,
      totalSalesRevenue: totalSalesRevenue,
      cashBillsTotal: cashBillsTotal,
      creditBillsTotal: creditBillsTotal,
      creditInitialPayments: creditInitialPayments,
      creditCollectionsLater: creditCollectionsLater,
      totalCashCollected: totalCashCollected,
      newCreditOutstanding: newCreditOutstanding,
      totalDiscounts: totalDiscounts,
      totalReturnsRefunds: totalReturnsRefunds,
      totalExpenses: totalExpenses,
      netCashInDrawer: netCashInDrawer,
      includeAdminProfit: includeAdminProfit,
      totalCostOfGoods: dayCostOfGoods,
      totalDamageLoss: dayDamageLoss,
      grossProfit: grossProfit,
      netProfit: netProfit,
      cashierBreakdown: breakdown,
      billsForDay: billsForDay,
      billDetailsForDay: billDetailsForDay,
      creditCollectionsForDay: creditCollectionsForDay,
      returnsForDay: returnsForDay,
      expensesForDay: expensesForDay,
    );
  }

  static String _money(double amount) {
    final neg = amount < 0;
    final fixed = amount.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      final posFromRight = intPart.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    return '${neg ? '-' : ''}Rs. ${buf.toString()}.${parts[1]}';
  }

  static String _shortMoney(double amount) {
    final neg = amount < 0;
    final fixed = amount.abs().toStringAsFixed(0);
    final buf = StringBuffer();
    for (var i = 0; i < fixed.length; i++) {
      final posFromRight = fixed.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(fixed[i]);
    }
    return '${neg ? '-' : ''}${buf.toString()}';
  }

  static String _dateTime(DateTime dt) {
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  static String _timeOnly(DateTime dt) {
    final l = dt.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  static pw.Widget _txt(
    String value, {
    double size = 8.5,
    bool bold = false,
    pw.TextAlign? align,
  }) => pw.Text(
    InvoicePrintService.sanitizePdfText(value),
    textAlign: align,
    style: pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: PdfColors.black,
    ),
  );

  static pw.Widget _kvRow(
    String label,
    String value, {
    double size = 9.0,
    bool bold = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.8),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Expanded(child: _txt(label, size: size, bold: bold)),
        pw.SizedBox(width: 8),
        _txt(value, size: size, bold: bold, align: pw.TextAlign.right),
      ],
    ),
  );

  static pw.Widget _cell(
    String value, {
    double size = 7.8,
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
    child: _txt(value, size: size, bold: bold, align: align),
  );

  static pw.TableRow _billDetailRow(
    int index,
    DayEndBillDetailRow row, {
    required bool includeProfit,
  }) {
    final b = row.bill;
    final customer = b.customerName?.trim().isNotEmpty == true
        ? b.customerName!.trim()
        : 'Walk-in';
    final mode = b.status != BillStatus.completed
        ? b.status.name.toUpperCase()
        : (b.isCreditBill ? 'CREDIT' : 'CASH');
    final isCompleted = b.status == BillStatus.completed;
    return pw.TableRow(
      children: [
        _cell('${index + 1}', size: 7.2, align: pw.TextAlign.center),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _txt(
                '${b.invoiceNo} • ${_timeOnly(b.createdAt)}',
                size: 7.4,
                bold: true,
              ),
              if (row.itemsSummary.isNotEmpty)
                _txt(row.itemsSummary, size: 6.6),
            ],
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _txt(customer, size: 7.2, bold: true),
              _txt('${b.cashierDisplayName} • $mode', size: 6.6),
            ],
          ),
        ),
        _cell(
          _shortMoney(b.grandTotal),
          size: 7.3,
          align: pw.TextAlign.right,
        ),
        if (includeProfit) ...[
          _cell(
            isCompleted ? _shortMoney(row.cost) : '-',
            size: 7.3,
            align: pw.TextAlign.right,
          ),
          _cell(
            isCompleted ? _shortMoney(row.profit) : '-',
            size: 7.3,
            bold: true,
            align: pw.TextAlign.right,
          ),
        ],
        _cell(
          _shortMoney(row.paidToday),
          size: 7.3,
          align: pw.TextAlign.right,
        ),
      ],
    );
  }

  /// Full-detail monochrome A5/A4 portrait Final Day-End Closing Report for
  /// Canon F166400 / LBP6030 laser printers. Includes itemized bill-by-bill list,
  /// credit collections, returns, expenses, cashier totals, and cash drawer closing.
  static Future<Uint8List> buildA5Pdf(
    DayEndSummary summary,
    InvoiceLetterhead letterhead, {
    PdfPageFormat? paperFormat,
  }) async {
    final format = paperFormat ?? PdfPageFormat.a5;
    const margin = 7 * PdfPageFormat.mm;
    final doc = pw.Document(
      title: 'Final Day-End Report ${summary.formattedDate}',
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: pw.EdgeInsets.fromLTRB(
          math.max(margin, paperFormat?.marginLeft ?? 0),
          math.max(margin, paperFormat?.marginTop ?? 0),
          math.max(margin, paperFormat?.marginRight ?? 0),
          math.max(margin, paperFormat?.marginBottom ?? 0),
        ),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              _txt(
                '${letterhead.companyName} • Day-End ${summary.formattedDate}',
                size: 7.2,
              ),
              _txt(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                size: 7.2,
              ),
            ],
          ),
        ),
        build: (_) => [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              _txt(letterhead.companyName, size: 13.5, bold: true),
              if (letterhead.address.trim().isNotEmpty)
                _txt(letterhead.address, size: 8.2),
              if (letterhead.phone.trim().isNotEmpty)
                _txt('Tel: ${letterhead.phone}', size: 8.2),
              pw.SizedBox(height: 5),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.2),
                ),
                child: _txt(
                  'FINAL DAY-END CLOSING REPORT (Z-REPORT)',
                  size: 10.5,
                  bold: true,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 7),
          pw.Container(
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 0.7),
            ),
            child: pw.Column(
              children: [
                _kvRow('Business Date', summary.formattedDate, bold: true),
                _kvRow('Printed At', _dateTime(summary.generatedAt)),
                _kvRow('Printed By', summary.generatedBy),
                _kvRow(
                  'Counter Scope',
                  summary.cashierFilter == null
                      ? 'All Staff / Full Shop Counter'
                      : 'Cashier: ${summary.cashierFilter}',
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          _txt('1. SALES & CASH DRAWER CLOSING SUMMARY', size: 9.2, bold: true),
          pw.Divider(height: 5, thickness: 0.8),
          _kvRow(
            'Bills Issued (Completed / Cash / Credit)',
            '${summary.completedBillsCount} (${summary.cashBillsCount} Cash / ${summary.creditBillsCount} Credit)',
          ),
          if (summary.cancelledBillsCount > 0 || summary.returnEventsCount > 0)
            _kvRow(
              'Cancelled Bills / Return Events',
              '${summary.cancelledBillsCount} Cancelled / ${summary.returnEventsCount} Return(s)',
            ),
          _kvRow('Cash Bills Total', _money(summary.cashBillsTotal)),
          _kvRow('Credit Bills Total', _money(summary.creditBillsTotal)),
          _kvRow(
            'Total Sales Revenue',
            _money(summary.totalSalesRevenue),
            bold: true,
          ),
          if (summary.totalDiscounts > 0)
            _kvRow('Total Discounts Given', _money(summary.totalDiscounts)),
          pw.Divider(height: 6, thickness: 0.6),
          _kvRow(
            'Credit Initial Payments (Today)',
            _money(summary.creditInitialPayments),
          ),
          _kvRow(
            'Credit Installment Collections (Today)',
            _money(summary.creditCollectionsLater),
          ),
          _kvRow(
            'Total Cash Collected',
            _money(summary.totalCashCollected),
            bold: true,
          ),
          _kvRow(
            'New Credit Outstanding Added',
            _money(summary.newCreditOutstanding),
          ),
          _kvRow(
            'Less: Return Refunds Paid',
            '-${_money(summary.totalReturnsRefunds)}',
          ),
          _kvRow(
            'Less: Daily Shop Expenses',
            '-${_money(summary.totalExpenses)}',
          ),
          pw.SizedBox(height: 4),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 1.3),
            ),
            child: _kvRow(
              'NET CASH IN DRAWER (FINAL)',
              _money(summary.netCashInDrawer),
              size: 10.5,
              bold: true,
            ),
          ),
          if (summary.includeAdminProfit) ...[
            pw.SizedBox(height: 7),
            _txt('ADMIN PROFIT SUMMARY (DAY TOTAL)', size: 9.2, bold: true),
            pw.Divider(height: 5, thickness: 0.8),
            _kvRow('Total Sales Revenue', _money(summary.totalSalesRevenue)),
            _kvRow(
              'Less: Cost of Goods Sold (COGS)',
              '-${_money(summary.totalCostOfGoods)}',
            ),
            if (summary.totalDamageLoss > 0)
              _kvRow(
                'Less: Damaged Return Loss',
                '-${_money(summary.totalDamageLoss)}',
              ),
            _kvRow(
              'Gross Profit (Invoices Profit)',
              _money(summary.grossProfit),
              bold: true,
            ),
            _kvRow(
              'Less: Daily Shop Expenses',
              '-${_money(summary.totalExpenses)}',
            ),
            pw.SizedBox(height: 3),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.black, width: 1.1),
              ),
              child: _kvRow(
                'FINAL NET PROFIT (AFTER EXPENSES)',
                _money(summary.netProfit),
                size: 10.0,
                bold: true,
              ),
            ),
          ],

          // 2. Cashier / Staff Breakdown
          if (summary.cashierBreakdown.isNotEmpty) ...[
            pw.SizedBox(height: 9),
            _txt('2. STAFF / CASHIER BREAKDOWN', size: 9.2, bold: true),
            pw.SizedBox(height: 3),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.6),
              columnWidths: {
                0: const pw.FlexColumnWidth(2.4),
                1: const pw.FixedColumnWidth(36),
                2: const pw.FlexColumnWidth(1.6),
                3: const pw.FlexColumnWidth(1.6),
              },
              children: [
                pw.TableRow(
                  children: [
                    _cell('Cashier', bold: true),
                    _cell('Bills', bold: true, align: pw.TextAlign.center),
                    _cell('Total Sales', bold: true, align: pw.TextAlign.right),
                    _cell('Cash In', bold: true, align: pw.TextAlign.right),
                  ],
                ),
                for (final row in summary.cashierBreakdown)
                  pw.TableRow(
                    children: [
                      _cell(row.cashierName),
                      _cell('${row.billCount}', align: pw.TextAlign.center),
                      _cell(
                        _shortMoney(row.totalSales),
                        align: pw.TextAlign.right,
                      ),
                      _cell(
                        _shortMoney(row.cashCollected),
                        align: pw.TextAlign.right,
                      ),
                    ],
                  ),
              ],
            ),
          ],

          // 3. Complete Bill-by-Bill Details for the Day (with Cost & Profit for Admin)
          pw.SizedBox(height: 10),
          _txt(
            summary.includeAdminProfit
                ? '3. ITEMIZED INVOICES WITH PROFIT ON ${summary.formattedDate} (${summary.billDetailsForDay.length})'
                : '3. ITEMIZED INVOICES ISSUED ON ${summary.formattedDate} (${summary.billDetailsForDay.length})',
            size: 9.2,
            bold: true,
          ),
          pw.SizedBox(height: 3),
          if (summary.billDetailsForDay.isEmpty)
            _txt('No bills issued on ${summary.formattedDate}.', size: 8.2)
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.55),
              columnWidths: summary.includeAdminProfit
                  ? const {
                      0: pw.FixedColumnWidth(16),
                      1: pw.FlexColumnWidth(2.3),
                      2: pw.FlexColumnWidth(1.5),
                      3: pw.FlexColumnWidth(1.1),
                      4: pw.FlexColumnWidth(1.05),
                      5: pw.FlexColumnWidth(1.1),
                      6: pw.FlexColumnWidth(1.05),
                    }
                  : const {
                      0: pw.FixedColumnWidth(18),
                      1: pw.FlexColumnWidth(2.6),
                      2: pw.FlexColumnWidth(1.8),
                      3: pw.FlexColumnWidth(1.3),
                      4: pw.FlexColumnWidth(1.3),
                    },
              children: [
                pw.TableRow(
                  repeat: true,
                  children: [
                    _cell('#', size: 7.3, bold: true, align: pw.TextAlign.center),
                    _cell('Invoice & Items', size: 7.3, bold: true),
                    _cell('Customer / Mode', size: 7.3, bold: true),
                    _cell('Total', size: 7.3, bold: true, align: pw.TextAlign.right),
                    if (summary.includeAdminProfit) ...[
                      _cell('Cost', size: 7.3, bold: true, align: pw.TextAlign.right),
                      _cell('Profit', size: 7.3, bold: true, align: pw.TextAlign.right),
                    ],
                    _cell('Paid', size: 7.3, bold: true, align: pw.TextAlign.right),
                  ],
                ),
                for (var i = 0; i < summary.billDetailsForDay.length; i++)
                  _billDetailRow(
                    i,
                    summary.billDetailsForDay[i],
                    includeProfit: summary.includeAdminProfit,
                  ),
                pw.TableRow(
                  children: [
                    _cell('', size: 7.3, bold: true),
                    _cell(
                      'TOTAL (${summary.completedBillsCount} completed)',
                      size: 7.4,
                      bold: true,
                    ),
                    _cell('', size: 7.3),
                    _cell(
                      _shortMoney(summary.totalSalesRevenue),
                      size: 7.4,
                      bold: true,
                      align: pw.TextAlign.right,
                    ),
                    if (summary.includeAdminProfit) ...[
                      _cell(
                        _shortMoney(summary.totalCostOfGoods),
                        size: 7.4,
                        bold: true,
                        align: pw.TextAlign.right,
                      ),
                      _cell(
                        _shortMoney(
                          summary.totalSalesRevenue - summary.totalCostOfGoods,
                        ),
                        size: 7.4,
                        bold: true,
                        align: pw.TextAlign.right,
                      ),
                    ],
                    _cell(
                      _shortMoney(
                        summary.cashBillsTotal + summary.creditInitialPayments,
                      ),
                      size: 7.4,
                      bold: true,
                      align: pw.TextAlign.right,
                    ),
                  ],
                ),
              ],
            ),

          // 4. Credit Installment Collections Today
          if (summary.creditCollectionsForDay.isNotEmpty) ...[
            pw.SizedBox(height: 9),
            _txt(
              '4. CREDIT COLLECTIONS RECEIVED ON ${summary.formattedDate}',
              size: 9.2,
              bold: true,
            ),
            pw.SizedBox(height: 3),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.55),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.5),
                1: const pw.FlexColumnWidth(2.0),
                2: const pw.FixedColumnWidth(34),
                3: const pw.FlexColumnWidth(1.4),
                4: const pw.FlexColumnWidth(1.4),
              },
              children: [
                pw.TableRow(
                  children: [
                    _cell('Invoice', size: 7.5, bold: true),
                    _cell('Customer', size: 7.5, bold: true),
                    _cell('Time', size: 7.5, bold: true, align: pw.TextAlign.center),
                    _cell('By', size: 7.5, bold: true),
                    _cell('Amount', size: 7.5, bold: true, align: pw.TextAlign.right),
                  ],
                ),
                for (final c in summary.creditCollectionsForDay)
                  pw.TableRow(
                    children: [
                      _cell(c.invoiceNo, size: 7.4),
                      _cell(c.customerName, size: 7.4),
                      _cell(
                        _timeOnly(c.paidAt),
                        size: 7.4,
                        align: pw.TextAlign.center,
                      ),
                      _cell(c.recordedBy, size: 7.4),
                      _cell(
                        _money(c.amount),
                        size: 7.4,
                        bold: true,
                        align: pw.TextAlign.right,
                      ),
                    ],
                  ),
              ],
            ),
          ],

          // 5. Returns & Refunds Processed Today
          if (summary.returnsForDay.isNotEmpty) ...[
            pw.SizedBox(height: 9),
            _txt(
              '5. RETURNS & REFUNDS ON ${summary.formattedDate}',
              size: 9.2,
              bold: true,
            ),
            pw.SizedBox(height: 3),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.55),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.4),
                1: const pw.FlexColumnWidth(2.5),
                2: const pw.FlexColumnWidth(1.5),
                3: const pw.FlexColumnWidth(1.3),
              },
              children: [
                pw.TableRow(
                  children: [
                    _cell('Invoice', size: 7.5, bold: true),
                    _cell('Returned Items', size: 7.5, bold: true),
                    _cell('Reason / By', size: 7.5, bold: true),
                    _cell('Refund', size: 7.5, bold: true, align: pw.TextAlign.right),
                  ],
                ),
                for (final r in summary.returnsForDay)
                  pw.TableRow(
                    children: [
                      _cell(r.invoiceNo, size: 7.4),
                      _cell(r.itemsSummary, size: 7.3),
                      _cell('${r.reason} (${r.processedBy})', size: 7.2),
                      _cell(
                        '-${_money(r.refundAmount)}',
                        size: 7.4,
                        bold: true,
                        align: pw.TextAlign.right,
                      ),
                    ],
                  ),
              ],
            ),
          ],

          // 6. Daily Shop Expenses Today
          if (summary.expensesForDay.isNotEmpty) ...[
            pw.SizedBox(height: 9),
            _txt(
              '6. DAILY EXPENSES RECORDED ON ${summary.formattedDate}',
              size: 9.2,
              bold: true,
            ),
            pw.Divider(height: 5, thickness: 0.7),
            for (final exp in summary.expensesForDay)
              _kvRow(
                '${exp.category}: ${exp.title} (${_cleanStaffName(exp.recordedBy)})',
                '-${_money(exp.amount)}',
                size: 8.2,
              ),
          ],

          pw.SizedBox(height: 16),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Container(width: 115, height: 0.7, color: PdfColors.black),
                  pw.SizedBox(height: 3),
                  _txt('Cashier Signature', size: 8),
                ],
              ),
              pw.Column(
                children: [
                  pw.Container(width: 115, height: 0.7, color: PdfColors.black),
                  pw.SizedBox(height: 3),
                  _txt('Admin / Manager Verification', size: 8),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// Crisp 80mm thermal receipt PDF (exact fitted height so zero blank paper feeds).
  static Future<Uint8List> buildThermalReceiptPdf(
    DayEndSummary summary,
    InvoiceLetterhead letterhead,
  ) async {
    const width = 80 * PdfPageFormat.mm;
    final estimatedRows =
        28 +
        summary.cashierBreakdown.length * 2 +
        summary.expensesForDay.length +
        (summary.includeAdminProfit ? 4 : 0);
    final heightMm = math.max(125.0, estimatedRows * 5.2 + 28.0);
    final format = PdfPageFormat(width, heightMm * PdfPageFormat.mm);

    final doc = pw.Document(
      title: 'Day-End Receipt ${summary.formattedDate}',
    );
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.symmetric(
          horizontal: 3 * PdfPageFormat.mm,
          vertical: 4 * PdfPageFormat.mm,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            _txt(
              letterhead.companyName,
              size: 11,
              bold: true,
              align: pw.TextAlign.center,
            ),
            _txt(
              'DAY-END SUMMARY',
              size: 10,
              bold: true,
              align: pw.TextAlign.center,
            ),
            pw.Divider(height: 8, thickness: 1),
            _kvRow('Date', summary.formattedDate, size: 8.5, bold: true),
            _kvRow('Printed', _dateTime(summary.generatedAt), size: 8),
            _kvRow('By', summary.generatedBy, size: 8),
            if (summary.cashierFilter != null)
              _kvRow('Cashier', summary.cashierFilter!, size: 8),
            pw.Divider(height: 8, thickness: 0.8),
            _kvRow(
              'Bills (Cash/Credit)',
              '${summary.completedBillsCount} (${summary.cashBillsCount}/${summary.creditBillsCount})',
              size: 8.5,
            ),
            if (summary.cancelledBillsCount > 0)
              _kvRow(
                'Cancelled Bills',
                '${summary.cancelledBillsCount}',
                size: 8.5,
              ),
            if (summary.returnEventsCount > 0)
              _kvRow('Returns', '${summary.returnEventsCount}', size: 8.5),
            pw.Divider(height: 8, thickness: 0.8),
            _kvRow('Cash Sales', _money(summary.cashBillsTotal), size: 8.5),
            _kvRow('Credit Sales', _money(summary.creditBillsTotal), size: 8.5),
            _kvRow(
              'TOTAL SALES',
              _money(summary.totalSalesRevenue),
              size: 9,
              bold: true,
            ),
            if (summary.totalDiscounts > 0)
              _kvRow('Discounts', _money(summary.totalDiscounts), size: 8),
            pw.Divider(height: 8, thickness: 0.8),
            _kvRow(
              'Credit Init. Paid',
              _money(summary.creditInitialPayments),
              size: 8.5,
            ),
            _kvRow(
              'Credit Collected',
              _money(summary.creditCollectionsLater),
              size: 8.5,
            ),
            _kvRow(
              'TOTAL CASH IN',
              _money(summary.totalCashCollected),
              size: 9,
              bold: true,
            ),
            _kvRow(
              'Less Refunds',
              '-${_money(summary.totalReturnsRefunds)}',
              size: 8.5,
            ),
            _kvRow(
              'Less Expenses',
              '-${_money(summary.totalExpenses)}',
              size: 8.5,
            ),
            pw.Divider(height: 8, thickness: 1.1),
            _kvRow(
              'NET CASH DRAWER',
              _money(summary.netCashInDrawer),
              size: 10,
              bold: true,
            ),
            _kvRow(
              'New Credit Due',
              _money(summary.newCreditOutstanding),
              size: 8.5,
            ),
            if (summary.includeAdminProfit) ...[
              pw.Divider(height: 8, thickness: 0.8),
              _kvRow('Gross Profit', _money(summary.grossProfit), size: 8.5),
              _kvRow(
                'Net Profit',
                _money(summary.netProfit),
                size: 9,
                bold: true,
              ),
            ],
            if (summary.cashierBreakdown.isNotEmpty) ...[
              pw.Divider(height: 8, thickness: 0.8),
              _txt('BY CASHIER', size: 8.5, bold: true),
              for (final row in summary.cashierBreakdown)
                _kvRow(
                  '${row.cashierName} (${row.billCount})',
                  _money(row.cashCollected),
                  size: 8,
                ),
            ],
            pw.SizedBox(height: 10),
            _txt(
              'Cashier Sign: ___________________',
              size: 8,
              align: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 6),
            _txt(
              'Admin Sign:   ___________________',
              size: 8,
              align: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Directly finds and prints the full-detail Final Day-End Closing Report on
  /// the connected Canon F166400 / LBP6030 laser printer.
  static Future<bool> printOnCanon(
    DayEndSummary summary,
    InvoiceLetterhead letterhead, {
    Printer? printer,
  }) async {
    var target = printer;
    if (target == null) {
      final printers = await Printing.listPrinters();
      final canonMatches = printers
          .where(
            (p) => p.isAvailable && InvoicePrintService.isCanonLaserPrinter(p),
          )
          .toList();
      if (canonMatches.isEmpty) {
        throw StateError(
          'Canon LBP6030 / F166400 printer was not found or is offline. Connect the Canon printer or use "Choose Printer".',
        );
      }
      target = canonMatches.firstWhere(
        (p) => p.isDefault,
        orElse: () => canonMatches.first,
      );
    }
    return printSummary(summary, letterhead, printer: target);
  }

  /// Prints the Day-End Summary on either an 80mm thermal receipt printer or Canon laser printer.
  static Future<bool> printSummary(
    DayEndSummary summary,
    InvoiceLetterhead letterhead, {
    required Printer printer,
  }) async {
    if (InvoicePrintService.isDedicatedLabelPrinter(printer)) {
      throw StateError(
        'Cannot print Day-End Summary on a barcode sticker printer (${printer.name}). Select the receipt printer or Canon F166400 / LBP6030.',
      );
    }
    if (InvoicePrintService.isReceiptPrinter(printer)) {
      final pdf = await buildThermalReceiptPdf(summary, letterhead);
      return ThermalPrintService.printPdf(
        printer: printer,
        name: 'DayEnd ${summary.formattedDate}',
        pdf: pdf,
      );
    }
    return Printing.directPrintPdf(
      printer: printer,
      name: 'Final DayEnd Report ${summary.formattedDate}',
      format: PdfPageFormat.a5,
      outputType: OutputType.grayscale,
      dynamicLayout: true,
      usePrinterSettings: true,
      onLayout: (format) =>
          buildA5Pdf(summary, letterhead, paperFormat: format),
    );
  }
}

class _CashierAcc {
  int billCount = 0;
  int cashBillsCount = 0;
  int creditBillsCount = 0;
  double totalSales = 0.0;
  double cashCollected = 0.0;
}
