import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/day_end_summary_dialog.dart';
import '../widgets/erp_button.dart';

enum SalesRange { daily, weekly, monthly, yearly }

class AdminDashboardScreen extends StatefulWidget {
  final ErpStore store;
  final ValueChanged<int> onNavigateTab;

  const AdminDashboardScreen({
    super.key,
    required this.store,
    required this.onNavigateTab,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  SalesRange _selectedRange = SalesRange.daily;
  int? _selectedBarIndex;

  ErpStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final pendingCodes = store.pendingApprovals;
    final userName = store.currentUserName.trim().isNotEmpty
        ? store.currentUserName.trim()
        : 'Administrator';

    return Container(
      color: const Color(0xFFF7F7F8),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Executive Header
                _buildDashboardHeader(context, userName),
                const SizedBox(height: 20),

                // Live Admin Return/Cancel Pop-up Code Alert Box
                if (pendingCodes.isNotEmpty) ...[
                  _buildPendingApprovalsBanner(pendingCodes),
                  const SizedBox(height: 20),
                ],

                // Live Today's Operations Strip
                _buildTodayPulseSection(),
                const SizedBox(height: 20),

                // Responsive 4-Column KPI Grid
                _buildKpiGrid(),
                const SizedBox(height: 20),

                // Profit, Cost & Discount Summary
                _buildProfitSummarySection(),
                const SizedBox(height: 20),

                // Stock Valuation Breakdown (Total vs. Tiles vs. Bathware & Hardware)
                _buildStockValuationSection(),
                const SizedBox(height: 24),
                lineDivider(color: const Color(0xFFE4E4E7), thickness: 1),
                const SizedBox(height: 24),

                // Operational Workspace: Sales Analysis Graphs + Live Insights
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 980;
                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: _buildSalesAnalysisCard()),
                          const SizedBox(width: 20),
                          Expanded(flex: 5, child: _buildLiveInsightsColumn()),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        _buildSalesAnalysisCard(),
                        const SizedBox(height: 20),
                        _buildLiveInsightsColumn(),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _fmtMoney(double value) {
    final neg = value < 0;
    final raw = value.abs().round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final posFromRight = raw.length - i;
      if (i > 0 && posFromRight % 3 == 0) {
        buf.write(',');
      }
      buf.write(raw[i]);
    }
    return '${neg ? '-' : ''}Rs. ${buf.toString()}';
  }

  Widget _buildDashboardHeader(BuildContext context, String userName) {
    final now = DateTime.now();
    final dateLabel =
        '${_weekdayName(now.weekday)}, ${_shortMonth(now.month)} ${now.day}, ${now.year}';

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Admin Dashboard',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111114),
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Welcome back, $userName — Real-time overview of sales, stock, packages & payables.',
          style: const TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
        ),
      ],
    );

    final statusPills = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.calendar_today_rounded,
            size: 14,
            color: Color(0xFF64748B),
          ),
          const SizedBox(width: 7),
          Text(
            dateLabel,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: 16),
              statusPills,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [titleBlock, const SizedBox(height: 12), statusPills],
        );
      },
    );
  }

  Widget _buildPendingApprovalsBanner(
    List<ReturnApprovalRequest> pendingCodes,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFB923C), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEDD5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.notifications_active_rounded,
                  color: Color(0xFFEA580C),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Live Admin Approval Required — Cashier Return / Cancel Requests',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9A3412),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...pendingCodes.map((req) {
            return Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Invoice ${req.invoiceNo} (${req.actionType}) — Rs. ${req.billTotal.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111114),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Requested by: ${req.requestedByCashier} • ${req.reason}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111114),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'CODE: ${req.approvalCode}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTodayPulseSection() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayBills = store.dashboardBills
        .where(
          (b) =>
              b.status == BillStatus.completed &&
              !b.createdAt.toLocal().isBefore(todayStart),
        )
        .toList();
    final todaySales = todayBills.fold<double>(
      0.0,
      (sum, b) => sum + b.grandTotal,
    );
    final todayCost = todayBills.fold<double>(
      0.0,
      (sum, b) => sum + store.billCost(b),
    );
    final todayGrossProfit = todaySales - todayCost;
    final todayExpenses = store.todayExpenses;
    final todayProfit = todayGrossProfit - todayExpenses;
    final todayCreditCount = todayBills.where((b) => b.isCreditBill).length;
    final byCashier = <String, ({int count, double total})>{};
    for (final b in todayBills) {
      final name = b.cashierDisplayName.trim().isEmpty
          ? 'Staff'
          : b.cashierDisplayName.trim();
      final prev = byCashier[name] ?? (count: 0, total: 0.0);
      byCashier[name] = (
        count: prev.count + 1,
        total: prev.total + b.grandTotal,
      );
    }
    var topCashierText = 'No bills issued today yet';
    if (byCashier.isNotEmpty) {
      final sorted = byCashier.entries.toList()
        ..sort((a, b) => b.value.total.compareTo(a.value.total));
      final top = sorted.first;
      topCashierText =
          '${top.key} • ${top.value.count} bill${top.value.count == 1 ? '' : 's'} (${_fmtMoney(top.value.total)})';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0E0E11), Color(0xFF1F1F25)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B2B33)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          final stats = Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              _todayMetricChip(
                label: "TODAY'S SALES",
                value: _fmtMoney(todaySales),
                sub:
                    '${todayBills.length} bill${todayBills.length == 1 ? '' : 's'} ($todayCreditCount credit)',
                accent: const Color(0xFF34D399),
              ),
              _todayMetricChip(
                label: "TODAY'S EXPENSES",
                value: _fmtMoney(todayExpenses),
                sub: 'Daily shop expenses',
                accent: const Color(0xFFF87171),
              ),
              _todayMetricChip(
                label: "TODAY'S NET PROFIT",
                value: _fmtMoney(todayProfit),
                sub: todaySales > 0
                    ? 'Gross ${_fmtMoney(todayGrossProfit)} · ${((todayProfit / todaySales) * 100).toStringAsFixed(1)}% net'
                    : (todayExpenses > 0
                          ? 'After ${_fmtMoney(todayExpenses)} expense'
                          : 'Waiting for first sale'),
                accent: todayProfit >= 0
                    ? const Color(0xFF60A5FA)
                    : const Color(0xFFF87171),
              ),
              _todayMetricChip(
                label: 'TOP SELLER TODAY',
                value: topCashierText,
                sub: '${byCashier.length} active staff today',
                accent: const Color(0xFFFBBF24),
              ),
            ],
          );

          final actionBtn = Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ErpButton(
                label: 'Day-End Summary',
                icon: Icons.summarize_rounded,
                variant: ErpButtonVariant.secondary,
                onPressed: () => showDayEndSummaryDialog(context, store),
              ),
              ErpButton(
                label: '+ Daily Expense',
                icon: Icons.account_balance_wallet_outlined,
                variant: ErpButtonVariant.outline,
                onPressed: () => widget.onNavigateTab(12),
              ),
              ErpButton(
                label: "View Today's Bills",
                icon: Icons.receipt_long_rounded,
                variant: ErpButtonVariant.primary,
                onPressed: () => widget.onNavigateTab(5),
              ),
            ],
          );

          if (!isWide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [stats, const SizedBox(height: 14), actionBtn],
            );
          }
          return Row(
            children: [
              Expanded(child: stats),
              const SizedBox(width: 16),
              actionBtn,
            ],
          );
        },
      ),
    );
  }

  Widget _todayMetricChip({
    required String label,
    required String value,
    required String sub,
    required Color accent,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: accent,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFFA1A1AA)),
        ),
      ],
    );
  }

  Widget _buildKpiGrid() {
    final lowCount = store.lowStockProducts.length;
    final pkgCount = store.packages.length;
    final cards = [
      _KpiData(
        title: 'Total Sales Revenue',
        value: _fmtMoney(store.totalSalesRevenue),
        subtitle: '${store.dashboardBills.length} Invoices Issued',
        icon: Icons.payments_rounded,
        color: const Color(0xFF0F766E),
        bgTint: const Color(0xFFF0FDFA),
        onTap: () => widget.onNavigateTab(1),
      ),
      _KpiData(
        title: 'Low Stock Alerts',
        value: '$lowCount ${lowCount == 1 ? 'Item' : 'Items'}',
        subtitle: 'Out of ${store.products.length} Total Products',
        icon: Icons.warning_amber_rounded,
        color: lowCount > 0 ? const Color(0xFFDC2626) : const Color(0xFF059669),
        bgTint: lowCount > 0
            ? const Color(0xFFFEF2F2)
            : const Color(0xFFECFDF5),
        onTap: () => widget.onNavigateTab(2),
      ),
      _KpiData(
        title: 'Custom Packages',
        value: '$pkgCount ${pkgCount == 1 ? 'Bundle' : 'Bundles'}',
        subtitle: 'Hidden Item Price Packages',
        icon: Icons.inventory_2_rounded,
        color: const Color(0xFFC4161C),
        bgTint: const Color(0xFFFEF2F2),
        onTap: () => widget.onNavigateTab(3),
      ),
      _KpiData(
        title: 'Supplier Payables Due',
        value: _fmtMoney(store.totalSupplierPayablePending),
        subtitle:
            'Customer Credit: ${_fmtMoney(store.totalCustomerCreditPending)}',
        icon: Icons.account_balance_wallet_rounded,
        color: const Color(0xFFD97706),
        bgTint: const Color(0xFFFFF7ED),
        onTap: () => widget.onNavigateTab(4),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          icon: Icons.dashboard_customize_rounded,
          title: 'Operations Overview',
        ),
        const SizedBox(height: 12),
        _buildCardGrid(cards),
      ],
    );
  }

  Widget _buildSectionTitle({required IconData icon, required String title}) {
    return Row(
      children: [
        Icon(icon, size: 17, color: const Color(0xFF64748B)),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(child: Divider(color: Color(0xFFE4E4E7), height: 1)),
      ],
    );
  }

  Widget _buildCardGrid(List<_KpiData> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 1100 ? 4 : (w >= 620 ? 2 : 1);
        const spacing = 16.0;
        final itemWidth = (w - (spacing * (cols - 1))) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map(
                (data) =>
                    SizedBox(width: itemWidth, child: _buildKpiCard(data)),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildProfitSummarySection() {
    final revenue = store.totalSalesRevenue;
    final discounts = store.totalDiscountsGiven;
    final grossSales = store.grossSalesBeforeDiscounts;
    final cost = store.totalCostOfGoodsSold;
    final grossProfit = store.grossProfit;
    final totalExp = store.totalExpenses;
    final profit = store.netProfit;
    final margin = store.profitMarginPercent;
    final grossMargin = store.grossMarginPercent;
    final discountPct = grossSales > 0 ? (discounts / grossSales) * 100 : 0.0;
    final isLoss = profit < 0;

    final cards = [
      _KpiData(
        title: 'Net Profit (After Expenses)',
        value: _fmtMoney(profit),
        subtitle:
            '${margin.toStringAsFixed(1)}% net margin · Gross ${_fmtMoney(grossProfit)} − Exp ${_fmtMoney(totalExp)}',
        icon: isLoss ? Icons.trending_down_rounded : Icons.trending_up_rounded,
        color: isLoss ? const Color(0xFFB91C1C) : const Color(0xFF059669),
        bgTint: isLoss ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5),
        onTap: () => widget.onNavigateTab(9),
      ),
      _KpiData(
        title: 'Gross Profit (Sales − Cost)',
        value: _fmtMoney(grossProfit),
        subtitle:
            '${grossMargin.toStringAsFixed(1)}% gross margin · COGS ${_fmtMoney(cost)}',
        icon: Icons.show_chart_rounded,
        color: const Color(0xFF0284C7),
        bgTint: const Color(0xFFF0F9FF),
        onTap: () => widget.onNavigateTab(9),
      ),
      _KpiData(
        title: 'Daily Shop Expenses',
        value: _fmtMoney(totalExp),
        subtitle:
            'Today: ${_fmtMoney(store.todayExpenses)} · Month: ${_fmtMoney(store.thisMonthExpenses)}',
        icon: Icons.account_balance_wallet_rounded,
        color: const Color(0xFFDC2626),
        bgTint: const Color(0xFFFEF2F2),
        onTap: () => widget.onNavigateTab(12),
      ),
      _KpiData(
        title: 'Total Revenue & Discounts',
        value: _fmtMoney(revenue),
        subtitle:
            'Gross ${_fmtMoney(grossSales)} · Disc ${_fmtMoney(discounts)} (${discountPct.toStringAsFixed(1)}%)',
        icon: Icons.point_of_sale_rounded,
        color: const Color(0xFF7C3AED),
        bgTint: const Color(0xFFF5F3FF),
        onTap: () => widget.onNavigateTab(5),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          icon: Icons.account_balance_rounded,
          title: 'Profit & Cost Summary',
        ),
        const SizedBox(height: 12),
        _buildCardGrid(cards),
      ],
    );
  }

  Widget _buildStockValuationSection() {
    final totalRetail = store.inventoryRetailValue;
    final totalCost = store.inventoryCostValue;
    final tileRetail = store.tileStockRetailValue;
    final tileCost = store.tileStockCostValue;
    final otherRetail = store.otherStockRetailValue;
    final otherCost = store.otherStockCostValue;
    final unpricedTiles = store.unpricedTileCount;

    final cards = [
      _KpiData(
        title: 'Total Stock Value (Retail)',
        value: _fmtMoney(totalRetail),
        subtitle:
            'Cost Value: ${_fmtMoney(totalCost)} · ${store.totalStockPieces} pcs (${store.products.length} items)',
        icon: Icons.inventory_rounded,
        color: const Color(0xFF111114),
        bgTint: const Color(0xFFF4F4F5),
        onTap: () => widget.onNavigateTab(2),
      ),
      _KpiData(
        title: 'Tile Stock Value',
        value: _fmtMoney(tileRetail),
        subtitle:
            'Cost: ${_fmtMoney(tileCost)} · ${store.tileStockPieces} pcs (${store.tileProductCount} tiles)'
            '${unpricedTiles > 0 ? ' · $unpricedTiles unpriced' : ''}',
        icon: Icons.grid_on_rounded,
        color: const Color(0xFF0284C7),
        bgTint: const Color(0xFFF0F9FF),
        onTap: () => widget.onNavigateTab(2),
      ),
      _KpiData(
        title: 'Bathware & Hardware Value',
        value: _fmtMoney(otherRetail),
        subtitle:
            'Cost: ${_fmtMoney(otherCost)} · ${store.otherStockPieces} pcs (${store.otherProductCount} items)',
        icon: Icons.bathtub_outlined,
        color: const Color(0xFF0D9488),
        bgTint: const Color(0xFFF0FDFA),
        onTap: () => widget.onNavigateTab(2),
      ),
      _KpiData(
        title: 'Total Stock Cost (Investment)',
        value: _fmtMoney(totalCost),
        subtitle:
            'Tiles: ${_fmtMoney(tileCost)} · Other: ${_fmtMoney(otherCost)}',
        icon: Icons.savings_outlined,
        color: const Color(0xFFC4161C),
        bgTint: const Color(0xFFFEF2F2),
        onTap: () => widget.onNavigateTab(2),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          icon: Icons.warehouse_rounded,
          title: 'Inventory Stock Valuation (Tiles vs. Other)',
        ),
        const SizedBox(height: 12),
        _buildCardGrid(cards),
      ],
    );
  }

  Widget _buildKpiCard(_KpiData data) {
    return Container(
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
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: data.onTap,
            hoverColor: data.bgTint.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          data.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF64748B),
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        data.icon,
                        color: data.color.withValues(alpha: 0.85),
                        size: 18,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    data.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: data.color,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    data.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSalesAnalysisCard() {
    final buckets = _computeSalesBuckets(_selectedRange);
    final totalRevenue = buckets.fold<double>(0, (s, b) => s + b.amount);
    final totalOrders = buckets.fold<int>(0, (s, b) => s + b.count);
    final avgOrder = totalOrders > 0 ? totalRevenue / totalOrders : 0.0;
    final totalCost = buckets.fold<double>(0, (s, b) => s + b.cost);
    final totalDiscount = buckets.fold<double>(0, (s, b) => s + b.discount);
    final totalProfit = totalRevenue - totalCost;
    final periodMargin = totalRevenue > 0
        ? (totalProfit / totalRevenue) * 100
        : 0.0;

    _SalesBucket? peakBucket;
    for (final b in buckets) {
      if (b.amount > 0 &&
          (peakBucket == null || b.amount > peakBucket.amount)) {
        peakBucket = b;
      }
    }

    final selectedBucket =
        (_selectedBarIndex != null &&
            _selectedBarIndex! >= 0 &&
            _selectedBarIndex! < buckets.length)
        ? buckets[_selectedBarIndex!]
        : null;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title + Period Selector
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.analytics_rounded,
                      color: Color(0xFFC4161C),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Sales Analysis',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111114),
                        ),
                      ),
                      Text(
                        _rangeSubtitle(_selectedRange),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              ErpSegmentedControl<SalesRange>(
                selected: _selectedRange,
                options: const [
                  ErpSegmentedOption(value: SalesRange.daily, label: 'Daily'),
                  ErpSegmentedOption(value: SalesRange.weekly, label: 'Weekly'),
                  ErpSegmentedOption(
                    value: SalesRange.monthly,
                    label: 'Monthly',
                  ),
                  ErpSegmentedOption(value: SalesRange.yearly, label: 'Yearly'),
                ],
                onChanged: (value) {
                  setState(() {
                    _selectedRange = value;
                    _selectedBarIndex = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Summary Strip for the selected timeframe
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                _buildMetricChip(
                  label: 'Period Revenue',
                  value: 'Rs. ${totalRevenue.toStringAsFixed(0)}',
                  color: const Color(0xFF475569),
                ),
                _buildMetricChip(
                  label: 'Completed Bills',
                  value: '$totalOrders',
                  color: const Color(0xFF475569),
                ),
                _buildMetricChip(
                  label: 'Avg. Bill Value',
                  value: 'Rs. ${avgOrder.toStringAsFixed(0)}',
                  color: const Color(0xFF111114),
                ),
                _buildMetricChip(
                  label: 'Peak',
                  value: peakBucket == null
                      ? '—'
                      : '${peakBucket.label} (Rs. ${peakBucket.amount.toStringAsFixed(0)})',
                  color: const Color(0xFF475569),
                ),
                _buildMetricChip(
                  label: 'Period Cost',
                  value: 'Rs. ${totalCost.toStringAsFixed(0)}',
                  color: const Color(0xFF475569),
                ),
                _buildMetricChip(
                  label: 'Discounts Given',
                  value: 'Rs. ${totalDiscount.toStringAsFixed(0)}',
                  color: const Color(0xFF475569),
                ),
                _buildMetricChip(
                  label: 'Period Profit',
                  value:
                      '${totalProfit < 0 ? '-' : ''}Rs. ${totalProfit.abs().toStringAsFixed(0)} (${periodMargin.toStringAsFixed(1)}%)',
                  color: totalProfit < 0
                      ? const Color(0xFFB91C1C)
                      : const Color(0xFF475569),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Selected Bar Inspection Pill (if tapped)
          if (selectedBucket != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F4F5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE4E4E7)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.bar_chart_rounded,
                    size: 16,
                    color: Color(0xFF475569),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${selectedBucket.fullLabel}: Rs. ${selectedBucket.amount.toStringAsFixed(0)} (${selectedBucket.count} bills) • Cost Rs. ${selectedBucket.cost.toStringAsFixed(0)} • Discount Rs. ${selectedBucket.discount.toStringAsFixed(0)} • Profit Rs. ${selectedBucket.profit.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Interactive Bar + Trend Line Chart
          SizedBox(
            height: 270,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, chartConstraints) {
                return GestureDetector(
                  onTapDown: (details) {
                    final idx = _hitTestBar(
                      details.localPosition.dx,
                      chartConstraints.maxWidth,
                      buckets.length,
                    );
                    setState(() {
                      _selectedBarIndex = (_selectedBarIndex == idx)
                          ? null
                          : idx;
                    });
                  },
                  child: Stack(
                    children: [
                      CustomPaint(
                        size: Size(
                          chartConstraints.maxWidth,
                          chartConstraints.maxHeight,
                        ),
                        painter: _SalesChartPainter(
                          buckets: buckets,
                          selectedIndex: _selectedBarIndex,
                        ),
                      ),
                      if (totalRevenue == 0)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
                              ),
                            ),
                            child: const Text(
                              'No completed sales in this period yet — POS bills will plot here automatically.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricChip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  int? _hitTestBar(double dx, double totalWidth, int count) {
    if (count == 0) return null;
    const leftPad = 52.0;
    const rightPad = 12.0;
    final plotWidth = totalWidth - leftPad - rightPad;
    if (dx < leftPad || dx > leftPad + plotWidth) return null;
    final slotWidth = plotWidth / count;
    final idx = ((dx - leftPad) / slotWidth).floor();
    if (idx < 0 || idx >= count) return null;
    return idx;
  }

  String _rangeSubtitle(SalesRange range) {
    switch (range) {
      case SalesRange.daily:
        return 'Last 7 days revenue & invoice volume';
      case SalesRange.weekly:
        return 'Last 6 weeks revenue & invoice volume';
      case SalesRange.monthly:
        return 'Last 12 months revenue & invoice volume';
      case SalesRange.yearly:
        return 'Last 5 years revenue & invoice volume';
    }
  }

  List<_SalesBucket> _computeSalesBuckets(SalesRange range) {
    final completed = store.dashboardBills
        .where((b) => b.status == BillStatus.completed)
        .toList();
    final billCosts = {for (final b in completed) b.id: store.billCost(b)};
    final billDiscounts = {
      for (final b in completed) b.id: store.billDiscountGiven(b),
    };
    final now = DateTime.now();

    switch (range) {
      case SalesRange.daily:
        final today = DateTime(now.year, now.month, now.day);
        return List.generate(7, (i) {
          final day = today.subtract(Duration(days: 6 - i));
          final nextDay = day.add(const Duration(days: 1));
          double sum = 0;
          double cost = 0;
          double discount = 0;
          int count = 0;
          for (final b in completed) {
            if (!b.createdAt.isBefore(day) && b.createdAt.isBefore(nextDay)) {
              sum += b.grandTotal;
              cost += billCosts[b.id] ?? 0.0;
              discount += billDiscounts[b.id] ?? 0.0;
              count++;
            }
          }
          final label = '${_shortMonth(day.month)} ${day.day}';
          return _SalesBucket(
            label: label,
            fullLabel: '${_weekdayName(day.weekday)}, $label ${day.year}',
            amount: sum,
            cost: cost,
            discount: discount,
            count: count,
          );
        });

      case SalesRange.weekly:
        final today = DateTime(now.year, now.month, now.day);
        final currentWeekStart = today.subtract(
          Duration(days: today.weekday - 1),
        );
        return List.generate(6, (i) {
          final start = currentWeekStart.subtract(Duration(days: (5 - i) * 7));
          final end = start.add(const Duration(days: 7));
          double sum = 0;
          double cost = 0;
          double discount = 0;
          int count = 0;
          for (final b in completed) {
            if (!b.createdAt.isBefore(start) && b.createdAt.isBefore(end)) {
              sum += b.grandTotal;
              cost += billCosts[b.id] ?? 0.0;
              discount += billDiscounts[b.id] ?? 0.0;
              count++;
            }
          }
          final label = '${_shortMonth(start.month)} ${start.day}';
          return _SalesBucket(
            label: label,
            fullLabel: 'Week of $label',
            amount: sum,
            cost: cost,
            discount: discount,
            count: count,
          );
        });

      case SalesRange.monthly:
        return List.generate(12, (i) {
          final offset = 11 - i;
          final target = DateTime(now.year, now.month - offset, 1);
          final nextMonth = DateTime(target.year, target.month + 1, 1);
          double sum = 0;
          double cost = 0;
          double discount = 0;
          int count = 0;
          for (final b in completed) {
            if (!b.createdAt.isBefore(target) &&
                b.createdAt.isBefore(nextMonth)) {
              sum += b.grandTotal;
              cost += billCosts[b.id] ?? 0.0;
              discount += billDiscounts[b.id] ?? 0.0;
              count++;
            }
          }
          final label = _shortMonth(target.month);
          return _SalesBucket(
            label: label,
            fullLabel: '$label ${target.year}',
            amount: sum,
            cost: cost,
            discount: discount,
            count: count,
          );
        });

      case SalesRange.yearly:
        return List.generate(5, (i) {
          final year = now.year - (4 - i);
          double sum = 0;
          double cost = 0;
          double discount = 0;
          int count = 0;
          for (final b in completed) {
            if (b.createdAt.year == year) {
              sum += b.grandTotal;
              cost += billCosts[b.id] ?? 0.0;
              discount += billDiscounts[b.id] ?? 0.0;
              count++;
            }
          }
          return _SalesBucket(
            label: '$year',
            fullLabel: 'Year $year',
            amount: sum,
            cost: cost,
            discount: discount,
            count: count,
          );
        });
    }
  }

  String _shortMonth(int month) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[(month - 1).clamp(0, 11)];
  }

  String _weekdayName(int weekday) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[(weekday - 1).clamp(0, 6)];
  }

  Widget _buildLiveInsightsColumn() {
    final lowStock = store.lowStockProducts.take(4).toList();
    final recentBills = store.demoDashboardBills;

    return Column(
      children: [
        // Low Stock Watchlist
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE4E4E7)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.025),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Inventory & Low Stock Watchlist',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onNavigateTab(2),
                    child: const Text('Open Stock'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (store.products.isEmpty)
                _buildEmptyHint(
                  icon: Icons.inventory_2_outlined,
                  message: 'No products in inventory yet. Add products in Tiles, Stock & Labels.',
                )
              else if (lowStock.isEmpty)
                _buildEmptyHint(
                  icon: Icons.check_circle_outline_rounded,
                  color: const Color(0xFF16A34A),
                  message:
                      'All ${store.products.length} products are above minimum stock levels.',
                )
              else
                ...lowStock.map((p) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      p.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      'SKU: ${p.sku} • ${p.location}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${store.stockQuantityForDisplay(p.stockQty)} / min ${p.minStockLevel}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Returns & Refunds Summary
        _buildReturnsInsightsCard(),
        const SizedBox(height: 20),

        // Recent Invoices / Transactions
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE4E4E7)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.025),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Recent Invoices',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onNavigateTab(5),
                    child: const Text('View Bills'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (recentBills.isEmpty)
                _buildEmptyHint(
                  icon: Icons.receipt_long_outlined,
                  message: 'No invoices issued yet. Completed POS bills will appear here.',
                )
              else
                ...recentBills.map((bill) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      '${bill.invoiceNo} — Rs. ${bill.grandTotal.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      'Cashier: ${bill.cashierDisplayName}${bill.isCreditBill ? ' • Credit' : ' • Paid'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Text(
                      bill.status.name.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: bill.status == BillStatus.completed
                            ? const Color(0xFF059669)
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReturnsInsightsCard() {
    final returnEntries =
        <({String invoiceNo, ProductReturnRecord? record, SaleBill bill})>[];
    for (final b in store.dashboardBills) {
      if (b.returns.isNotEmpty) {
        for (final r in b.returns) {
          returnEntries.add((invoiceNo: b.invoiceNo, record: r, bill: b));
        }
      } else if (b.status != BillStatus.completed) {
        returnEntries.add((invoiceNo: b.invoiceNo, record: null, bill: b));
      }
    }
    returnEntries.sort((a, b) {
      final dtA = a.record?.returnedAt ?? a.bill.createdAt;
      final dtB = b.record?.returnedAt ?? b.bill.createdAt;
      return dtB.compareTo(dtA);
    });
    final recentReturns = returnEntries.take(4).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Product Returns & Refunds',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111114),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => widget.onNavigateTab(5),
                child: const Text('View Bills'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F8),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text(
                  'Refunded: Rs. ${store.totalReturnedAmount.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFB91C1C),
                  ),
                ),
                Text(
                  '${store.returnedBillsCount} Bill(s) • ${store.totalReturnedItemsCount} pcs returned',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (recentReturns.isEmpty)
            _buildEmptyHint(
              icon: Icons.assignment_return_outlined,
              message: 'No product returns recorded yet.',
            )
          else
            ...recentReturns.map((entry) {
              final rec = entry.record;
              final refundAmt = rec != null
                  ? rec.totalRefund
                  : entry.bill.grandTotal;
              final itemsText = rec != null
                  ? rec.items.map((i) => '${i.name} ×${i.quantity}').join(', ')
                  : '${entry.bill.status.name.toUpperCase()} (${entry.bill.lines.length} line(s))';
              final byText = rec != null
                  ? 'By ${rec.processedBy} • ${rec.reason}'
                  : 'Cashier: ${entry.bill.cashierDisplayName}';

              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  '${entry.invoiceNo} — $itemsText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                subtitle: Text(
                  byText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  '-Rs. ${refundAmt.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildEmptyHint({
    required IconData icon,
    required String message,
    Color color = const Color(0xFF64748B),
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: TextStyle(fontSize: 13, color: color)),
          ),
        ],
      ),
    );
  }

  Widget lineDivider({required Color color, required double thickness}) {
    return Divider(color: color, thickness: thickness, height: thickness);
  }
}

class _SalesBucket {
  final String label;
  final String fullLabel;
  final double amount;
  final double cost;
  final double discount;
  final int count;

  const _SalesBucket({
    required this.label,
    required this.fullLabel,
    required this.amount,
    this.cost = 0.0,
    this.discount = 0.0,
    required this.count,
  });

  double get profit => amount - cost;
}

class _SalesChartPainter extends CustomPainter {
  final List<_SalesBucket> buckets;
  final int? selectedIndex;

  const _SalesChartPainter({
    required this.buckets,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;

    const leftPad = 52.0;
    const rightPad = 12.0;
    const topPad = 14.0;
    const bottomPad = 30.0;

    final plotWidth = size.width - leftPad - rightPad;
    final plotHeight = size.height - topPad - bottomPad;
    if (plotWidth <= 0 || plotHeight <= 0) return;

    final rawMax = buckets.fold<double>(0, (m, b) => math.max(m, b.amount));
    final maxVal = rawMax <= 0 ? 10000.0 : rawMax * 1.15;

    final gridPaint = Paint()
      ..color = const Color(0xFFE4E4E7)
      ..strokeWidth = 1;

    final textStyle = const TextStyle(
      color: Color(0xFF64748B),
      fontSize: 10.5,
      fontWeight: FontWeight.w500,
    );

    // Horizontal grid lines + Y-axis labels
    const steps = 4;
    for (int i = 0; i <= steps; i++) {
      final ratio = i / steps;
      final y = topPad + plotHeight * (1 - ratio);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + plotWidth, y),
        gridPaint,
      );

      final labelVal = maxVal * ratio;
      final formatted = _formatCompact(labelVal);
      final tp = TextPainter(
        text: TextSpan(text: formatted, style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 8, y - tp.height / 2));
    }

    // Bars & Trend Points
    final slotWidth = plotWidth / buckets.length;
    final barWidth = math.min(36.0, slotWidth * 0.52);
    final points = <Offset>[];

    for (int i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final centerX = leftPad + slotWidth * (i + 0.5);
      final barHeight = (b.amount / maxVal).clamp(0.0, 1.0) * plotHeight;
      final topY = topPad + plotHeight - barHeight;
      points.add(Offset(centerX, topY));

      final isSelected = selectedIndex == i;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          centerX - barWidth / 2,
          topY,
          barWidth,
          math.max(barHeight, b.amount > 0 ? 3.0 : 0.0),
        ),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );

      final barPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isSelected
              ? const [Color(0xFFC4161C), Color(0xFF991B1B)]
              : const [Color(0xFF27272A), Color(0xFF52525B)],
        ).createShader(rect.outerRect);

      canvas.drawRRect(rect, barPaint);

      // X-axis label
      final tp = TextPainter(
        text: TextSpan(
          text: b.label,
          style: TextStyle(
            color: isSelected
                ? const Color(0xFFC4161C)
                : const Color(0xFF71717A),
            fontSize: 10.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(centerX - tp.width / 2, topPad + plotHeight + 8));
    }

    // Trend line overlay when there is data
    if (rawMax > 0 && points.length > 1) {
      final linePaint = Paint()
        ..color = const Color(0xFFC4161C)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke;

      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 1; i < points.length; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      canvas.drawPath(path, linePaint);

      final dotFill = Paint()..color = Colors.white;
      final dotStroke = Paint()
        ..color = const Color(0xFFC4161C)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;

      for (final pt in points) {
        canvas.drawCircle(pt, 3.5, dotFill);
        canvas.drawCircle(pt, 3.5, dotStroke);
      }
    }
  }

  String _formatCompact(double val) {
    if (val >= 1000000) return '${(val / 1000000).toStringAsFixed(1)}M';
    if (val >= 1000) return '${(val / 1000).toStringAsFixed(0)}k';
    return val.toStringAsFixed(0);
  }

  @override
  bool shouldRepaint(covariant _SalesChartPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}

class _KpiData {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final Color bgTint;
  final VoidCallback onTap;

  const _KpiData({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.bgTint,
    required this.onTap,
  });
}
