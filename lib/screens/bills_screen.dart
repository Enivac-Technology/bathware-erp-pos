import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/day_end_summary_dialog.dart';
import '../widgets/erp_button.dart';

enum BillTimeFilter { all, today, thisWeek, thisMonth, thisYear, custom }

class BillsScreen extends StatefulWidget {
  final ErpStore store;

  const BillsScreen({super.key, required this.store});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  BillTimeFilter _timeFilter = BillTimeFilter.all;
  DateTimeRange? _customRange;
  String _searchQuery = '';
  String _statusFilter = 'all'; // 'all', 'completed', 'credit', 'returned'
  bool _showPageBars = true;
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _handleBillsSearchSubmit(
    BuildContext context,
    String rawValue,
    List<SaleBill> filtered,
  ) {
    final code = rawValue.trim();
    if (code.isEmpty) return;
    final store = widget.store;
    final returnable = filtered
        .where(
          (b) =>
              b.status == BillStatus.completed &&
              b.lines.any((l) => !l.isPackageChild && l.remainingQty > 0),
        )
        .toList();
    if (returnable.isEmpty) return;

    // 1. Exact invoice number scan -> open Return dialog directly
    final exactInvoice = returnable.where(
      (b) => b.invoiceNo.toLowerCase() == code.toLowerCase(),
    );
    if (exactInvoice.length == 1) {
      _showReturnProductsDialog(context, exactInvoice.single);
      return;
    }

    // 2. Product/box/label barcode scan matching 1 returnable bill -> open Return
    //    dialog directly with that item already scanned & incremented!
    final barcodeMatched = returnable
        .where((b) => store.resolveReturnBarcodeForBill(b, code) != null)
        .toList();
    if (barcodeMatched.length == 1) {
      _showReturnProductsDialog(
        context,
        barcodeMatched.single,
        initialScannedBarcode: code,
      );
    }
  }

