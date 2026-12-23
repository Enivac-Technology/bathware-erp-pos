import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/erp_button.dart';

class PackagesScreen extends StatefulWidget {
  final ErpStore store;
  final VoidCallback onGoToPos;

  const PackagesScreen({
    super.key,
    required this.store,
    required this.onGoToPos,
  });

  @override
  State<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends State<PackagesScreen> {
  String _searchQuery = '';
  String _stockFilter = 'all'; // 'all', 'ready', 'shortage'
  final ScrollController _packagesScrollController = ScrollController();

  @override
  void dispose() {
    _packagesScrollController.dispose();
    super.dispose();
  }

  List<String> _insufficientItemsFor(CustomPackageBundle pkg) {
    final store = widget.store;
    final issues = <String>[];
    for (final entry in pkg.items) {
      final prodIdx = store.products.indexWhere((p) => p.id == entry.productId);
      final avail = prodIdx != -1 ? store.products[prodIdx].stockQty : 0;
      if (entry.quantity > avail) {
        issues.add(
          '${entry.productName} (needs ${entry.quantity}, stock $avail)',
        );
      }
    }
    return issues;
  }

  double _retailValueFor(CustomPackageBundle pkg) {
    final store = widget.store;
    double sum = 0.0;
    for (final entry in pkg.items) {
      final prodIdx = store.products.indexWhere((p) => p.id == entry.productId);
      if (prodIdx != -1) {
        sum += store.products[prodIdx].unitPrice * entry.quantity;
      }
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final allPackages = store.customPackages;

    int readyCount = 0;
    int shortageCount = 0;
    for (final pkg in allPackages) {
      if (_insufficientItemsFor(pkg).isEmpty) {
        readyCount++;
      } else {
        shortageCount++;
      }
    }

    final avgPrice = allPackages.isEmpty
        ? 0.0
        : allPackages.fold<double>(0.0, (s, p) => s + p.effectivePrice) /
              allPackages.length;

    final q = _searchQuery.trim().toLowerCase();
    final filtered = allPackages.where((pkg) {
      final hasIssue = _insufficientItemsFor(pkg).isNotEmpty;
      if (_stockFilter == 'ready' && hasIssue) return false;
      if (_stockFilter == 'shortage' && !hasIssue) return false;

      if (q.isEmpty) return true;
      return pkg.name.toLowerCase().contains(q) ||
          pkg.code.toLowerCase().contains(q) ||
          pkg.description.toLowerCase().contains(q) ||
          pkg.items.any((i) => i.productName.toLowerCase().contains(q));
    }).toList();

    return Container(
      color: const Color(0xFFF7F7F8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Scrollbar(
            controller: _packagesScrollController,
            thumbVisibility: true,
            child: ListView(
              controller: _packagesScrollController,
              padding: const EdgeInsets.all(24),
              children: [
                // Header
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Custom Bathroom Packages',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111114),
                            letterSpacing: -0.4,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Bundle products at a single hidden-item price while stock deducts accurately at checkout.',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    ErpButton(
                      label: 'Create New Package Bundle',
                      icon: Icons.add_box_rounded,
                      variant: ErpButtonVariant.primary,
                      onPressed: () => _showCreatePackageDialog(context),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Summary KPI Strip
                LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final cols = w >= 980 ? 4 : (w >= 540 ? 2 : 1);
                    const spacing = 14.0;
                    final itemWidth = (w - spacing * (cols - 1)) / cols;
                    final stats = [
                      _PkgStat(
                        label: 'Total Bundles',
                        value: '${allPackages.length}',
                        icon: Icons.inventory_2_rounded,
                        color: const Color(0xFFC4161C),
                        bg: const Color(0xFFFEF2F2),
                      ),
                      _PkgStat(
                        label: 'Ready to Sell',
                        value: '$readyCount',
                        icon: Icons.check_circle_rounded,
                        color: const Color(0xFF059669),
                        bg: const Color(0xFFECFDF5),
                      ),
                      _PkgStat(
                        label: 'Stock Shortages',
                        value: '$shortageCount',
                        icon: Icons.warning_amber_rounded,
                        color: shortageCount > 0
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF64748B),
                        bg: shortageCount > 0
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFF4F4F5),
                      ),
                      _PkgStat(
                        label: 'Avg. Bundle Price',
                        value: 'Rs. ${avgPrice.toStringAsFixed(0)}',
                        icon: Icons.sell_rounded,
                        color: const Color(0xFF0D9488),
                        bg: const Color(0xFFF0FDFA),
                      ),
                    ];

                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: stats
                          .map(
                            (s) => SizedBox(
                              width: itemWidth,
                              child: _buildStatCard(s),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 16),

                // Search & Filter Bar
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E4E7)),
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 340,
                        child: TextField(
                          decoration: InputDecoration(
                            hintText:
                                'Search package name, code or included item...',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 20,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFFF7F7F8),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFFE4E4E7),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFFE4E4E7),
                              ),
                            ),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      ),
                      ErpFilterChip(
                        icon: Icons.apps_rounded,
                        label: 'All (${allPackages.length})',
                        selected: _stockFilter == 'all',
                        onSelected: (value) =>
                            setState(() => _stockFilter = 'all'),
                      ),
                      ErpFilterChip(
                        icon: Icons.check_circle_outline_rounded,
                        label: 'Ready ($readyCount)',
                        selected: _stockFilter == 'ready',
                        onSelected: (value) =>
                            setState(() => _stockFilter = 'ready'),
                      ),
                      ErpFilterChip(
                        icon: Icons.warning_amber_rounded,
                        label: 'Stock Issue ($shortageCount)',
                        selected: _stockFilter == 'shortage',
                        onSelected: (value) =>
                            setState(() => _stockFilter = 'shortage'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Packages List / Grid
                if (filtered.isEmpty)
                  _buildEmptyState(context, allPackages.isEmpty)
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 980 ? 2 : 1;
                      const spacing = 16.0;
                      if (columns == 1) {
                        return Column(
                          children: filtered
                              .map(
                                (pkg) => Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: spacing,
                                  ),
                                  child: _buildPackageCard(context, pkg),
                                ),
                              )
                              .toList(),
                        );
                      }

                      final rows = <Widget>[];
                      for (var index = 0; index < filtered.length; index += 2) {
                        rows.add(
                          Padding(
                            padding: const EdgeInsets.only(bottom: spacing),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: _buildPackageCard(
                                      context,
                                      filtered[index],
                                      stretchHeight: true,
                                    ),
                                  ),
                                  const SizedBox(width: spacing),
                                  Expanded(
                                    child: index + 1 < filtered.length
                                        ? _buildPackageCard(
                                            context,
                                            filtered[index + 1],
                                            stretchHeight: true,
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                      return Column(children: rows);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatCard(_PkgStat s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: s.bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(s.icon, color: s.color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  s.value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: s.color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool noPackagesAtAll) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE4E4E7)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.inventory_2_outlined,
                size: 36,
                color: Color(0xFFC4161C),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              noPackagesAtAll
                  ? 'No Custom Packages Yet'
                  : 'No Matching Packages',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111114),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              noPackagesAtAll
                  ? 'Create a bathroom suite bundle with hidden item prices and automatic stock deduction.'
                  : 'Try clearing your search or switching the stock status filter.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            if (noPackagesAtAll) ...[
              const SizedBox(height: 18),
              ErpButton(
                label: 'Create First Package',
                icon: Icons.add_box_rounded,
                variant: ErpButtonVariant.primary,
                onPressed: () => _showCreatePackageDialog(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPackageCard(
    BuildContext context,
    CustomPackageBundle pkg, {
    bool stretchHeight = false,
  }) {
    final insufficientItems = _insufficientItemsFor(pkg);
    final hasStockIssue = insufficientItems.isNotEmpty;
    final retailValue = _retailValueFor(pkg);
    final savings = retailValue - pkg.effectivePrice;
    final totalPieces = pkg.items.fold<int>(0, (s, e) => s + e.quantity);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasStockIssue
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE4E4E7),
          width: hasStockIssue ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header Band
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: hasStockIssue
                  ? const Color(0xFFFFFBFB)
                  : const Color(0xFFF7F7F8),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(15),
              ),
              border: const Border(
                bottom: BorderSide(color: Color(0xFFE4E4E7)),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              pkg.code,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF991B1B),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: hasStockIssue
                                  ? const Color(0xFFFEF2F2)
                                  : const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              hasStockIssue
                                  ? 'STOCK SHORTAGE'
                                  : 'READY TO SELL',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: hasStockIssue
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF059669),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        pkg.name,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111114),
                        ),
                      ),
                      if (pkg.description.trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          pkg.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Price Box
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'BUNDLE TOTAL',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Rs. ${pkg.effectivePrice.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                      if (savings > 0)
                        Text(
                          'Saves Rs. ${savings.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF059669),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Body: Included Items + Alerts + Footer CTA
          if (stretchHeight)
            Expanded(
              child: _buildPackageCardBody(
                context,
                pkg,
                insufficientItems,
                hasStockIssue,
                retailValue,
                totalPieces,
                stretchHeight: true,
              ),
            )
          else
            _buildPackageCardBody(
              context,
              pkg,
              insufficientItems,
              hasStockIssue,
              retailValue,
              totalPieces,
              stretchHeight: false,
            ),
        ],
      ),
    );
  }

