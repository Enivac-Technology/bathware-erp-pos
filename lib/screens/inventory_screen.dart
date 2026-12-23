import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';
import '../services/invoice_settings_service.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/erp_button.dart';
import '../widgets/product_parts_editor.dart';
import 'suppliers_screen.dart';

class InventoryScreen extends StatefulWidget {
  final ErpStore store;

  const InventoryScreen({super.key, required this.store});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String _searchQuery = '';
  bool _onlyLowStock = false;
  ProductCategory? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final inventoryProducts = store.inventoryProducts;
    final lowStockProducts = inventoryProducts
        .where((p) => p.isLowStock)
        .toList();
    final items = inventoryProducts.where((product) {
      if (_onlyLowStock && !product.isLowStock) return false;
      if (_selectedCategory != null &&
          !product.parts.any((p) => p.category == _selectedCategory))
        return false;
      final q = _searchQuery.trim().toLowerCase();
      if (q.isEmpty || product.name.toLowerCase().contains(q)) return true;
      return product.parts.any(
        (p) =>
            p.matchesBarcode(q) ||
            p.displayName.toLowerCase().contains(q) ||
            p.sku.toLowerCase().contains(q) ||
            p.location.toLowerCase().contains(q) ||
            p.boxBarcode.toLowerCase().contains(q),
      );
    }).toList();
    final totalStockValue = store.inventoryRetailValue;
    final totalCostValue = store.inventoryCostValue;