  bool _handleBillsScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        notification.metrics.maxScrollExtent <= 40 ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }
    final shouldShow =
        notification.metrics.pixels <= 16 ||
        notification.direction == ScrollDirection.forward;
    if (_showPageBars != shouldShow) {
      setState(() => _showPageBars = shouldShow);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final filtered = store.dashboardBills.where((b) {
      if (!_matchesTimeFilter(b.createdAt)) return false;

      if (_statusFilter == 'completed' && b.status != BillStatus.completed) {
        return false;
      } else if (_statusFilter == 'credit' &&
          (!b.isCreditBill ||
              b.status != BillStatus.completed ||
              b.creditBalance <= 0)) {
        return false;
      } else if (_statusFilter == 'returned' &&
          b.status == BillStatus.completed &&
          b.returns.isEmpty) {
        return false;
      }

      return store.billMatchesBarcodeOrQuery(b, _searchQuery);
    }).toList();

    final filteredRevenue = filtered
        .where((b) => b.status == BillStatus.completed)
        .fold<double>(0.0, (sum, b) => sum + b.grandTotal);
    final creditDue = filtered
        .where((b) => b.isCreditBill && b.status == BillStatus.completed)
        .fold<double>(0.0, (sum, b) => sum + b.creditBalance);
    final returnedCount = filtered
        .where(
          (b) =>
              b.status == BillStatus.returned ||
              b.status == BillStatus.cancelled ||
              b.returns.isNotEmpty,
        )
        .length;

    return Container(
      color: const Color(0xFFF7F7F8),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              alignment: Alignment.topCenter,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              child: _showPageBars
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header
                        Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Bills & Invoices',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111114),
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${filtered.length} Invoice(s) Shown • Total Revenue: Rs. ${filteredRevenue.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                            ErpButton(
                              variant: ErpButtonVariant.primary,
                              icon: Icons.summarize_rounded,
                              label: 'Day-End Summary (Print)',
                              onPressed: () =>
                                  showDayEndSummaryDialog(context, store),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _summaryCard(
                              icon: Icons.receipt_outlined,
                              label: 'Invoices shown',
                              value: '${filtered.length}',
                              color: const Color(0xFFC4161C),
                            ),
                            _summaryCard(
                              icon: Icons.payments_outlined,
                              label: 'Completed revenue',
                              value:
                                  'Rs. ${filteredRevenue.toStringAsFixed(0)}',
                              color: const Color(0xFF059669),
                            ),
                            _summaryCard(
                              icon: Icons.schedule_rounded,
                              label: 'Credit outstanding',
                              value: 'Rs. ${creditDue.toStringAsFixed(0)}',
                              color: const Color(0xFFD97706),
                            ),
                            _summaryCard(
                              icon: Icons.assignment_return_outlined,
                              label: 'Returned / cancelled',
                              value: '$returnedCount',
                              color: const Color(0xFFDC2626),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Search + Time & Status Filters Card
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE4E4E7)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 380,
                                    child: TextField(
                                      controller: _searchCtrl,
                                      focusNode: _searchFocus,
                                      decoration: InputDecoration(
                                        hintText:
                                            'Search or scan invoice #, returned item barcode, SKU...',
                                        prefixIcon: const Icon(
                                          Icons.qr_code_scanner_rounded,
                                        ),
                                        suffixIcon: _searchQuery.isNotEmpty
                                            ? IconButton(
                                                icon: const Icon(
                                                  Icons.clear_rounded,
                                                  size: 18,
                                                ),
                                                onPressed: () {
                                                  _searchCtrl.clear();
                                                  setState(
                                                    () => _searchQuery = '',
                                                  );
                                                },
                                              )
                                            : null,
                                        isDense: true,
                                        filled: true,
                                        fillColor: const Color(0xFFF7F7F8),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          borderSide: const BorderSide(
                                            color: Color(0xFFE4E4E7),
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          borderSide: const BorderSide(
                                            color: Color(0xFFE4E4E7),
                                          ),
                                        ),
                                      ),
                                      onChanged: (v) =>
                                          setState(() => _searchQuery = v),
                                      onSubmitted: (v) =>
                                          _handleBillsSearchSubmit(
                                            context,
                                            v,
                                            filtered,
                                          ),
                                    ),
                                  ),
                                  ErpFilterChip(
                                    icon: Icons.receipt_long_rounded,
                                    label: 'All Status',
                                    selected: _statusFilter == 'all',
                                    onSelected: (_) =>
                                        setState(() => _statusFilter = 'all'),
                                  ),
                                  ErpFilterChip(
                                    icon: Icons.check_circle_outline_rounded,
                                    label: 'Completed',
                                    accentColor: const Color(0xFF059669),
                                    selected: _statusFilter == 'completed',
                                    onSelected: (_) => setState(
                                      () => _statusFilter = 'completed',
                                    ),
                                  ),
                                  ErpFilterChip(
                                    icon: Icons.schedule_rounded,
                                    label: 'Credit Due',
                                    accentColor: const Color(0xFFD97706),
                                    selected: _statusFilter == 'credit',
                                    onSelected: (_) => setState(
                                      () => _statusFilter = 'credit',
                                    ),
                                  ),
                                  ErpFilterChip(
                                    icon: Icons.assignment_return_outlined,
                                    label: 'Returned / Cancelled',
                                    accentColor: const Color(0xFFDC2626),
                                    selected: _statusFilter == 'returned',
                                    onSelected: (_) => setState(
                                      () => _statusFilter = 'returned',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text(
                                    'Time Filter:',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  _timeChip(BillTimeFilter.all, 'All Time'),
                                  _timeChip(BillTimeFilter.today, 'Today'),
                                  _timeChip(
                                    BillTimeFilter.thisWeek,
                                    'This Week',
                                  ),
                                  _timeChip(
                                    BillTimeFilter.thisMonth,
                                    'This Month',
                                  ),
                                  _timeChip(
                                    BillTimeFilter.thisYear,
                                    'This Year',
                                  ),
                                  ErpFilterChip(
                                    icon: Icons.date_range_rounded,
                                    label:
                                        _timeFilter == BillTimeFilter.custom &&
                                            _customRange != null
                                        ? '${_fmtDate(_customRange!.start)} → ${_fmtDate(_customRange!.end)}'
                                        : 'Custom Date Range',
                                    selected:
                                        _timeFilter == BillTimeFilter.custom,
                                    onSelected: (_) =>
                                        _pickCustomRange(context),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            if (_showPageBars) const SizedBox(height: 16),
            Expanded(
              child: NotificationListener<UserScrollNotification>(
                onNotification: _handleBillsScroll,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    // Bills List
                    if (filtered.isEmpty)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE4E4E7)),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 48,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No bills found for this filter',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111114),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Completed POS bills will appear here. Try changing the time or search filter.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      ...filtered.map((bill) => _buildBillCard(context, bill)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeChip(BillTimeFilter filter, String label) {
    return ErpFilterChip(
      label: label,
      selected: _timeFilter == filter,
      onSelected: (_) => setState(() => _timeFilter = filter),
    );
  }

  Widget _summaryCard({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      width: 250,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF111114).withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                    color: Color(0xFF111114),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
    );
    if (picked != null) {
      setState(() {
        _customRange = picked;
        _timeFilter = BillTimeFilter.custom;
      });
    }
  }

  bool _matchesTimeFilter(DateTime dt) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    switch (_timeFilter) {
      case BillTimeFilter.all:
        return true;
      case BillTimeFilter.today:
        return !dt.isBefore(todayStart) &&
            dt.isBefore(todayStart.add(const Duration(days: 1)));
      case BillTimeFilter.thisWeek:
        final weekStart = todayStart.subtract(Duration(days: now.weekday - 1));
        return !dt.isBefore(weekStart) &&
            dt.isBefore(weekStart.add(const Duration(days: 7)));
      case BillTimeFilter.thisMonth:
        final monthStart = DateTime(now.year, now.month, 1);
        final nextMonth = DateTime(now.year, now.month + 1, 1);
        return !dt.isBefore(monthStart) && dt.isBefore(nextMonth);
      case BillTimeFilter.thisYear:
        return dt.year == now.year;
      case BillTimeFilter.custom:
        if (_customRange == null) return true;
        final start = DateTime(
          _customRange!.start.year,
          _customRange!.start.month,
          _customRange!.start.day,
        );
        final end = DateTime(
          _customRange!.end.year,
          _customRange!.end.month,
          _customRange!.end.day,
        ).add(const Duration(days: 1));
        return !dt.isBefore(start) && dt.isBefore(end);
    }
  }

  Widget _buildBillCard(BuildContext context, SaleBill bill) {
    final isCompleted = bill.status == BillStatus.completed;
    final hasCreditDue =
        isCompleted && bill.isCreditBill && bill.creditBalance > 0;
    final hasPartialReturn = isCompleted && bill.returns.isNotEmpty;
    final totalReturnedAmount = bill.returns.fold<double>(
      0.0,
      (s, r) => s + r.totalRefund,
    );
    final statusColor = !isCompleted
        ? const Color(0xFFDC2626)
        : (hasCreditDue ? const Color(0xFFD97706) : const Color(0xFF059669));
    final statusLabel = !isCompleted
        ? bill.status.name.toUpperCase()
        : (hasCreditDue ? 'CREDIT DUE' : 'PAID');

    final dt = bill.createdAt;
    final timeStr =
        '${_fmtDate(dt)} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showInvoicePaymentsDialog(context, bill),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 340,
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        height: 44,
                        decoration: BoxDecoration(
                          color: statusColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  bill.invoiceNo,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111114),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                                if (hasPartialReturn)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF2F2),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'PARTIAL RETURN',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFDC2626),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              (bill.customerName != null &&
                                      bill.customerName!.trim().isNotEmpty)
                                  ? '${bill.customerName}${bill.customerPhone != null && bill.customerPhone!.isNotEmpty ? ' • ${bill.customerPhone}' : ''}'
                                  : 'Walk-in Customer',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF334155),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$timeStr • Cashier: ${bill.cashierDisplayName}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Rs. ${bill.grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFC4161C),
                      ),
                    ),
                    Text(
                      '${bill.lines.length} line(s) • Paid: Rs. ${bill.paidAmount.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    if (hasCreditDue)
                      Text(
                        'Credit Due: Rs. ${bill.creditBalance.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    if (totalReturnedAmount > 0)
                      Text(
                        'Returned: Rs. ${totalReturnedAmount.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                  ],
                ),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!widget.store.isTaxDemo)
                      OutlinedButton.icon(
                        icon: Icon(
                          widget.store.isBillShownInDemoDashboard(bill)
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 16,
                        ),
                        label: Text(
                          widget.store.isBillShownInDemoDashboard(bill)
                              ? 'Shown in demo'
                              : 'Hidden from demo',
                        ),
                        onPressed: () =>
                            widget.store.setBillShownInDemoDashboard(
                              bill,
                              !widget.store.isBillShownInDemoDashboard(bill),
                            ),
                      ),
                    if (hasCreditDue)
                      ErpButton(
                        variant: ErpButtonVariant.primary,
                        compact: true,
                        icon: Icons.payments_outlined,
                        label: 'Receive Payment',
                        onPressed: () =>
                            _showReceivePaymentDialog(context, bill),
                      ),
                    if (isCompleted &&
                        bill.lines.any(
                          (l) => !l.isPackageChild && l.remainingQty > 0,
                        ))
                      ErpButton(
                        variant: ErpButtonVariant.outline,
                        compact: true,
                        icon: Icons.assignment_return_outlined,
                        label: 'Return Products',
                        onPressed: () {
                          final preScan =
                              _searchQuery.trim().isNotEmpty &&
                                      widget.store.resolveReturnBarcodeForBill(
                                            bill,
                                            _searchQuery,
                                          ) !=
                                          null
                                  ? _searchQuery.trim()
                                  : null;
                          _showReturnProductsDialog(
                            context,
                            bill,
                            initialScannedBarcode: preScan,
                          );
                        },
                      ),
                    if (isCompleted && widget.store.currentRole == UserRole.admin)
                      ErpButton(
                        variant: ErpButtonVariant.outline,
                        compact: true,
                        icon: Icons.cancel_outlined,
                        label: 'Cancel Bill',
                        onPressed: () => _showCancelBillDialog(context, bill),
                      ),
                    if (widget.store.currentRole == UserRole.admin)
                      ErpButton(
                        variant: ErpButtonVariant.outline,
                        compact: true,
                        icon: Icons.analytics_outlined,
                        label: 'Admin Bill View',
                        onPressed: () => _showAdminBillBreakdownDialog(context, bill),
                      ),
                    ErpButton(
                      variant: ErpButtonVariant.success,
                      compact: true,
                      icon: Icons.share_rounded,
                      label: 'WhatsApp e-Bill',
                      onPressed: () => showWhatsAppEBillDialog(context, bill),
                    ),
                    ErpButton(
                      variant: ErpButtonVariant.outline,
                      compact: true,
                      icon: Icons.print_outlined,
                      label: 'View / Print Invoice',
                      onPressed: () => showBillReceiptDialog(
                        context,
                        bill,
                        store: widget.store,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showAdminBillBreakdownDialog(BuildContext context, SaleBill bill) async {
    String money(double value) => 'Rs. ${value.toStringAsFixed(2)}';
    double lineCost(BillLineItem line) {
      if (line.stockAllocations.isNotEmpty) {
        return line.stockAllocations.fold<double>(0,
            (sum, a) => sum + a.unitCost * a.quantity);
      }
      final i = widget.store.products.indexWhere((p) => p.id == line.productId);
      return (i < 0 ? 0.0 : widget.store.products[i].costPrice) * line.quantity;
    }
    double retailUnitPrice(BillLineItem line) {
      if (line.unitPrice > 0) return line.unitPrice;
      final i = widget.store.products.indexWhere((p) => p.id == line.productId);
      return i < 0 ? 0 : widget.store.products[i].effectiveUnitPrice;
    }
    final headers = bill.lines.where((l) => l.isPackageHeader);
    final standalone = bill.lines.where((l) => !l.isPackageHeader && !l.isPackageChild);
    final totalCost = widget.store.billCost(bill);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Admin Bill View - ${bill.invoiceNo}'),
        content: SizedBox(
          width: 650,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final header in headers)
                  Builder(builder: (context) {
                    final children = bill.lines.where((l) => l.isPackageChild &&
                        l.parentPackageId == header.productId).toList();
                    final cost = children.fold<double>(0, (s, l) => s + lineCost(l));
                    final retail = children.fold<double>(0,
                        (s, l) => s + retailUnitPrice(l) * l.quantity);
                    final saleSubtotal = bill.lines
                        .where((line) => !line.isPackageChild)
                        .fold<double>(0, (sum, line) => sum + line.lineTotal);
                    final allocatedBillDiscount = saleSubtotal > 0
                        ? bill.billDiscount * header.lineTotal / saleSubtotal
                        : 0.0;
                    final netPackageSale = header.lineTotal - allocatedBillDiscount;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(header.name.replaceFirst('PKG: ', ''),
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            const SizedBox(height: 8),
                            for (final line in children)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(children: [
                                  Expanded(child: Text('${line.name.trim()} - ${line.quantity}')),
                                  Text(
                                    "${line.unitPrice > 0 ? 'Retail' : 'Current ref'} ${money(retailUnitPrice(line) * line.quantity)} - Cost ${money(lineCost(line))}",
                                    textAlign: TextAlign.right,
                                  ),
                                ]),
                              ),
                            const Divider(),
                            _breakdownRow('Item retail value', money(retail)),
                            _breakdownRow('Package sale price', money(header.lineTotal)),
                            if (allocatedBillDiscount > 0)
                              _breakdownRow('Allocated bill discount', money(allocatedBillDiscount)),
                            _breakdownRow('Net package sale', money(netPackageSale)),
                            _breakdownRow('Package total cost', money(cost)),
                            _breakdownRow('Package gross profit', money(netPackageSale - cost), emphasize: true),
                          ],
                        ),
                      ),
                    );
                  }),
                if (standalone.isNotEmpty) ...[
                  const Text('Other items', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final line in standalone)
                    _breakdownRow('${line.name} - ${line.quantity} - Cost ${money(lineCost(line))}', money(line.lineTotal)),
                  const Divider(),
                ],
                _breakdownRow('Bill total', money(bill.grandTotal)),
                _breakdownRow('Total cost', money(totalCost)),
                _breakdownRow('Bill gross profit', money(bill.grandTotal - totalCost), emphasize: true),
                if (bill.billDiscount > 0)
                  Text('Bill discount of ${money(bill.billDiscount)} is included in the bill total.',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Widget _breakdownRow(String label, String value, {bool emphasize = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
              color: emphasize ? const Color(0xFF047857) : null))),
          Text(value, style: TextStyle(
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
              color: emphasize ? const Color(0xFF047857) : null)),
        ]),
      );

  Future<void> _showInvoicePaymentsDialog(
    BuildContext context,
    SaleBill bill,
  ) async {
    String fmtDateTime(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    final recordedCreditSum = bill.creditPayments.fold<double>(
      0.0,
      (sum, p) => sum + p.amount,
    );
    final initialPaid = (bill.paidAmount - recordedCreditSum).clamp(
      0.0,
      bill.grandTotal,
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  color: Color(0xFFC4161C),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invoice ${bill.invoiceNo}',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    Text(
                      (bill.customerName != null &&
                              bill.customerName!.trim().isNotEmpty)
                          ? '${bill.customerName}${bill.customerPhone != null && bill.customerPhone!.isNotEmpty ? ' • ${bill.customerPhone}' : ''}'
                          : 'Walk-in Customer',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Divider(height: 16, color: Color(0xFFE4E4E7)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _billStatBox(
                        'Grand Total',
                        'Rs. ${bill.grandTotal.toStringAsFixed(0)}',
                        const Color(0xFF111114),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _billStatBox(
                        'Total Paid',
                        'Rs. ${bill.paidAmount.toStringAsFixed(0)}',
                        const Color(0xFF059669),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _billStatBox(
                        'Balance Due',
                        'Rs. ${bill.creditBalance.toStringAsFixed(0)}',
                        bill.creditBalance > 0
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Received Payment History',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 8),
                if (bill.paidAmount <= 0 && bill.creditPayments.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7F8),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE4E4E7)),
                    ),
                    child: const Text(
                      'No payments received yet for this invoice.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        if (initialPaid > 0.01)
                          _paymentHistoryTile(
                            amount: initialPaid,
                            subtitle:
                                '${fmtDateTime(bill.createdAt)} • Initial Payment (${bill.cashierDisplayName})',
                          ),
                        ...bill.creditPayments.map(
                          (p) => _paymentHistoryTile(
                            amount: p.amount,
                            subtitle:
                                '${fmtDateTime(p.paidAt)} • Received by ${p.recordedByDisplayName}',
                          ),
                        ),
                      ],
                    ),
                  ),
                if (bill.returns.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Product Returns History',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...bill.returns.map((ret) {
                    final itemSummary = ret.items
                        .map((i) => '${i.name} ×${i.quantity}')
                        .join(', ');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '-Rs. ${ret.totalRefund.toStringAsFixed(0)} Refunded',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                              Text(
                                fmtDateTime(ret.returnedAt),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            itemSummary,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF111114),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'By ${ret.processedBy} • ${ret.reason}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          actions: [
            ErpButton(
              label: 'Close',
              variant: ErpButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx),
            ),
            ErpButton(
              label: 'Copy / Share Bill',
              icon: Icons.share_rounded,
              variant: ErpButtonVariant.outline,
              onPressed: () => _copyShareBillText(context, bill),
            ),
            if (bill.status == BillStatus.completed &&
                bill.lines.any((l) => !l.isPackageChild && l.remainingQty > 0))
              ErpButton(
                label: 'Return Products',
                icon: Icons.assignment_return_outlined,
                variant: ErpButtonVariant.outline,
                onPressed: () {
                  Navigator.pop(ctx);
                  _showReturnProductsDialog(context, bill);
                },
              ),
            if (bill.status == BillStatus.completed &&
                widget.store.currentRole == UserRole.admin)
              ErpButton(
                label: 'Cancel Bill',
                icon: Icons.cancel_outlined,
                variant: ErpButtonVariant.outline,
                onPressed: () {
                  Navigator.pop(ctx);
                  _showCancelBillDialog(context, bill);
                },
              ),
            ErpButton(
              label: 'View / Print Invoice',
              icon: Icons.print_outlined,
              variant: ErpButtonVariant.secondary,
              onPressed: () {
                Navigator.pop(ctx);
                showBillReceiptDialog(context, bill, store: widget.store);
              },
            ),
            if (bill.status == BillStatus.completed && bill.creditBalance > 0)
              ErpButton(
                label: 'Receive Payment',
                icon: Icons.payments_outlined,
                variant: ErpButtonVariant.primary,
                onPressed: () {
                  Navigator.pop(ctx);
                  _showReceivePaymentDialog(context, bill);
                },
              ),
          ],
        );
      },
    );
  }

  Future<void> _copyShareBillText(BuildContext context, SaleBill bill) async {
    final dt = bill.createdAt.toLocal();
    final dateStr =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final buf = StringBuffer()
      ..writeln('*STAR GLOBAL CERAMIC — INVOICE*')
      ..writeln('Invoice: ${bill.invoiceNo}')
      ..writeln('Date: $dateStr')
      ..writeln('Cashier: ${bill.cashierDisplayName}')
      ..writeln(
        'Customer: ${(bill.customerName?.trim().isNotEmpty == true) ? bill.customerName!.trim() : 'Walk-in Customer'}'
        '${(bill.customerPhone?.trim().isNotEmpty == true) ? ' (${bill.customerPhone!.trim()})' : ''}',
      )
      ..writeln('--------------------------------');
    for (final line in bill.lines) {
      if (line.isPackageChild) {
        buf.writeln('  • ${line.name} (x${line.quantity}) [Included]');
      } else {
        buf.writeln(
          '• ${line.name} x${line.quantity} — Rs. ${line.lineTotal.toStringAsFixed(0)}',
        );
      }
    }
    buf.writeln('--------------------------------');
    if (bill.billDiscount > 0) {
      buf.writeln('Discount: Rs. ${bill.billDiscount.toStringAsFixed(0)}');
    }
    buf
      ..writeln('*Grand Total: Rs. ${bill.grandTotal.toStringAsFixed(0)}*')
      ..writeln('Paid: Rs. ${bill.paidAmount.toStringAsFixed(0)}');
    if (bill.creditBalance > 0) {
      buf.writeln('Balance Due: Rs. ${bill.creditBalance.toStringAsFixed(0)}');
    }
    buf.writeln('Thank you for shopping with Star Global Ceramic!');

    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Invoice ${bill.invoiceNo} copied! Paste in WhatsApp or SMS to share.',
        ),
      ),
    );
  }

  Widget _paymentHistoryTile({
    required double amount,
    required String subtitle,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            size: 18,
            color: Color(0xFF059669),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rs. ${amount.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111114),
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _billStatBox(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showReturnProductsDialog(
    BuildContext context,
    SaleBill bill, {
    String? initialScannedBarcode,
  }) async {
    final isAdmin = widget.store.currentRole == UserRole.admin;
    final returnQtys = <int, int>{};
    for (int i = 0; i < bill.lines.length; i++) {
      final l = bill.lines[i];
      if (!l.isPackageChild && l.remainingQty > 0) {
        returnQtys[i] = 0;
      }
    }

    final reasonCtrl = TextEditingController(text: 'Customer product return');
    final damagedLineIndexes = <int>{};
    final codeCtrl = TextEditingController();
    final scanCtrl = TextEditingController();
    final scanFocus = FocusNode();
    ReturnApprovalRequest? activeRequest;
    String? errorText;
    String? scanMessage;
    bool scanMessageIsError = false;
    int? lastScannedLineIndex;

    final originalSubtotal = bill.lines.fold<double>(
      0.0,
      (s, l) => s + l.lineTotal,
    );
    final netFactor = originalSubtotal > 0
        ? ((originalSubtotal - bill.billDiscount).clamp(0.0, originalSubtotal) /
              originalSubtotal)
        : 1.0;

    double computeRefund() {
      double sum = 0.0;
      returnQtys.forEach((idx, qty) {
        if (qty > 0 && idx < bill.lines.length) {
          final l = bill.lines[idx];
          if (l.quantity > 0) {
            sum += (l.lineTotal / l.quantity) * netFactor * qty;
          }
        }
      });
      return sum;
    }

    void applyBarcodeScan(String rawCode) {
      final trimmed = rawCode.trim();
      if (trimmed.isEmpty) return;
      final match = widget.store.resolveReturnBarcodeForBill(bill, trimmed);
      if (match == null) {
        scanMessage =
            'Barcode "$trimmed" does not match any item on ${bill.invoiceNo}.';
        scanMessageIsError = true;
        return;
      }
      final idx = match.lineIndex;
      final line = match.line;
      if (!returnQtys.containsKey(idx) || line.remainingQty <= 0) {
        scanMessage = '"${line.name}" has already been fully returned.';
        scanMessageIsError = true;
        return;
      }
      final currentQty = returnQtys[idx] ?? 0;
      if (currentQty >= line.remainingQty) {
        scanMessage =
            'All ${line.remainingQty} returnable pcs of "${line.name}" are already selected.';
        scanMessageIsError = true;
        lastScannedLineIndex = idx;
        return;
      }
      final addQty = (line.remainingQty - currentQty) < match.suggestedQty
          ? (line.remainingQty - currentQty)
          : match.suggestedQty;
      final nextQty = currentQty + addQty;
      returnQtys[idx] = nextQty;
      lastScannedLineIndex = idx;
      errorText = null;
      scanMessage =
          'Scanned: ${line.name} (+$addQty${match.isBoxScan ? ' box' : ''} → $nextQty / ${line.remainingQty} pcs)';
      scanMessageIsError = false;
    }

    if (initialScannedBarcode != null &&
        initialScannedBarcode.trim().isNotEmpty) {
      applyBarcodeScan(initialScannedBarcode);
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        var submitted = false;
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              final totalRefund = computeRefund();
              final totalPieces = returnQtys.values.fold<int>(
                0,
                (s, q) => s + q,
              );

              void handleScanSubmit(String value) {
                if (value.trim().isEmpty) return;
                setDialogState(() {
                  applyBarcodeScan(value);
                });
                scanCtrl.clear();
                scanFocus.requestFocus();
              }

              return AlertDialog(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.assignment_return_outlined,
                        color: Color(0xFFDC2626),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Return Products — ${bill.invoiceNo}',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111114),
                            ),
                          ),
                          const Text(
                            'Scan returned item barcodes or adjust quantities below. Usable items return to stock.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 560,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Barcode Scanner Bar for Direct Item Return
                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFBBF7D0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                        'return-barcode-scan-field',
                                      ),
                                      controller: scanCtrl,
                                      focusNode: scanFocus,
                                      autofocus: true,
                                      textInputAction: TextInputAction.done,
                                      decoration: InputDecoration(
                                        labelText:
                                            'Scan Returned Item Barcode (Item / Box / SKU)',
                                        hintText:
                                            'Scan sticker & press Enter to select return item...',
                                        prefixIcon: const Icon(
                                          Icons.qr_code_scanner_rounded,
                                          color: Color(0xFF059669),
                                        ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onSubmitted: handleScanSubmit,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ErpButton(
                                    label: 'Scan / Add',
                                    icon: Icons.add_rounded,
                                    variant: ErpButtonVariant.success,
                                    compact: true,
                                    onPressed: () =>
                                        handleScanSubmit(scanCtrl.text),
                                  ),
                                ],
                              ),
                              if (scanMessage != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  scanMessage!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scanMessageIsError
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (errorText != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFFCA5A5),
                              ),
                            ),
                            child: Text(
                              errorText!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFFDC2626),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Bill Items',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                setDialogState(() {
                                  for (final idx in returnQtys.keys.toList()) {
                                    returnQtys[idx] =
                                        bill.lines[idx].remainingQty;
                                  }
                                });
                              },
                              child: const Text('Return All Remaining'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ...returnQtys.entries.map((entry) {
                          final idx = entry.key;
                          final qty = entry.value;
                          final line = bill.lines[idx];
                          final isLastScanned = lastScannedLineIndex == idx;
                          final perUnit = line.quantity > 0
                              ? (line.lineTotal / line.quantity) * netFactor
                              : 0.0;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isLastScanned
                                  ? const Color(0xFFECFDF5)
                                  : (qty > 0
                                        ? const Color(0xFFFEF2F2)
                                        : const Color(0xFFF7F7F8)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                width: isLastScanned ? 1.5 : 1,
                                color: isLastScanned
                                    ? const Color(0xFF10B981)
                                    : (qty > 0
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFFE4E4E7)),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            line.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                              color: Color(0xFF111114),
                                            ),
                                          ),
                                          if (isLastScanned)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF059669),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'SCANNED',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'SKU: ${line.sku} • Sold: ${line.quantity} • Returnable: ${line.remainingQty} • Rs. ${perUnit.toStringAsFixed(0)}/unit',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          Checkbox(
                                            key: ValueKey(
                                              'return-damaged-$idx',
                                            ),
                                            value: damagedLineIndexes.contains(
                                              idx,
                                            ),
                                            onChanged: (value) =>
                                                setDialogState(() {
                                                  if (value == true) {
                                                    damagedLineIndexes.add(idx);
                                                  } else {
                                                    damagedLineIndexes.remove(
                                                      idx,
                                                    );
                                                  }
                                                }),
                                          ),
                                          const Expanded(
                                            child: Text(
                                              'Damaged / Expired — do not restock',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFFDC2626),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 20,
                                      ),
                                      onPressed: qty > 0
                                          ? () => setDialogState(
                                              () => returnQtys[idx] = qty - 1,
                                            )
                                          : null,
                                    ),
                                    SizedBox(
                                      width: 28,
                                      child: Text(
                                        '$qty',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                        size: 20,
                                      ),
                                      onPressed: qty < line.remainingQty
                                          ? () => setDialogState(
                                              () => returnQtys[idx] = qty + 1,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 12),
                        TextField(
                          controller: reasonCtrl,
                          decoration: InputDecoration(
                            labelText: 'Return Reason',
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFFF7F7F8),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        if (!isAdmin) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: codeCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: 'Admin 6-Digit Approval Code',
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFFF7F7F8),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              ErpButton(
                                label: activeRequest == null
                                    ? 'Request Code'
                                    : 'Code Sent',
                                variant: ErpButtonVariant.outline,
                                compact: true,
                                onPressed: () {
                                  final req = widget.store
                                      .requestReturnOrCancel(
                                        bill: bill,
                                        actionType: 'RETURN',
                                        reason: reasonCtrl.text.trim(),
                                      );
                                  setDialogState(() {
                                    activeRequest = req;
                                    errorText = null;
                                  });
                                },
                              ),
                            ],
                          ),
                          if (activeRequest != null)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text(
                                'Approval request sent to Admin dashboard. Enter the 6-digit code from Admin.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFD97706),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7F7F8),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFE4E4E7),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Selected: $totalPieces item(s)',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              Text(
                                'Refund: Rs. ${totalRefund.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  ErpButton(
                    label: 'Cancel',
                    variant: ErpButtonVariant.outline,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  ErpButton(
                    label: isAdmin ? 'Confirm Return' : 'Verify Code & Return',
                    icon: Icons.check_rounded,
                    variant: ErpButtonVariant.primary,
                    onPressed: () {
                      if (submitted) return;
                      final err = widget.store.processProductReturn(
                        billId: bill.id,
                        lineReturnQtys: returnQtys,
                        damagedLineIndexes: damagedLineIndexes,
                        reason: reasonCtrl.text,
                        approvalCodeUsed: isAdmin ? null : codeCtrl.text,
                      );
                      if (err != null) {
                        setDialogState(() => errorText = err);
                        return;
                      }
                      submitted = true;
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Returned $totalPieces item(s) from ${bill.invoiceNo}. Only usable items were restored to stock.',
                          ),
                          backgroundColor: const Color(0xFF059669),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          );
        },
      );
  }

  Future<void> _showReceivePaymentDialog(
    BuildContext context,
    SaleBill bill,
  ) async {
    final amountCtrl = TextEditingController(
      text: bill.creditBalance.toStringAsFixed(0),
    );
    String? errorText;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        var submitted = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Receive Credit Payment',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111114),
                    ),
                  ),
                  Text(
                    '${bill.invoiceNo} • Due: Rs. ${bill.creditBalance.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 360,
                child: TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Received Amount',
                    prefixText: 'Rs. ',
                    prefixStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                    errorText: errorText,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF7F7F8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
                    ),
                  ),
                ),
              ),
              actions: [
                ErpButton(
                  label: 'Cancel',
                  variant: ErpButtonVariant.outline,
                  onPressed: () => Navigator.pop(ctx),
                ),
                ErpButton(
                  label: 'Save & Generate Bill',
                  icon: Icons.receipt_long_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: () {
                    if (submitted) return;
                    final amt = double.tryParse(amountCtrl.text.trim());
                    if (amt == null ||
                        !amt.isFinite ||
                        amt <= 0 ||
                        amt > bill.creditBalance + 0.001) {
                      setDialogState(() {
                        errorText =
                            'Enter an amount between Rs. 1 and Rs. ${bill.creditBalance.toStringAsFixed(0)}.';
                      });
                      return;
                    }
                    submitted = true;
                    widget.store.recordCustomerCreditPayment(bill.id, amt);
                    final updatedBill = widget.store.bills.firstWhere(
                      (b) => b.id == bill.id,
                      orElse: () => bill.copyWith(
                        paidAmount: (bill.paidAmount + amt).clamp(
                          0.0,
                          bill.grandTotal,
                        ),
                      ),
                    );
                    Navigator.pop(ctx);
                    showBillReceiptDialog(
                      context,
                      updatedBill,
                      store: widget.store,
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showCancelBillDialog(
    BuildContext context,
    SaleBill bill,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _AdminCancelBillDialog(
        bill: bill,
        onConfirmCancel: (reason) {
          final error = widget.store.cancelBillByAdmin(
            billId: bill.id,
            reason: reason,
          );
          if (mounted) setState(() {});
          Navigator.pop(ctx);
          if (!context.mounted) return;
          if (error != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(error)),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Bill ${bill.invoiceNo} cancelled — stock, batches, profit & credit due reversed.',
                ),
              ),
            );
          }
        },
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }
}