  Widget _buildPackageCardBody(
    BuildContext context,
    CustomPackageBundle pkg,
    List<String> insufficientItems,
    bool hasStockIssue,
    double retailValue,
    int totalPieces, {
    required bool stretchHeight,
  }) {
    final store = widget.store;
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              const Text(
                'Included Items (hidden prices on receipt)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF334155),
                ),
              ),
              Text(
                '${pkg.items.length} product(s) • $totalPieces pcs',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: pkg.items.map((entry) {
              final prodIdx = store.products.indexWhere(
                (p) => p.id == entry.productId,
              );
              final avail = prodIdx != -1
                  ? store.products[prodIdx].stockQty
                  : 0;
              final isOver = entry.quantity > avail;
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isOver
                      ? const Color(0xFFFEF2F2)
                      : const Color(0xFFF7F7F8),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isOver
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFE4E4E7),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOver
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_rounded,
                      size: 15,
                      color: isOver
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF0D9488),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOver
                          ? '${entry.productName} × ${entry.quantity} (Stock: $avail)'
                          : '${entry.productName} × ${entry.quantity}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isOver
                            ? const Color(0xFF991B1B)
                            : const Color(0xFF1E293B),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          if (hasStockIssue) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Insufficient Stock: ${insufficientItems.join(' • ')}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (stretchHeight) const Spacer() else const SizedBox(height: 14),
          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFE4E4E7)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  retailValue > 0
                      ? 'Normal Retail Value: Rs. ${retailValue.toStringAsFixed(0)}'
                      : 'Hidden-price package bundle',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (store.currentRole == UserRole.admin)
                IconButton(
                  tooltip: 'Edit Package',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      _showCreatePackageDialog(context, existing: pkg),
                ),
              IconButton(
                tooltip: 'Delete Bundle',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFDC2626),
                ),
                onPressed: () async {
                  final confirmed = await showErpDeleteConfirmDialog(
                    context,
                    title: 'Delete Package Bundle',
                    message:
                        'Are you sure you want to delete "${pkg.name}" (${pkg.code})? This action cannot be undone.',
                  );
                  if (confirmed) {
                    store.deleteCustomPackage(pkg.id);
                  }
                },
              ),
              const SizedBox(width: 4),
              ErpButton(
                label: 'Send to POS Checkout',
                icon: Icons.shopping_cart_checkout_rounded,
                variant: hasStockIssue
                    ? ErpButtonVariant.outline
                    : ErpButtonVariant.primary,
                compact: true,
                onPressed: () {
                  final err = store.addPackageToCart(packageBundle: pkg);
                  if (err != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: const Color(0xFFDC2626),
                        content: Text(err),
                      ),
                    );
                    return;
                  }
                  widget.onGoToPos();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCreatePackageDialog(
    BuildContext context, {
    CustomPackageBundle? existing,
  }) async {
    final store = widget.store;
    final nameCtrl = TextEditingController(
      text: existing?.name ?? 'Rs. 150,000 Modern Bathroom Suite',
    );
    final codeCtrl = TextEditingController(
      text:
          existing?.code ??
          'BATH-PKG-${DateTime.now().second.toString().padLeft(2, '0')}',
    );
    final priceCtrl = TextEditingController(
      text: existing?.packagePrice.toString() ?? '150000',
    );
    final descCtrl = TextEditingController(
      text:
          existing?.description ??
          'Custom package with hidden unit prices and full stock deduction.',
    );
    final Map<ProductItem, int> selectedItems = {};
    for (final entry in existing?.items ?? <PackageItemEntry>[]) {
      final product = store.products
          .where((p) => p.id == entry.productId)
          .firstOrNull;
      if (product != null)
        selectedItems[product] = (selectedItems[product] ?? 0) + entry.quantity;
    }
    String pickerQuery = '';
    String? errorText;

    InputDecoration fieldDec(String label, IconData icon) {
      return InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18, color: const Color(0xFF64748B)),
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
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFC4161C), width: 1.5),
        ),
      );
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final pq = pickerQuery.trim().toLowerCase();
            final visibleProducts = store.products.where((p) {
              if (pq.isEmpty) return true;
              return p.displayName.toLowerCase().contains(pq) ||
                  p.sku.toLowerCase().contains(pq);
            }).toList();

            double retailSum = 0.0;
            int selectedQtySum = 0;
            selectedItems.forEach((p, q) {
              if (q > 0) {
                retailSum += p.unitPrice * q;
                selectedQtySum += q;
              }
            });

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
                      Icons.add_box_rounded,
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
                          existing == null
                              ? 'Create Custom Package Bundle'
                              : 'Edit Custom Package',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111114),
                          ),
                        ),
                        Text(
                          'Combine products under one final price with hidden item rates.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 600,
                height: 500,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (errorText != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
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
                    TextField(
                      controller: nameCtrl,
                      decoration: fieldDec(
                        'Package Name *',
                        Icons.inventory_2_outlined,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: codeCtrl,
                            decoration: fieldDec(
                              'Package Code *',
                              Icons.qr_code_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: fieldDec(
                              'Package Final Total (Rs.) *',
                              Icons.sell_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      decoration: fieldDec(
                        'Description (Optional)',
                        Icons.notes_rounded,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Select Products & Quantities',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        Text(
                          '$selectedQtySum pcs • Retail: Rs. ${retailSum.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFC4161C),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      decoration: fieldDec(
                        'Filter products by name or SKU...',
                        Icons.search_rounded,
                      ),
                      onChanged: (v) => setDialogState(() => pickerQuery = v),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.separated(
                        itemCount: visibleProducts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final prod = visibleProducts[index];
                          final qty = selectedItems[prod] ?? 0;
                          final isOverStock = qty > prod.stockQty;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: qty > 0
                                  ? const Color(0xFFFEF2F2)
                                  : const Color(0xFFF7F7F8),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isOverStock
                                    ? const Color(0xFFFCA5A5)
                                    : (qty > 0
                                          ? const Color(0xFFFECACA)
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
                                      Text(
                                        prod.displayName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'SKU: ${prod.sku} • Stock: ${prod.stockQty} pcs • Rs. ${prod.unitPrice.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                      if (isOverStock)
                                        Text(
                                          'Exceeds available stock (${prod.stockQty} pcs)',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFDC2626),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      key: ValueKey(
                                        'package-picker-remove-${prod.id}',
                                      ),
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 20,
                                      ),
                                      onPressed: qty > 0
                                          ? () => setDialogState(
                                              () =>
                                                  selectedItems[prod] = qty - 1,
                                            )
                                          : null,
                                    ),
                                    SizedBox(
                                      width: 24,
                                      child: Text(
                                        '$qty',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: isOverStock
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF111114),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      key: ValueKey(
                                        'package-picker-add-${prod.id}',
                                      ),
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                        size: 20,
                                      ),
                                      onPressed: () => setDialogState(
                                        () => selectedItems[prod] = qty + 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                ErpButton(
                  label: 'Cancel',
                  variant: ErpButtonVariant.outline,
                  onPressed: () => Navigator.pop(ctx),
                ),
                ErpButton(
                  label: 'Save Package Bundle',
                  icon: Icons.check_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: () {
                    if (nameCtrl.text.trim().isEmpty) {
                      setDialogState(
                        () => errorText = 'Package name is required.',
                      );
                      return;
                    }
                    final entries = <PackageItemEntry>[];
                    selectedItems.forEach((prod, q) {
                      if (q > 0) {
                        entries.add(
                          PackageItemEntry(
                            productId: prod.id,
                            productName: prod.displayName,
                            sku: prod.sku,
                            quantity: q,
                          ),
                        );
                      }
                    });
                    if (entries.isEmpty) {
                      setDialogState(
                        () => errorText = 'Select at least one product to include in the bundle.',
                      );
                      return;
                    }
                    final parsedPrice = double.tryParse(priceCtrl.text.trim());
                    if (parsedPrice == null ||
                        !parsedPrice.isFinite ||
                        parsedPrice <= 0) {
                      setDialogState(
                        () => errorText = 'Enter a valid package selling price.',
                      );
                      return;
                    }
                    if (existing != null) {
                      final error = store.updateCustomPackage(
                        packageId: existing.id,
                        code: codeCtrl.text,
                        name: nameCtrl.text,
                        description: descCtrl.text,
                        packagePrice: parsedPrice,
                        items: entries,
                      );
                      if (error != null) {
                        setDialogState(() => errorText = error);
                        return;
                      }
                      Navigator.pop(ctx);
                      return;
                    }
                    store.addCustomPackage(
                      code: codeCtrl.text.trim(),
                      name: nameCtrl.text.trim(),
                      description: descCtrl.text.trim(),
                      packagePrice: parsedPrice,
                      items: entries,
                    );
                    Navigator.pop(ctx);
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PkgStat {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color bg;

  const _PkgStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.bg,
  });
}