    return Container(
      color: const Color(0xFFF7F7F8),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          // Executive Header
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
                    'Tiles, Stock & Barcode Labels',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111114),
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${inventoryProducts.length} Products • ${lowStockProducts.length} Low Stock • Retail Stock Value: Rs. ${_fmtMoneyNumber(totalStockValue)} • Cost Value: Rs. ${_fmtMoneyNumber(totalCostValue)}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              ErpButton(
                icon: Icons.add_box_rounded,
                label: 'Add Product + Auto Print Labels',
                onPressed: () => _showAddProductDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Total vs. Tiles vs. Other Stock Valuation Cards
          _buildStockValuationStrip(store),
          const SizedBox(height: 16),

          // Low Stock Alert Banner
          if (lowStockProducts.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Low Stock Alert: ${lowStockProducts.length} item(s) have reached minimum stock level (${lowStockProducts.map((e) => e.name).join(", ")}).',
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _onlyLowStock = !_onlyLowStock),
                    child: Text(
                      _onlyLowStock ? 'Show All' : 'Filter Low Stock',
                    ),
                  ),
                ],
              ),
            ),

          // Search & Filter Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 340,
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search Item, Tile Size, SKU or Warehouse Location...',
                      prefixIcon: const Icon(Icons.search_rounded),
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
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                ErpFilterChip(
                  icon: Icons.apps_rounded,
                  label: 'All',
                  selected: _selectedCategory == null && !_onlyLowStock,
                  onSelected: (_) => setState(() {
                    _selectedCategory = null;
                    _onlyLowStock = false;
                  }),
                ),
                ErpFilterChip(
                  icon: Icons.bathtub_outlined,
                  label: 'Bathware',
                  selected: _selectedCategory == ProductCategory.bathware,
                  onSelected: (v) => setState(() {
                    _selectedCategory = v ? ProductCategory.bathware : null;
                  }),
                ),
                ErpFilterChip(
                  icon: Icons.grid_on_rounded,
                  label: 'Tiles',
                  selected: _selectedCategory == ProductCategory.tile,
                  onSelected: (v) => setState(() {
                    _selectedCategory = v ? ProductCategory.tile : null;
                  }),
                ),
                ErpFilterChip(
                  icon: Icons.handyman_outlined,
                  label: 'Hardware',
                  selected: _selectedCategory == ProductCategory.hardware,
                  onSelected: (v) => setState(() {
                    _selectedCategory = v ? ProductCategory.hardware : null;
                  }),
                ),
                ErpFilterChip(
                  icon: Icons.notification_important_outlined,
                  label: 'Low Stock',
                  badgeText: '${lowStockProducts.length}',
                  accentColor: lowStockProducts.isNotEmpty
                      ? const Color(0xFFD97706)
                      : null,
                  selected: _onlyLowStock,
                  onSelected: (v) => setState(() => _onlyLowStock = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Product List
          if (items.isEmpty)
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
                      Icons.inventory_2_outlined,
                      size: 48,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No matching products found',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Add a new product or clear your search/category filters.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            )
          else
            ...items.map(
              (item) => item.hasParts
                  ? _buildMultipartProductCard(context, item)
                  : _buildProductCard(context, item.parts.single),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteProduct(
    BuildContext context,
    InventoryProductGroup product,
  ) async {
    if (widget.store.currentRole != UserRole.admin) return;
    final ids = product.parts.map((p) => p.id).toSet();
    final linkedPackages = widget.store.packages
        .where((p) => p.items.any((entry) => ids.contains(entry.productId)))
        .toList();
    final details =
        '${product.name} (${product.sku})\n'
        '${product.parts.length} item(s), ${product.parts.fold<int>(0, (sum, p) => sum + p.stockQty)} pieces in stock.'
        '${product.hasParts ? '\nAll separate parts of this product will be deleted.' : ''}'
        '${linkedPackages.isNotEmpty ? '\n${linkedPackages.length} linked complete product/package(s) will also be removed: ${linkedPackages.map((p) => p.name).join(', ')}.' : ''}';
    final first = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
        title: const Text('Warning: Delete product?'),
        content: SingleChildScrollView(
          child: Text(
            '$details\n\nThis removes the product and its stock from inventory. Past bills will remain.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (first != true || !context.mounted) return;
    final second = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_forever, color: Color(0xFFDC2626)),
        title: const Text('Final warning: Permanent deletion'),
        content: SingleChildScrollView(
          child: Text(
            '$details\n\nThis action cannot be undone. Are you sure you want to permanently delete this product?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Product'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Permanently Delete'),
          ),
        ],
      ),
    );
    if (second != true || !context.mounted) return;
    final error = await widget.store.deleteInventoryProduct(ids);
    if (!context.mounted) return;
    if (error == null) setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? 'Deleted "${product.name}" from inventory.'),
      ),
    );
  }

  Future<void> _showMultipartProductDetails(
    BuildContext context,
    InventoryProductGroup product,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(product.name),
        content: SizedBox(
          width: 1000,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Code: ${product.sku}'),
                if (product.hasDiscount)
                  Text(
                    product.discountSummary,
                    style: const TextStyle(
                      color: Color(0xFFDB2777),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  'Complete product: Rs. ${product.effectiveSellingPrice.toStringAsFixed(0)}',
                ),
                Text(
                  'Available: ${product.availableProducts} complete products',
                ),
                const SizedBox(height: 16),
                for (final part in product.parts) ...[
                  Text(
                    '${part.component}: ${product.quantityPerProduct(part)} per product',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  _buildProductCard(context, part),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (widget.store.currentRole == UserRole.admin)
            ErpButton(
              label: 'Delete Product',
              icon: Icons.delete_outline,
              variant: ErpButtonVariant.danger,
              onPressed: () {
                Navigator.pop(ctx);
                _confirmDeleteProduct(context, product);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildMultipartProductCard(
    BuildContext context,
    InventoryProductGroup product,
  ) {
    final first = product.parts.first;
    final color = _categoryColor(first.category);
    return Container(
      key: ValueKey('inventory-product-${product.sku}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: product.isLowStock
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE4E4E7),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showMultipartProductDetails(context, product),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 18,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 340,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          _categoryIcon(first.category),
                          color: color,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${first.category.name.toUpperCase()} • ${product.sku}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              product.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              first.location,
                              style: const TextStyle(
                                color: Color(0xFF009688),
                                fontSize: 13,
                              ),
                            ),
                            if (_resolveSupplierName(first) != null)
                              Text(
                                'Supplier: ${_resolveSupplierName(first)}',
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
                      'Rs. ${product.effectiveSellingPrice.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (product.hasDiscount)
                      Text(
                        product.discountSummary,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDB2777),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      'Stock: ${widget.store.stockQuantityForDisplay(product.availableProducts)} complete products',
                      style: TextStyle(
                        color: product.isLowStock
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF059669),
                      ),
                    ),
                    Text(
                      '${product.parts.length} separate parts',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                ErpButton(
                  label: 'View Details',
                  icon: Icons.info_outline,
                  variant: ErpButtonVariant.outline,
                  compact: true,
                  onPressed: () =>
                      _showMultipartProductDetails(context, product),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(BuildContext context, ProductItem item) {
    final catColor = _categoryColor(item.category);
    final shownQty = widget.store.stockQuantityForDisplay(item.stockQty);
    final shownBoxes = item.itemsPerBox > 1 ? (shownQty ~/ item.itemsPerBox) : shownQty;
    final shownLoose = item.itemsPerBox > 1 ? (shownQty % item.itemsPerBox) : 0;
    final addedDate = widget.store.productAddedDate(item);
    final lastRestocked = widget.store.productLastRestockedDate(item);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: item.isLowStock
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE4E4E7),
        ),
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
          onTap: () => _showProductDetailsDialog(context, item),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 18,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Left: Icon + Name + Category + Location
                SizedBox(
                  width: 340,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          _categoryIcon(item.category),
                          color: catColor,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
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
                                    color: catColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${item.category.name.toUpperCase()} • ${item.sku}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: catColor,
                                    ),
                                  ),
                                ),
                                if (item.isLowStock)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'LOW STOCK',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.displayName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15.5,
                                color: Color(0xFF111114),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 14,
                                  color: Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    item.location,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0D9488),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (item.tileSize != null &&
                                item.tileSize!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Tile: ${item.tileSize} • Batch: ${item.shadeBatch ?? "Standard"}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                            if (_resolveSupplierName(item) != null) ...[
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.local_shipping_outlined,
                                    size: 13,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Supplier: ${_resolveSupplierName(item)!}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Middle: Pricing, Stock & Box Packaging
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.hasDiscount
                              ? '${item.batches.length > 1 ? 'Latest: ' : ''}Rs. ${item.effectiveUnitPrice.toStringAsFixed(0)}'
                              : '${item.batches.length > 1 ? 'Latest: ' : ''}Rs. ${item.unitPrice.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111114),
                          ),
                        ),
                        if (item.hasDiscount) ...[
                          const SizedBox(width: 8),
                          Text(
                            'Rs. ${item.unitPrice.toStringAsFixed(0)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF94A3B8),
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDF2F8),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFFFBCFE8),
                              ),
                            ),
                            child: Text(
                              item.discountSummary,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDB2777),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Stock: $shownQty pcs (Min: ${item.minStockLevel})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: shownQty <= item.minStockLevel
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF059669),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.itemsPerBox > 1
                          ? '${item.itemsPerBox} items/box ($shownBoxes Boxes + $shownLoose Loose)'
                          : 'Single Item Packaging (1/box)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    if (addedDate != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        lastRestocked != null &&
                                _fmtDateOnly(lastRestocked) !=
                                    _fmtDateOnly(addedDate)
                            ? 'Added: ${_fmtDateOnly(addedDate)} • Restocked: ${_fmtDateOnly(lastRestocked)}'
                            : 'Added: ${_fmtDateOnly(addedDate)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),

                // Right: Action Buttons
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ErpButton(
                      variant: ErpButtonVariant.outline,
                      compact: true,
                      icon: Icons.history_rounded,
                      label: 'History',
                      onPressed: () => _showItemHistoryDialog(context, item),
                    ),
                    ErpButton(
                      variant: ErpButtonVariant.secondary,
                      compact: true,
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Add Stock / GRN',
                      onPressed: () =>
                          _showRestockWithSupplierReminderDialog(context, item),
                    ),
                    if (widget.store.currentRole == UserRole.admin)
                      ErpButton(
                        variant: ErpButtonVariant.outline,
                        compact: true,
                        icon: Icons.edit_outlined,
                        label: 'Edit',
                        onPressed: () => _showEditProductDialog(context, item),
                      ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: _buildAvailableBatchPrices(item),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showBatchLabels(
    BuildContext context,
    ProductItem item, {
    String? batchId,
    int initialCount = 3,
  }) async {
    final current =
        widget.store.products.where((p) => p.id == item.id).firstOrNull ?? item;
    await showLabelPrinterDialog(
      context,
      product: current,
      store: widget.store,
      initialBatchId: batchId,
      initialCount: initialCount,
      defaultBoxMode: current.itemsPerBox > 1,
      onLabelsPrinted: (count) =>
          widget.store.recordPrintedLabels(current.id, count),
    );
    if (mounted) setState(() {});
  }

  Widget _buildAvailableBatchPrices(ProductItem item) {
    final batches = item.batches
        .where((batch) => batch.quantity > 0)
        .toList()
        .reversed;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Available Stock Batches',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          if (batches.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('No stock available.'),
            ),
          for (final batch in batches)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 20,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 190,
                    child: Text(
                      batch.label,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 75,
                    child: Text(
                      '${widget.store.stockQuantityForDisplay(batch.quantity)} pcs',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: Text(
                      'Buy: Rs. ${batch.buyingPrice.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: Text(
                      'Sell: Rs. ${batch.sellingPrice.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    batch.location.isEmpty
                        ? 'Location not assigned'
                        : batch.location,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                    ),
                  ),
                  if (item.hasDiscount)
                    Text(
                      'After discount: Rs. ${item.copyWith(unitPrice: batch.sellingPrice).effectiveUnitPrice.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFDB2777),
                      ),
                    ),
                  ErpButton(
                    label: 'Print Batch Labels',
                    icon: Icons.print_outlined,
                    variant: ErpButtonVariant.outline,
                    compact: true,
                    onPressed: () =>
                        _showBatchLabels(context, item, batchId: batch.id),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String? _resolveSupplierName(ProductItem item) {
    if (item.supplierId != null && item.supplierId!.trim().isNotEmpty) {
      final matched = widget.store.suppliers
          .where((s) => s.id == item.supplierId)
          .firstOrNull;
      if (matched != null && matched.name.trim().isNotEmpty) {
        return matched.name.trim();
      }
    }
    final name = item.supplierName?.trim();
    return (name == null || name.isEmpty) ? null : name;
  }

  Future<void> _showProductDetailsDialog(
    BuildContext context,
    ProductItem item,
  ) async {
    final catColor = _categoryColor(item.category);
    final sellingPrice = item.effectiveUnitPrice;
    final profit = sellingPrice - item.costPrice;
    final marginPct = sellingPrice > 0 ? (profit / sellingPrice) * 100 : 0.0;
    final stockValue = widget.store.stockRetailValueForProducts([item]);
    final shownQty = widget.store.stockQuantityForDisplay(item.stockQty);
    final shownBoxes =
        item.itemsPerBox > 1 ? (shownQty ~/ item.itemsPerBox) : shownQty;
    final shownLoose = item.itemsPerBox > 1 ? (shownQty % item.itemsPerBox) : 0;
    final addedDate = widget.store.productAddedDate(item);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: catColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            _categoryIcon(item.category),
                            color: catColor,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: catColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '${item.category.name.toUpperCase()} • ${item.sku}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: catColor,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: item.isLowStock
                                          ? const Color(0xFFFEF2F2)
                                          : const Color(0xFFECFDF5),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.isLowStock
                                          ? 'LOW STOCK'
                                          : 'IN STOCK',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: item.isLowStock
                                            ? const Color(0xFFDC2626)
                                            : const Color(0xFF059669),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item.displayName,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF111114),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Pricing & Valuation Strip
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE4E4E7)),
                      ),
                      child: Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        children: [
                          _detailStat(
                            item.batches.length > 1
                                ? 'Latest Selling Price'
                                : 'Selling Price',
                            item.hasDiscount
                                ? 'Rs. ${item.effectiveUnitPrice.toStringAsFixed(0)} (${item.discountSummary})'
                                : 'Rs. ${item.unitPrice.toStringAsFixed(0)}',
                            const Color(0xFF111114),
                          ),
                          _detailStat(
                            item.batches.length > 1
                                ? 'Latest Buying Price'
                                : 'Cost Price',
                            'Rs. ${item.costPrice.toStringAsFixed(0)}',
                            const Color(0xFF475569),
                          ),
                          _detailStat(
                            item.batches.length > 1
                                ? 'Latest Unit Margin'
                                : 'Unit Margin',
                            'Rs. ${profit.toStringAsFixed(0)} (${marginPct.toStringAsFixed(1)}%)',
                            profit < 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF059669),
                          ),
                          _detailStat(
                            'Total Stock Value',
                            'Rs. ${stockValue.toStringAsFixed(0)}',
                            const Color(0xFFC4161C),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    _buildStockBatches(item),
                    const SizedBox(height: 18),

                    // Detailed Specifications
                    _detailRow('Product ID', item.id),
                    _detailRow('Product / Set Code', item.sku),
                    if (item.component.isNotEmpty)
                      _detailRow('Component', item.component),
                    _detailRow('Warehouse Location', item.location),
                    _detailRow(
                      'Current Stock',
                      '$shownQty pcs (Minimum Alert: ${item.minStockLevel} pcs)',
                    ),
                    _detailRow(
                      'Box Packaging',
                      item.itemsPerBox > 1
                          ? '${item.itemsPerBox} items/box ($shownBoxes Full Boxes + $shownLoose Loose)'
                          : 'Single Item Packaging (1 per box)',
                    ),
                    if (addedDate != null)
                      _detailRow('First Added Date', _fmtDateTime(addedDate)),
                    _detailRow('Box Barcode', item.boxBarcode),
                    _detailRow(
                      'Last Label Sequence',
                      '#${item.lastLabelSequence}',
                    ),
                    _detailRow(
                      'Supplier',
                      _resolveSupplierName(item) ?? 'Not assigned',
                    ),
                    if (item.tileSize != null && item.tileSize!.isNotEmpty)
                      _detailRow('Tile Size', item.tileSize!),
                    if (item.shadeBatch != null && item.shadeBatch!.isNotEmpty)
                      _detailRow('Shade / Batch', item.shadeBatch!),

                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.end,
                      children: [
                        ErpButton(
                          variant: ErpButtonVariant.outline,
                          icon: Icons.history_rounded,
                          label: 'Stock History',
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showItemHistoryDialog(context, item);
                          },
                        ),
                        if (widget.store.currentRole == UserRole.admin)
                          ErpButton(
                            variant: ErpButtonVariant.outline,
                            icon: Icons.edit_outlined,
                            label: 'Edit Details',
                            onPressed: () {
                              Navigator.pop(ctx);
                              _showEditProductDialog(context, item);
                            },
                          ),
                        if (widget.store.currentRole == UserRole.admin &&
                            item.component.isEmpty)
                          ErpButton(
                            label: 'Delete Product',
                            icon: Icons.delete_outline,
                            variant: ErpButtonVariant.danger,
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmDeleteProduct(
                                context,
                                InventoryProductGroup(parts: [item]),
                              );
                            },
                          ),
                        ErpButton(
                          variant: ErpButtonVariant.primary,
                          icon: Icons.add_circle_outline_rounded,
                          label: 'Add Stock / GRN',
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showRestockWithSupplierReminderDialog(
                              context,
                              item,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStockBatches(ProductItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Stock Batches (${item.batches.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Total available: ${item.stockQty} pcs',
          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
        ),
        const SizedBox(height: 10),
        for (final batch in item.batches.reversed)
          Container(
            key: ValueKey('stock-batch-${batch.id}'),
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        batch.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      batch.quantity == 0
                          ? 'OUT OF STOCK'
                          : '${batch.quantity} pcs',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: batch.quantity == 0
                            ? const Color(0xFF64748B)
                            : const Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  children: [
                    _detailStat(
                      'Buying Price / Piece',
                      'Rs. ${batch.buyingPrice.toStringAsFixed(2)}',
                      const Color(0xFF475569),
                    ),
                    _detailStat(
                      'Selling Price / Piece',
                      'Rs. ${batch.sellingPrice.toStringAsFixed(2)}',
                      const Color(0xFF111114),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Location: ${batch.location.isEmpty ? 'Not assigned' : batch.location}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 10),
                ErpButton(
                  label: 'Print Batch Labels',
                  icon: Icons.print_outlined,
                  variant: ErpButtonVariant.outline,
                  compact: true,
                  onPressed: () =>
                      _showBatchLabels(context, item, batchId: batch.id),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _detailStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111114),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _categoryColor(ProductCategory category) {
    switch (category) {
      case ProductCategory.bathware:
        return const Color(0xFFC4161C);
      case ProductCategory.tile:
        return const Color(0xFF0D9488);
      case ProductCategory.hardware:
        return const Color(0xFFD97706);
    }
  }

  IconData _categoryIcon(ProductCategory category) {
    switch (category) {
      case ProductCategory.bathware:
        return Icons.bathtub_outlined;
      case ProductCategory.tile:
        return Icons.grid_on_rounded;
      case ProductCategory.hardware:
        return Icons.handyman_outlined;
    }
  }

  Widget _buildTileSizePickerSection({
    required TextEditingController tileSizeCtrl,
    required TextEditingController shadeBatchCtrl,
    required void Function(VoidCallback) setDialogState,
  }) {
    final current = tileSizeCtrl.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Quick Select Saved Tile Size (or type & save a new size):',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final size in TileSizeCatalog.sizes)
              ChoiceChip(
                label: Text(size, style: const TextStyle(fontSize: 11.5)),
                selected: current.toLowerCase() == size.toLowerCase(),
                visualDensity: VisualDensity.compact,
                onSelected: (_) {
                  setDialogState(() {
                    tileSizeCtrl.text = size;
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: tileSizeCtrl,
                onChanged: (_) => setDialogState(() {}),
                decoration: _modalInputDecoration(
                  label: 'Tile Size (e.g. 60x60 cm / 2x4 ft)',
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined, size: 16),
              label: const Text('Save Size'),
              onPressed: current.isEmpty
                  ? null
                  : () async {
                      final added = await TileSizeCatalog.addSize(current);
                      setDialogState(() {});
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              added
                                  ? 'Saved tile size "$current" for quick selection.'
                                  : 'Tile size "$current" is already in the saved list.',
                            ),
                          ),
                        );
                      }
                    },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: shadeBatchCtrl,
                decoration: _modalInputDecoration(
                  label: 'Tile Shade / Batch No',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  InputDecoration _modalInputDecoration({
    required String label,
    String? hint,
    IconData? prefixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 19) : null,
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

  Future<void> _showEditProductDialog(
    BuildContext context,
    ProductItem item,
  ) async {
    if (widget.store.currentRole != UserRole.admin) return;

    final nameCtrl = TextEditingController(text: item.name);
    final skuCtrl = TextEditingController(text: item.sku);
    final componentCtrl = TextEditingController(text: item.component);
    ProductCategory category = item.category;
    final priceCtrl = TextEditingController(
      text: item.unitPrice.toStringAsFixed(0),
    );
    final costCtrl = TextEditingController(
      text: item.costPrice.toStringAsFixed(0),
    );
    final stockCtrl = TextEditingController(text: '${item.stockQty}');
    final minStockCtrl = TextEditingController(text: '${item.minStockLevel}');
    final locationCtrl = TextEditingController(text: item.location);
    final itemsPerBoxCtrl = TextEditingController(text: '${item.itemsPerBox}');
    final boxBarcodeCtrl = TextEditingController(text: item.boxBarcode);
    final tileSizeCtrl = TextEditingController(text: item.tileSize ?? '');
    final shadeBatchCtrl = TextEditingController(text: item.shadeBatch ?? '');
    CustomerDiscountType discountType = item.discountType;
    final discountCtrl = TextEditingController(
      text: item.discountValue > 0
          ? item.discountValue.toStringAsFixed(
              item.discountValue % 1 == 0 ? 0 : 1,
            )
          : '',
    );
    String? nameError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Modal Header
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 20, 16, 16),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Color(0xFFE4E4E7)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.edit_note_rounded,
                              color: Color(0xFFC4161C),
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Edit Stock & Product Details',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111114),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Updates local storage & syncs products to Firestore (${item.id})',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),

                    // Form Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'PRODUCT DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<ProductCategory>(
                              initialValue: category,
                              decoration: _modalInputDecoration(
                                label: 'Product Category',
                                prefixIcon: Icons.category_outlined,
                              ),
                              items: ProductCategory.values.map((c) {
                                return DropdownMenuItem(
                                  value: c,
                                  child: Text(c.name.toUpperCase()),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setDialogState(() => category = v);
                                }
                              },
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: nameCtrl,
                                    onChanged: (_) {
                                      if (nameError != null) {
                                        setDialogState(() => nameError = null);
                                      }
                                    },
                                    decoration: _modalInputDecoration(
                                      label: 'Product Name *',
                                      prefixIcon: Icons.inventory_2_outlined,
                                    ).copyWith(errorText: nameError),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: skuCtrl,
                                    decoration: _modalInputDecoration(
                                      label: 'Product / Set Code *',
                                      prefixIcon: Icons.qr_code_2_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            TextField(
                              controller: componentCtrl,
                              decoration: _modalInputDecoration(
                                label: 'Component (optional)',
                                hint: 'e.g. Commode, Tank, Seat Cover',
                                prefixIcon: Icons.category_outlined,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Use the same code and different components for parts of a set. Each part has its own price and stock. Use Packages to sell a complete set.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'PRICING & INVENTORY',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: priceCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label: 'Selling Price (Rs.)',
                                      prefixIcon: Icons.sell_outlined,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: costCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label: 'Cost Price (Rs.)',
                                      prefixIcon: Icons.payments_outlined,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child:
                                      DropdownButtonFormField<
                                        CustomerDiscountType
                                      >(
                                        initialValue: discountType,
                                        decoration: _modalInputDecoration(
                                          label: 'Product Discount',
                                          prefixIcon:
                                              Icons.local_offer_outlined,
                                        ),
                                        items: const [
                                          DropdownMenuItem(
                                            value: CustomerDiscountType.none,
                                            child: Text('No Discount'),
                                          ),
                                          DropdownMenuItem(
                                            value:
                                                CustomerDiscountType.percentage,
                                            child: Text('Percentage (%)'),
                                          ),
                                          DropdownMenuItem(
                                            value: CustomerDiscountType.amount,
                                            child: Text('Fixed Amount (Rs.)'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setDialogState(() {
                                            discountType = v;
                                            if (v ==
                                                CustomerDiscountType.none) {
                                              discountCtrl.clear();
                                            }
                                          });
                                        },
                                      ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: discountCtrl,
                                    enabled:
                                        discountType !=
                                        CustomerDiscountType.none,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label:
                                          discountType ==
                                              CustomerDiscountType.percentage
                                          ? 'Discount (%)'
                                          : 'Discount (Rs.)',
                                      prefixIcon: Icons.percent_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: stockCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label: 'Stock Qty (Pcs)',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: itemsPerBoxCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label: 'Items per Box',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: minStockCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label: 'Low Stock Limit',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: locationCtrl,
                                    decoration: _modalInputDecoration(
                                      label: 'Warehouse / Showroom Location',
                                      prefixIcon: Icons.location_on_outlined,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: boxBarcodeCtrl,
                                    decoration: _modalInputDecoration(
                                      label: 'Box Barcode',
                                      prefixIcon: Icons.qr_code_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (category == ProductCategory.tile) ...[
                              const SizedBox(height: 12),
                              _buildTileSizePickerSection(
                                tileSizeCtrl: tileSizeCtrl,
                                shadeBatchCtrl: shadeBatchCtrl,
                                setDialogState: setDialogState,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Modal Footer
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFE4E4E7)),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFC4161C),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(Icons.save_rounded, size: 18),
                            label: const Text('Save Changes'),
                            onPressed: () {
                              if (nameCtrl.text.trim().isEmpty) {
                                setDialogState(
                                  () => nameError = 'Product name is required',
                                );
                                return;
                              }
                              final codeError = widget.store
                                  .validateProductCode(
                                    sku: skuCtrl.text,
                                    component: componentCtrl.text,
                                    productId: item.id,
                                  );
                              if (codeError != null) {
                                setDialogState(() => nameError = codeError);
                                return;
                              }
                              final ok = widget.store.updateProduct(
                                productId: item.id,
                                sku: skuCtrl.text.trim(),
                                component: componentCtrl.text.trim(),
                                name: nameCtrl.text.trim(),
                                category: category,
                                unitPrice:
                                    double.tryParse(priceCtrl.text.trim()) ??
                                    item.unitPrice,
                                costPrice:
                                    double.tryParse(costCtrl.text.trim()) ??
                                    item.costPrice,
                                stockQty:
                                    int.tryParse(stockCtrl.text.trim()) ??
                                    item.stockQty,
                                minStockLevel:
                                    int.tryParse(minStockCtrl.text.trim()) ??
                                    item.minStockLevel,
                                location: locationCtrl.text.trim(),
                                itemsPerBox:
                                    int.tryParse(itemsPerBoxCtrl.text.trim()) ??
                                    item.itemsPerBox,
                                boxBarcode: boxBarcodeCtrl.text.trim(),
                                tileSize: tileSizeCtrl.text.trim(),
                                shadeBatch: shadeBatchCtrl.text.trim(),
                                discountType: discountType,
                                discountValue:
                                    discountType == CustomerDiscountType.none
                                    ? 0.0
                                    : (double.tryParse(
                                            discountCtrl.text.trim(),
                                          ) ??
                                          0.0),
                              );
                              Navigator.pop(ctx);
                              if (ok && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Updated "${nameCtrl.text.trim()}"',
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Requirement 1, 2, 3 & 7: Add Product with Location, Box Capacity, Supplier Reminder & Immediate Sequential Label Printing
  Future<void> _showAddProductDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final componentCtrl = TextEditingController();
    bool hasParts = false;
    final parts = [ProductPartDraft(), ProductPartDraft()];
    final completePriceCtrl = TextEditingController();
    final skuCtrl = TextEditingController(
      text: 'BW-${DateTime.now().second.toString().padLeft(2, '0')}',
    );
    ProductCategory category = ProductCategory.bathware;
    final priceCtrl = TextEditingController(text: '4500');
    final costCtrl = TextEditingController(text: '3200');
    final stockCtrl = TextEditingController(text: '6');
    final minStockCtrl = TextEditingController(text: '3');
    final locationCtrl = TextEditingController(text: 'Rack A1 - Shelf 02');
    final itemsPerBoxCtrl = TextEditingController(text: '3');
    final tileSizeCtrl = TextEditingController();
    final shadeBatchCtrl = TextEditingController();
    CustomerDiscountType discountType = CustomerDiscountType.none;
    final discountCtrl = TextEditingController();

    // Supplier selection (shared for product & optional payment reminder)
    String? selectedSupplierId = widget.store.suppliers.isNotEmpty
        ? widget.store.suppliers.first.id
        : null;
    bool recordSupplierCredit = false;
    final supplierAmountCtrl = TextEditingController();
    final responsibleCtrl = TextEditingController(
      text: widget.store.currentUserName,
    );
    DateTime supplierDueDate = DateTime.now().add(const Duration(days: 14));
    bool printLabelsImmediately = true;
    String? nameError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Modal Header
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 20, 16, 16),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Color(0xFFE4E4E7)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.add_box_rounded,
                              color: Color(0xFFC4161C),
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Add New Product',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111114),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Saved locally in SQLite and synced to Firestore when online',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Form Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'PRODUCT DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<ProductCategory>(
                              initialValue: category,
                              decoration: _modalInputDecoration(
                                label: 'Product Category',
                                prefixIcon: Icons.category_outlined,
                              ),
                              items: ProductCategory.values.map((c) {
                                return DropdownMenuItem(
                                  value: c,
                                  child: Text(c.name.toUpperCase()),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setDialogState(() => category = v);
                                }
                              },
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: nameCtrl,
                                    onChanged: (_) {
                                      if (nameError != null) {
                                        setDialogState(() => nameError = null);
                                      }
                                    },
                                    decoration: _modalInputDecoration(
                                      label: 'Product Name *',
                                      hint: 'e.g. Carrara Floor Tile 60x60',
                                      prefixIcon: Icons.inventory_2_outlined,
                                    ).copyWith(errorText: nameError),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: skuCtrl,
                                    decoration: _modalInputDecoration(
                                      label: 'Product / Set Code *',
                                      prefixIcon: Icons.qr_code_2_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Product has separate parts'),
                              subtitle: const Text(
                                'Set part prices and a selling price for the complete product.',
                              ),
                              value: hasParts,
                              onChanged: (v) => setDialogState(() {
                                hasParts = v;
                                nameError = null;
                              }),
                            ),
                            if (hasParts) ...[
                              TextField(
                                controller: completePriceCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: _modalInputDecoration(
                                  label:
                                      'Complete product selling price (Rs.) *',
                                  prefixIcon: Icons.sell_outlined,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ProductPartsEditor(
                                parts: parts,
                                onChanged: () => setDialogState(() {}),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: minStockCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _modalInputDecoration(
                                  label: 'Low stock limit for each part',
                                ),
                              ),
                              const SizedBox(height: 12),
                            ] else ...[
                              TextField(
                                controller: componentCtrl,
                                decoration: _modalInputDecoration(
                                  label: 'Component (optional)',
                                  hint: 'e.g. Commode, Tank, Seat Cover',
                                  prefixIcon: Icons.category_outlined,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Use the same code and different components for parts of a set. Each part has its own price and stock. Use Packages to sell a complete set.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'PRICING & INVENTORY',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: priceCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _modalInputDecoration(
                                        label: 'Selling Price (Rs.)',
                                        prefixIcon: Icons.sell_outlined,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: costCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _modalInputDecoration(
                                        label: 'Cost Price (Rs.)',
                                        prefixIcon: Icons.payments_outlined,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: stockCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _modalInputDecoration(
                                        label: 'Initial Stock (Pcs)',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: itemsPerBoxCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _modalInputDecoration(
                                        label: 'Items per Box (e.g. 3)',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: minStockCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _modalInputDecoration(
                                        label: 'Low Stock Limit',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child:
                                      DropdownButtonFormField<
                                        CustomerDiscountType
                                      >(
                                        initialValue: discountType,
                                        isExpanded: true,
                                        decoration: _modalInputDecoration(
                                          label: hasParts
                                              ? 'Complete Product Discount'
                                              : 'Product Discount',
                                          prefixIcon:
                                              Icons.local_offer_outlined,
                                        ),
                                        items: const [
                                          DropdownMenuItem(
                                            value: CustomerDiscountType.none,
                                            child: Text('No Discount'),
                                          ),
                                          DropdownMenuItem(
                                            value:
                                                CustomerDiscountType.percentage,
                                            child: Text('Percentage (%)'),
                                          ),
                                          DropdownMenuItem(
                                            value: CustomerDiscountType.amount,
                                            child: Text('Fixed Amount (Rs.)'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setDialogState(() {
                                            discountType = v;
                                            if (v ==
                                                CustomerDiscountType.none) {
                                              discountCtrl.clear();
                                            }
                                          });
                                        },
                                      ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: discountCtrl,
                                    enabled:
                                        discountType !=
                                        CustomerDiscountType.none,
                                    keyboardType: TextInputType.number,
                                    decoration: _modalInputDecoration(
                                      label:
                                          discountType ==
                                              CustomerDiscountType.percentage
                                          ? 'Discount (%)'
                                          : 'Discount (Rs.)',
                                      prefixIcon: Icons.percent_rounded,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: locationCtrl,
                              decoration: _modalInputDecoration(
                                label: 'Warehouse / Showroom Location',
                                prefixIcon: Icons.location_on_outlined,
                              ),
                            ),
                            if (category == ProductCategory.tile) ...[
                              const SizedBox(height: 12),
                              _buildTileSizePickerSection(
                                tileSizeCtrl: tileSizeCtrl,
                                shadeBatchCtrl: shadeBatchCtrl,
                                setDialogState: setDialogState,
                              ),
                            ],
                            const SizedBox(height: 18),

                            // Options Card
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7F7F8),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE4E4E7),
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: Column(
                                  children: [
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Print Sequential & Box Labels After Saving',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      value: printLabelsImmediately,
                                      onChanged: (v) => setDialogState(
                                        () =>
                                            printLabelsImmediately = v ?? true,
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: DropdownButtonFormField<String?>(
                                            isExpanded: true,
                                            value:
                                                widget.store.suppliers.any(
                                                  (s) =>
                                                      s.id ==
                                                      selectedSupplierId,
                                                )
                                                ? selectedSupplierId
                                                : null,
                                            decoration: _modalInputDecoration(
                                              label: 'Supplier (Optional)',
                                            ),
                                            items: [
                                              const DropdownMenuItem<String?>(
                                                value: null,
                                                child: Text('No Supplier'),
                                              ),
                                              ...widget.store.suppliers.map(
                                                (
                                                  s,
                                                ) => DropdownMenuItem<String?>(
                                                  value: s.id,
                                                  child: Text(
                                                    '${s.name} (${s.phone})',
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            onChanged: (v) => setDialogState(
                                              () => selectedSupplierId = v,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        ErpButton(
                                          label: 'New',
                                          icon: Icons.add_rounded,
                                          variant: ErpButtonVariant.secondary,
                                          compact: true,
                                          onPressed: () async {
                                            final created =
                                                await showSupplierFormDialog(
                                                  ctx,
                                                  widget.store,
                                                );
                                            if (created != null) {
                                              setDialogState(
                                                () => selectedSupplierId =
                                                    created.id,
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Add Supplier Payment Reminder',
                                        style: TextStyle(fontSize: 13.5),
                                      ),
                                      value: recordSupplierCredit,
                                      onChanged: (v) => setDialogState(
                                        () => recordSupplierCredit = v,
                                      ),
                                    ),
                                    if (recordSupplierCredit) ...[
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: supplierAmountCtrl,
                                              keyboardType:
                                                  TextInputType.number,
                                              decoration: _modalInputDecoration(
                                                label: 'Amount to Pay (Rs.)',
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: TextField(
                                              controller: responsibleCtrl,
                                              decoration: _modalInputDecoration(
                                                label: 'Responsible Person',
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Modal Footer
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFE4E4E7)),
                        ),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFC4161C),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(Icons.save_rounded, size: 18),
                            label: const Text('Save Product & Generate Labels'),
                            onPressed: () async {
                              if (nameCtrl.text.trim().isEmpty) {
                                setDialogState(
                                  () => nameError = 'Product name is required',
                                );
                                return;
                              }
                              if (hasParts) {
                                final supplier = widget.store.suppliers
                                    .where((s) => s.id == selectedSupplierId)
                                    .firstOrNull;
                                List<ProductItem> createdParts;
                                try {
                                  createdParts = widget.store
                                      .addProductWithParts(
                                        sku: skuCtrl.text,
                                        name: nameCtrl.text,
                                        category: category,
                                        sellingPrice:
                                            double.tryParse(
                                              completePriceCtrl.text.trim(),
                                            ) ??
                                            double.nan,
                                        parts: parts
                                            .map((p) => p.toInput())
                                            .toList(),
                                        discountType: discountType,
                                        discountValue:
                                            discountType ==
                                                CustomerDiscountType.none
                                            ? 0
                                            : (double.tryParse(
                                                    discountCtrl.text.trim(),
                                                  ) ??
                                                  double.nan),
                                        location: locationCtrl.text.trim(),
                                        minStockLevel:
                                            int.tryParse(
                                              minStockCtrl.text.trim(),
                                            ) ??
                                            3,
                                        supplierId: supplier?.id,
                                        supplierName: supplier?.name,
                                        supplierPhone: supplier?.phone,
                                        amountToPaySupplier:
                                            recordSupplierCredit
                                            ? double.tryParse(
                                                supplierAmountCtrl.text.trim(),
                                              )
                                            : null,
                                        supplierDueDate: supplierDueDate,
                                        responsiblePerson: responsibleCtrl.text
                                            .trim(),
                                      );
                                } on ArgumentError catch (error) {
                                  setDialogState(
                                    () => nameError = error.message.toString(),
                                  );
                                  return;
                                }
                                Navigator.pop(ctx);
                                if (printLabelsImmediately) {
                                  for (final part in createdParts) {
                                    if (!context.mounted) break;
                                    await showLabelPrinterDialog(
                                      context,
                                      product: part,
                                      store: widget.store,
                                      initialCount: part.stockQty.clamp(1, 12),
                                      onLabelsPrinted: (count) => widget.store
                                          .recordPrintedLabels(part.id, count),
                                    );
                                  }
                                }
                                return;
                              }
                              final codeError = widget.store
                                  .validateProductCode(
                                    sku: skuCtrl.text,
                                    component: componentCtrl.text,
                                  );
                              if (codeError != null) {
                                setDialogState(() => nameError = codeError);
                                return;
                              }
                              final stockQty =
                                  int.tryParse(stockCtrl.text.trim()) ?? 1;
                              final selectedSupplier = widget.store.suppliers
                                  .where((s) => s.id == selectedSupplierId)
                                  .firstOrNull;
                              final created = widget.store.addProduct(
                                sku: skuCtrl.text.trim(),
                                component: componentCtrl.text.trim(),
                                name: nameCtrl.text.trim(),
                                category: category,
                                unitPrice:
                                    double.tryParse(priceCtrl.text.trim()) ?? 0,
                                costPrice:
                                    double.tryParse(costCtrl.text.trim()) ?? 0,
                                stockQty: stockQty,
                                minStockLevel:
                                    int.tryParse(minStockCtrl.text.trim()) ?? 5,
                                location: locationCtrl.text.trim(),
                                itemsPerBox:
                                    int.tryParse(itemsPerBoxCtrl.text.trim()) ??
                                    1,
                                boxBarcode: 'BOX-${skuCtrl.text.trim()}',
                                tileSize: tileSizeCtrl.text.trim(),
                                shadeBatch: shadeBatchCtrl.text.trim(),
                                discountType: discountType,
                                discountValue:
                                    discountType == CustomerDiscountType.none
                                    ? 0.0
                                    : (double.tryParse(
                                            discountCtrl.text.trim(),
                                          ) ??
                                          0.0),
                                supplierId: selectedSupplier?.id,
                                supplierName: selectedSupplier?.name,
                                supplierPhone: recordSupplierCredit
                                    ? selectedSupplier?.phone
                                    : null,
                                amountToPaySupplier: recordSupplierCredit
                                    ? double.tryParse(
                                        supplierAmountCtrl.text.trim(),
                                      )
                                    : null,
                                supplierDueDate: supplierDueDate,
                                responsiblePerson: responsibleCtrl.text.trim(),
                              );
                              Navigator.pop(ctx);
                              if (printLabelsImmediately) {
                                showLabelPrinterDialog(
                                  context,
                                  product: created,
                                  store: widget.store,
                                  initialCount: stockQty.clamp(1, 12),
                                  onLabelsPrinted: (count) => widget.store
                                      .recordPrintedLabels(created.id, count),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showRestockWithSupplierReminderDialog(
    BuildContext context,
    ProductItem item,
  ) async {
    final qtyCtrl = TextEditingController(text: '${item.itemsPerBox * 2}');
    final locCtrl = TextEditingController(text: item.location);
    final buyingCtrl = TextEditingController(
      text: item.costPrice.toStringAsFixed(2),
    );
    final sellingCtrl = TextEditingController(
      text: item.unitPrice.toStringAsFixed(2),
    );
    String? stockError;
    String? selectedSupplierId =
        item.supplierId ??
        (widget.store.suppliers.isNotEmpty
            ? widget.store.suppliers.first.id
            : null);
    final amountCtrl = TextEditingController();
    final personCtrl = TextEditingController(
      text: widget.store.currentUserName,
    );
    DateTime dueDate = DateTime.now().add(const Duration(days: 14));
    var submitted = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        InputDecoration fieldDecoration({
          required String label,
          IconData? icon,
          Color fillColor = const Color(0xFFF7F7F8),
        }) {
          return InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(
              fontSize: 13,
              color: Color(0xFF475569),
              fontWeight: FontWeight.w500,
            ),
            prefixIcon: icon != null
                ? Icon(icon, size: 18, color: const Color(0xFF64748B))
                : null,
            isDense: true,
            filled: true,
            fillColor: fillColor,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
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
              borderSide: const BorderSide(
                color: Color(0xFFC4161C),
                width: 1.5,
              ),
            ),
          );
        }

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
              contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      color: Color(0xFFC4161C),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Add Stock (GRN)',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111114),
                          ),
                        ),
                        Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF64748B),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Divider(height: 16, color: Color(0xFFE4E4E7)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: qtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: fieldDecoration(
                                label: 'Added Quantity (Pieces)',
                                icon: Icons.add_box_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: locCtrl,
                              decoration: fieldDecoration(
                                label: 'Storage Location',
                                icon: Icons.location_on_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: buyingCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: fieldDecoration(
                                label: 'Buying Price / Piece (Rs.)',
                                icon: Icons.payments_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: sellingCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: fieldDecoration(
                                label: 'Selling Price / Piece (Rs.)',
                                icon: Icons.sell_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Prices apply to this new stock batch. Older stock keeps its own prices.',
                        style: TextStyle(fontSize: 12),
                      ),
                      if (stockError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            stockError!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F7F8),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE4E4E7)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.receipt_long_outlined,
                                  size: 16,
                                  color: Color(0xFFC4161C),
                                ),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Supplier Payment Reminder Details',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String?>(
                                    isExpanded: true,
                                    value:
                                        widget.store.suppliers.any(
                                          (s) => s.id == selectedSupplierId,
                                        )
                                        ? selectedSupplierId
                                        : null,
                                    decoration: fieldDecoration(
                                      label: 'Select Supplier',
                                      icon: Icons.storefront_outlined,
                                      fillColor: Colors.white,
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text('No Supplier Selected'),
                                      ),
                                      ...widget.store.suppliers.map(
                                        (s) => DropdownMenuItem<String?>(
                                          value: s.id,
                                          child: Text(
                                            '${s.name} (${s.phone})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged: (v) => setDialogState(
                                      () => selectedSupplierId = v,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ErpButton(
                                  label: 'New',
                                  icon: Icons.add_rounded,
                                  variant: ErpButtonVariant.secondary,
                                  compact: true,
                                  onPressed: () async {
                                    final created =
                                        await showSupplierFormDialog(
                                          ctx,
                                          widget.store,
                                        );
                                    if (created != null) {
                                      setDialogState(
                                        () => selectedSupplierId = created.id,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: amountCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: fieldDecoration(
                                      label: 'Amount to Pay (Rs.)',
                                      icon: Icons.payments_outlined,
                                      fillColor: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: personCtrl,
                                    decoration: fieldDecoration(
                                      label: 'Responsible Person',
                                      icon: Icons.person_outline_rounded,
                                      fillColor: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE4E4E7),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.event_outlined,
                                        size: 18,
                                        color: Color(0xFFC4161C),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Payment Due Date',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Color(0xFF64748B),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          Text(
                                            dueDate.toString().substring(0, 10),
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF111114),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  ErpButton(
                                    label: 'Select Date',
                                    icon: Icons.edit_calendar_rounded,
                                    variant: ErpButtonVariant.secondary,
                                    compact: true,
                                    onPressed: () async {
                                      final picked = await showDatePicker(
                                        context: ctx,
                                        initialDate: dueDate,
                                        firstDate: DateTime.now(),
                                        lastDate: DateTime.now().add(
                                          const Duration(days: 365),
                                        ),
                                      );
                                      if (picked != null) {
                                        setDialogState(() => dueDate = picked);
                                      }
                                    },
                                  ),
                                ],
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
                  label: 'Update Stock & Save Reminder',
                  icon: Icons.check_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: () async {
                    if (submitted) return;
                    final added = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                    final buy = double.tryParse(buyingCtrl.text.trim());
                    final sell = double.tryParse(sellingCtrl.text.trim());
                    if (added <= 0 ||
                        buy == null ||
                        !buy.isFinite ||
                        buy < 0 ||
                        sell == null ||
                        !sell.isFinite ||
                        sell <= 0) {
                      setDialogState(
                        () => stockError = 'Enter a positive quantity and selling price, and a buying price of zero or more.',
                      );
                      return;
                    }
                    final selectedSupplier = widget.store.suppliers
                        .where((s) => s.id == selectedSupplierId)
                        .firstOrNull;
                    final error = widget.store.restockProduct(
                      productId: item.id,
                      addedPieces: added,
                      buyingPrice: buy,
                      sellingPrice: sell,
                      newLocation: locCtrl.text.trim(),
                      supplierName: selectedSupplier?.name ?? '',
                      supplierPhone: selectedSupplier?.phone ?? '',
                      amountToPaySupplier: double.tryParse(
                        amountCtrl.text.trim(),
                      ),
                      supplierDueDate: dueDate,
                      responsiblePerson: personCtrl.text.trim(),
                    );
                    if (error != null) {
                      setDialogState(() => stockError = error);
                      return;
                    }
                    submitted = true;
                    Navigator.pop(ctx);
                    final received = widget.store.products.firstWhere(
                      (p) => p.id == item.id,
                    );
                    _showBatchLabels(
                      context,
                      received,
                      batchId: received.batches.last.id,
                      initialCount: added.clamp(1, 10),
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

  String _fmtMoneyNumber(double value) {
    final neg = value < 0;
    final raw = value.abs().round().toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final posFromRight = raw.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    return '${neg ? '-' : ''}${buf.toString()}';
  }

  String _fmtDateOnly(DateTime dt) {
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  String _fmtDateTime(DateTime dt) {
    final l = dt.toLocal();
    return '${_fmtDateOnly(l)} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildStockValuationStrip(ErpStore store) {
    final isAdmin = store.currentRole == UserRole.admin;
    final unpricedTiles = store.unpricedTileCount;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final cards = [
          _valuationCard(
            title: 'Total Stock Value',
            retailValue: 'Rs. ${_fmtMoneyNumber(store.inventoryRetailValue)}',
            costSubtitle: isAdmin
                ? 'Cost: Rs. ${_fmtMoneyNumber(store.inventoryCostValue)}'
                : null,
            meta: '${store.totalStockPieces} pcs • ${store.products.length} items',
            icon: Icons.warehouse_rounded,
            accent: const Color(0xFF111114),
            selected: _selectedCategory == null,
            onTap: () => setState(() {
              _selectedCategory = null;
              _onlyLowStock = false;
            }),
          ),
          _valuationCard(
            title: 'Tile Stock Value',
            retailValue: 'Rs. ${_fmtMoneyNumber(store.tileStockRetailValue)}',
            costSubtitle: isAdmin
                ? 'Cost: Rs. ${_fmtMoneyNumber(store.tileStockCostValue)}'
                : null,
            meta:
                '${store.tileStockPieces} tiles • ${store.tileProductCount} items'
                '${unpricedTiles > 0 ? ' • $unpricedTiles unpriced' : ''}',
            icon: Icons.grid_on_rounded,
            accent: const Color(0xFF0284C7),
            selected: _selectedCategory == ProductCategory.tile,
            onTap: () => setState(() {
              _selectedCategory = ProductCategory.tile;
              _onlyLowStock = false;
            }),
          ),
          _valuationCard(
            title: 'Bathware & Hardware Value',
            retailValue: 'Rs. ${_fmtMoneyNumber(store.otherStockRetailValue)}',
            costSubtitle: isAdmin
                ? 'Cost: Rs. ${_fmtMoneyNumber(store.otherStockCostValue)}'
                : null,
            meta:
                '${store.otherStockPieces} pcs • Bathware & Hardware',
            icon: Icons.bathtub_outlined,
            accent: const Color(0xFF0D9488),
            selected:
                _selectedCategory == ProductCategory.bathware ||
                _selectedCategory == ProductCategory.hardware,
            onTap: () => setState(() {
              _selectedCategory = _selectedCategory == ProductCategory.bathware
                  ? ProductCategory.hardware
                  : ProductCategory.bathware;
              _onlyLowStock = false;
            }),
          ),
        ];
        if (wide) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              cards[i],
            ],
          ],
        );
      },
    );
  }

  Widget _valuationCard({
    required String title,
    required String retailValue,
    required String? costSubtitle,
    required String meta,
    required IconData icon,
    required Color accent,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : const Color(0xFFE4E4E7),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: accent, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      retailValue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                    if (costSubtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        costSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ],
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showItemHistoryDialog(
    BuildContext context,
    ProductItem item,
  ) async {
    final store = widget.store;
    final isAdmin = store.currentRole == UserRole.admin;
    final addedDate = store.productAddedDate(item);
    final shownQty = store.stockQuantityForDisplay(item.stockQty);
    final sortedBatches = List<StockBatch>.from(item.batches)
      ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));

    // Collect sales & return activity for this product across visible bills.
    final activityEntries =
        <({DateTime date, String title, String subtitle, String qtyText, Color color})>[];
    for (final bill in store.dashboardBills) {
      for (final line in bill.lines) {
        if (line.productId != item.id) continue;
        final isCancelled = bill.status == BillStatus.cancelled;
        activityEntries.add((
          date: bill.createdAt.toLocal(),
          title:
              '${isCancelled ? 'Cancelled Bill' : 'Sold'} • ${bill.invoiceNo}',
          subtitle:
              '${bill.customerName?.trim().isNotEmpty == true ? bill.customerName! : 'Walk-in Customer'} • By ${bill.cashierDisplayName}',
          qtyText: isCancelled
              ? '${line.quantity} pcs (Reversed)'
              : '-${line.quantity} pcs (Rs. ${line.lineTotal.toStringAsFixed(0)})',
          color: isCancelled
              ? const Color(0xFF64748B)
              : const Color(0xFF0284C7),
        ));
      }
      for (final ret in bill.returns) {
        for (final entry in ret.items) {
          if (entry.productId != item.id) continue;
          activityEntries.add((
            date: ret.returnedAt.toLocal(),
            title: 'Return • ${bill.invoiceNo}',
            subtitle:
                '${entry.isDamaged ? 'Damaged' : 'Restocked'} • ${ret.reason} • By ${ret.processedBy}',
            qtyText:
                '+${entry.quantity} pcs (Refund Rs. ${entry.refundAmount.toStringAsFixed(0)})',
            color: const Color(0xFFD97706),
          ));
        }
      }
    }
    activityEntries.sort((a, b) => b.date.compareTo(a.date));

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700, maxHeight: 680),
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
                  borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Item Stock & Added Date History — ${item.displayName}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${item.category.name.toUpperCase()} • SKU: ${item.sku} • Stock: $shownQty pcs'
                            '${addedDate != null ? ' • First Added: ${_fmtDateOnly(addedDate)}' : ''}',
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

              // Body
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Stock Added / GRN History Section
                      Row(
                        children: [
                          const Icon(
                            Icons.add_box_outlined,
                            size: 18,
                            color: Color(0xFF059669),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Stock Added & Restock Dates (${sortedBatches.length})',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111114),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final batch in sortedBatches)
                        Builder(
                          builder: (_) {
                            final isOpening = batch.id.startsWith('OPEN-');
                            final hasRealDate = batch.receivedAt.year > 1971;
                            final displayDate = hasRealDate
                                ? _fmtDateTime(batch.receivedAt)
                                : (addedDate != null
                                      ? _fmtDateTime(addedDate)
                                      : 'Opening Stock (Before date tracking)');
                            final batchShownRemaining = store
                                .stockQuantityForDisplay(batch.quantity);
                            final batchShownReceived = store
                                .stockQuantityForDisplay(
                                  batch.receivedQuantity,
                                );
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isOpening
                                          ? const Color(0xFFDBEAFE)
                                          : const Color(0xFFDCFCE7),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isOpening ? 'ADDED' : 'RESTOCK / GRN',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: isOpening
                                            ? const Color(0xFF1E40AF)
                                            : const Color(0xFF166534),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          displayDate,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color: Color(0xFF111114),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Added: +$batchShownReceived pcs • Remaining: $batchShownRemaining pcs'
                                          '${batch.location.isNotEmpty ? ' • ${batch.location}' : ''}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: Color(0xFF334155),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Sell: Rs. ${batch.sellingPrice.toStringAsFixed(0)}'
                                          '${isAdmin ? ' • Buy: Rs. ${batch.buyingPrice.toStringAsFixed(0)}' : ''}'
                                          '${batch.supplierName?.trim().isNotEmpty == true ? ' • Supplier: ${batch.supplierName}' : ''}',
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
                            );
                          },
                        ),

                      const SizedBox(height: 16),
                      // Sales & Returns Activity Section
                      Row(
                        children: [
                          const Icon(
                            Icons.receipt_long_outlined,
                            size: 18,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Sales & Return Activity (${activityEntries.length})',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111114),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (activityEntries.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: const Text(
                            'No sales or return records for this item yet.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        )
                      else
                        for (final entry in activityEntries.take(50))
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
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
                                        '${_fmtDateTime(entry.date)} • ${entry.title}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        entry.subtitle,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  entry.qtyText,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                    color: entry.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ),

              // Footer
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Color(0xFFE4E4E7))),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(18),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ErpButton(
                      variant: ErpButtonVariant.secondary,
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Add Stock / GRN',
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showRestockWithSupplierReminderDialog(context, item);
                      },
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