class _AdminCancelBillDialog extends StatefulWidget {
  final SaleBill bill;
  final ValueChanged<String> onConfirmCancel;

  const _AdminCancelBillDialog({
    required this.bill,
    required this.onConfirmCancel,
  });

  @override
  State<_AdminCancelBillDialog> createState() => _AdminCancelBillDialogState();
}

class _AdminCancelBillDialogState extends State<_AdminCancelBillDialog> {
  final _reasonCtrl = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      title: Row(
        children: [
          const Icon(Icons.cancel_outlined, color: Color(0xFFDC2626)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Cancel Bill — ${widget.bill.invoiceNo}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                'Cancelling ${widget.bill.invoiceNo} (Rs. ${widget.bill.grandTotal.toStringAsFixed(0)}) will:\n'
                '• Restore all remaining items & batch quantities to stock\n'
                '• Reverse bill revenue, cost (COGS), and profit\n'
                '• Clear any pending customer credit due on this bill',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF991B1B),
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _reasonCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Cancellation reason (optional)',
                hintText: 'e.g. Wrong invoice / customer cancelled order',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        ErpButton(
          label: 'Keep Bill',
          variant: ErpButtonVariant.outline,
          onPressed: _submitted ? null : () => Navigator.pop(context),
        ),
        ErpButton(
          label: 'Confirm Cancel Bill',
          icon: Icons.cancel_rounded,
          variant: ErpButtonVariant.primary,
          onPressed: () {
            if (_submitted) return;
            setState(() => _submitted = true);
            widget.onConfirmCancel(_reasonCtrl.text.trim());
          },
        ),
      ],
    );
  }
}
