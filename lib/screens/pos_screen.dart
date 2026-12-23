import 'dart:async';

import 'package:bathware_shop_erp/widgets/erp_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, KeyDownEvent, KeyEvent, HardwareKeyboard;

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/day_end_summary_dialog.dart';

class _QuantityInput extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  const _QuantityInput({
    required this.controller,
    required this.decoration,
    required this.onChanged,
    required this.onSubmitted,
  });

  @override
  State<_QuantityInput> createState() => _QuantityInputState();
}

class _QuantityInputState extends State<_QuantityInput> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      widget.controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.controller.text.length,
      );
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _bumpQty(int delta) {
    final current = int.tryParse(widget.controller.text.trim()) ?? 0;
    final next = (current + delta).clamp(0, 99999);
    widget.controller.text = '$next';
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
    widget.onChanged(widget.controller.text);
  }

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (event.logicalKey == LogicalKeyboardKey.numpadEnter ||
          event.logicalKey == LogicalKeyboardKey.enter) {
        widget.onSubmitted();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
          event.logicalKey == LogicalKeyboardKey.numpadAdd) {
        _bumpQty(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
          event.logicalKey == LogicalKeyboardKey.numpadSubtract) {
        _bumpQty(-1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: TextField(
      controller: widget.controller,
      focusNode: _focus,
      autofocus: true,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      decoration: widget.decoration,
      onChanged: widget.onChanged,
      onEditingComplete: () {},
      onSubmitted: (_) => widget.onSubmitted(),
    ),
  );
}

enum _LineDiscountMode { perUnit, finalUnitPrice, totalLine, percentage }

class PosScreen extends StatefulWidget {
  final ErpStore store;

  const PosScreen({super.key, required this.store});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  String _searchQuery = '';
  String _cashierBillQuery = '';
  ProductCategory? _selectedCategory;
  bool _showBillHistoryTab = false;
  bool _checkoutDialogOpen = false;
  int _highlightedProductIndex = 0;
  bool _keyboardSelectingProduct = false;
  final _barcodeController = TextEditingController();
  final _barcodeFocus = FocusNode();
  Timer? _scanTimer;
  Timer? _editBurstTimer;
  int _scanBurstLength = 0;
  String _hardwareBarcode = '';
  Timer? _hardwareBurstTimer;
  bool _scanDialogOpen = false;

  int _displayStock(int quantity) =>
      widget.store.stockQuantityForDisplay(quantity);
  bool _isDisplayedLowStock(ProductItem product) =>
      _displayStock(product.stockQty) <= product.minStockLevel;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareScan);
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _editBurstTimer?.cancel();
    _hardwareBurstTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_handleHardwareScan);
    _barcodeController.dispose();
    _barcodeFocus.dispose();
    super.dispose();
  }

  List<InventoryProductGroup> _currentFilteredProducts() {
    final q = _searchQuery.trim().toLowerCase();
    return widget.store.inventoryProducts.where((product) {
      final matchesCat =
          _selectedCategory == null ||
          product.parts.any((p) => p.category == _selectedCategory);
      final matchesQuery =
          q.isEmpty ||
          product.name.toLowerCase().contains(q) ||
          product.parts.any(
            (p) =>
                p.matchesBarcode(q) ||
                p.displayName.toLowerCase().contains(q) ||
                p.sku.toLowerCase().contains(q) ||
                p.boxBarcode.toLowerCase().contains(q) ||
                (p.tileSize?.toLowerCase().contains(q) ?? false) ||
                (p.shadeBatch?.toLowerCase().contains(q) ?? false) ||
                p.location.toLowerCase().contains(q),
          );
      return matchesCat && matchesQuery;
    }).toList();
  }

  Future<void> _openCatalogProduct(InventoryProductGroup product) async {
    _barcodeController.clear();
    setState(() {
      _searchQuery = '';
      _highlightedProductIndex = 0;
      _keyboardSelectingProduct = false;
    });
    _scanDialogOpen = true;
    try {
      if (product.hasParts) {
        await _showProductPartsDialog(context, product);
      } else {
        await _showTypeQuantityDialog(context, product.parts.single);
      }
    } finally {
      _scanDialogOpen = false;
      if (mounted) _barcodeFocus.requestFocus();
    }
  }

  Future<void> _submitBarcode(String value) async {
    _scanTimer?.cancel();
    _hardwareBarcode = '';
    _editBurstTimer?.cancel();
    _hardwareBurstTimer?.cancel();
    _scanBurstLength = 0;
    if (value.trim().isEmpty || _scanDialogOpen) return;
    final matches = widget.store.productsMatchingBarcode(value);
    if (matches.isEmpty) {
      final filtered = _currentFilteredProducts();
      if (filtered.isNotEmpty) {
        final safeIdx = _highlightedProductIndex.clamp(0, filtered.length - 1);
        await _openCatalogProduct(filtered[safeIdx]);
        return;
      }
    }
    if (matches.length != 1) {
      final error = matches.isEmpty
          ? 'No product found for barcode "$value".'
          : 'This code matches multiple parts. Scan the specific part label.';
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      _barcodeController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _barcodeController.text.length,
      );
      _barcodeFocus.requestFocus();
      return;
    }
    final product = matches.single;
    final batchId = product.batchIdForBarcode(value);
    final available = product.batches.where(
      (b) =>
          (batchId == null || batchId == b.id) &&
          widget.store.remainingStockForBatch(product, b.id) > 0,
    );
    final batch = available.firstOrNull;
    if (batch == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The scanned stock batch has no available stock.'),
        ),
      );
      _barcodeController.clear();
      setState(() => _searchQuery = '');
      _barcodeFocus.requestFocus();
      return;
    }
    _barcodeController.clear();
    setState(() => _searchQuery = '');
    _scanDialogOpen = true;
    try {
      await _showTypeQuantityDialog(
        context,
        product,
        selectedBatch: batch,
        boxMode: product.isBoxBarcode(value),
      );
    } finally {
      _scanDialogOpen = false;
      if (mounted) _barcodeFocus.requestFocus();
    }
  }

  bool _knownBarcode(String value) {
    final code = value.trim().toLowerCase();
    return code.isNotEmpty &&
        widget.store.products.any(
          (p) =>
              p.matchesBarcode(code) ||
              p.sku.toLowerCase() == code ||
              p.labelCode.toLowerCase() == code ||
              (p.boxBarcode.isNotEmpty && p.boxBarcode.toLowerCase() == code),
        );
  }

  void _barcodeChanged(String value) {
    _scanTimer?.cancel();
    final rapid = _editBurstTimer?.isActive ?? false;
    final appended =
        value.startsWith(_searchQuery) && value.length > _searchQuery.length;
    _scanBurstLength = rapid && appended
        ? _scanBurstLength + value.length - _searchQuery.length
        : (value.length > _searchQuery.length + 1 ? value.length : 1);
    _editBurstTimer?.cancel();
    _editBurstTimer = Timer(
      const Duration(milliseconds: 100),
      () => _scanBurstLength = 0,
    );
    setState(() {
      _searchQuery = value;
      _highlightedProductIndex = 0;
    });
    final isLabel = widget.store.products.any((p) => p.matchesBarcode(value));
    // Complete labels and rapid scanner/paste input add after the final
    // character. Slowly typing a product code remains ordinary search.
    if (_knownBarcode(value) && (isLabel || _scanBurstLength >= 3)) {
      _scanTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted &&
            !_showBillHistoryTab &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            _barcodeController.text == value)
          _submitBarcode(value);
      });
    }
  }

  bool _handleHardwareScan(KeyEvent event) {
    if (!mounted ||
        _showBillHistoryTab ||
        !(ModalRoute.of(context)?.isCurrent ?? true) ||
        event is! KeyDownEvent) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;

    // Fast POS Function-Key & Ctrl shortcuts (work alongside mouse anytime).
    if (key == LogicalKeyboardKey.f2 ||
        (keyboard.isControlPressed && key == LogicalKeyboardKey.keyF)) {
      _barcodeFocus.requestFocus();
      _barcodeController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _barcodeController.text.length,
      );
      return true;
    }
    if (key == LogicalKeyboardKey.f4 && !_scanDialogOpen && !_checkoutDialogOpen) {
      unawaited(_showSelectCustomerDialog(context));
      return true;
    }
    if (key == LogicalKeyboardKey.f6 &&
        widget.store.cartLines.isNotEmpty &&
        !_scanDialogOpen &&
        !_checkoutDialogOpen) {
      unawaited(_showEditBillDiscountDialog(context));
      return true;
    }
    if ((key == LogicalKeyboardKey.f8 ||
            (keyboard.isControlPressed &&
                (key == LogicalKeyboardKey.enter ||
                    key == LogicalKeyboardKey.numpadEnter))) &&
        widget.store.cartLines.isNotEmpty &&
        !_scanDialogOpen &&
        !_checkoutDialogOpen) {
      unawaited(_showCompleteCheckoutDialog(context, isCreditDefault: false));
      return true;
    }
    if (key == LogicalKeyboardKey.f9 &&
        widget.store.cartLines.isNotEmpty &&
        !_scanDialogOpen &&
        !_checkoutDialogOpen) {
      unawaited(_showCompleteCheckoutDialog(context, isCreditDefault: true));
      return true;
    }
    if (key == LogicalKeyboardKey.f10 &&
        !_scanDialogOpen &&
        !_checkoutDialogOpen) {
      unawaited(_showAddPackageWithAddOnsDialog(context));
      return true;
    }

    if (_barcodeFocus.hasFocus) {
      return false;
    }
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return false;
    }
    final terminator =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.tab;
    if (terminator) {
      if (_hardwareBarcode.length < 3 ||
          (!(_hardwareBurstTimer?.isActive ?? false) &&
              !(_scanTimer?.isActive ?? false))) {
        _hardwareBarcode = '';
        return false;
      }
      final code = _hardwareBarcode;
      _hardwareBarcode = '';
      _barcodeController.text = code;
      setState(() => _searchQuery = code);
      _submitBarcode(code);
      return true;
    }
    final character = event.character;
    if (character == null ||
        character.isEmpty ||
        character.codeUnits.any((c) => c < 32))
      return false;
    final rapid = _hardwareBurstTimer?.isActive ?? false;
    _hardwareBarcode = rapid ? '$_hardwareBarcode$character' : character;
    _hardwareBurstTimer?.cancel();
    _hardwareBurstTimer = Timer(const Duration(milliseconds: 100), () {});
    _scanTimer?.cancel();
    final code = _hardwareBarcode;
    if (code.length >= 3 && _knownBarcode(code)) {
      _scanTimer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted ||
            _showBillHistoryTab ||
            !(ModalRoute.of(context)?.isCurrent ?? true))
          return;
        _barcodeController.text = code;
        setState(() => _searchQuery = code);
        _submitBarcode(code);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final filteredProducts = store.inventoryProducts.where((product) {
      final matchesCat =
          _selectedCategory == null ||
          product.parts.any((p) => p.category == _selectedCategory);
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          product.name.toLowerCase().contains(q) ||
          product.parts.any(
            (p) =>
                p.matchesBarcode(q) ||
                p.displayName.toLowerCase().contains(q) ||
                p.sku.toLowerCase().contains(q) ||
                p.boxBarcode.toLowerCase().contains(q) ||
                (p.tileSize?.toLowerCase().contains(q) ?? false) ||
                (p.shadeBatch?.toLowerCase().contains(q) ?? false) ||
                p.location.toLowerCase().contains(q),
          );
      return matchesCat && matchesQuery;
    }).toList();

    return Column(
      children: [
        // Top sub-bar switching between Active POS Checkout and Recent Bills / Returns
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: Colors.white,
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.point_of_sale, size: 18),
                    label: const Text('New POS Bill / Checkout'),
                    selected: !_showBillHistoryTab,
                    onSelected: (_) =>
                        setState(() => _showBillHistoryTab = false),
                  ),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    avatar: const Icon(Icons.assignment_return, size: 18),
                    label: Text(
                      'Bills & Return/Cancel (${store.dashboardBills.length})',
                    ),
                    selected: _showBillHistoryTab,
                    onSelected: (_) =>
                        setState(() => _showBillHistoryTab = true),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.summarize_rounded, size: 18),
                    label: const Text('Day-End Summary'),
                    onPressed: () => showDayEndSummaryDialog(context, store),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('Print Barcode Stickers'),
                    onPressed: () =>
                        _showCashierBarcodeStickerPickerDialog(context),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.inventory_2),
                    label: const Text('Add Custom Package to Bill'),
                    onPressed: () => _showAddPackageWithAddOnsDialog(context),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _showBillHistoryTab
              ? _buildBillHistoryAndReturnView(context)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth > 860;
                    if (isWide) {
                      return Row(
                        children: [
                          Expanded(
                            flex: 6,
                            child: _buildProductCatalogArea(filteredProducts),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(
                            flex: 4,
                            child: _buildCartAndCheckoutArea(context),
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Expanded(
                          flex: 5,
                          child: _buildProductCatalogArea(filteredProducts),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          flex: 5,
                          child: _buildCartAndCheckoutArea(context),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildProductCatalogArea(List<InventoryProductGroup> items) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search & Barcode input + Category filter
          Row(
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    final key = event.logicalKey;
                    if (key == LogicalKeyboardKey.escape &&
                        (_barcodeController.text.isNotEmpty ||
                            _keyboardSelectingProduct)) {
                      _barcodeController.clear();
                      setState(() {
                        _searchQuery = '';
                        _highlightedProductIndex = 0;
                        _keyboardSelectingProduct = false;
                      });
                      return KeyEventResult.handled;
                    }
                    if (key == LogicalKeyboardKey.arrowDown ||
                        (key == LogicalKeyboardKey.arrowRight &&
                            _barcodeController.text.isEmpty)) {
                      if (items.isNotEmpty) {
                        setState(() {
                          _keyboardSelectingProduct = true;
                          _highlightedProductIndex =
                              (_highlightedProductIndex + 1) % items.length;
                        });
                        return KeyEventResult.handled;
                      }
                    }
                    if (key == LogicalKeyboardKey.arrowUp ||
                        (key == LogicalKeyboardKey.arrowLeft &&
                            _barcodeController.text.isEmpty)) {
                      if (items.isNotEmpty) {
                        setState(() {
                          _keyboardSelectingProduct = true;
                          _highlightedProductIndex =
                              (_highlightedProductIndex - 1 + items.length) %
                              items.length;
                        });
                        return KeyEventResult.handled;
                      }
                    }
                    if (key == LogicalKeyboardKey.tab ||
                        key == LogicalKeyboardKey.enter ||
                        key == LogicalKeyboardKey.numpadEnter) {
                      if (_barcodeController.text.trim().isNotEmpty) {
                        _submitBarcode(_barcodeController.text);
                        return KeyEventResult.handled;
                      }
                      if (_keyboardSelectingProduct && items.isNotEmpty) {
                        final safeIdx = _highlightedProductIndex.clamp(
                          0,
                          items.length - 1,
                        );
                        _openCatalogProduct(items[safeIdx]);
                        return KeyEventResult.handled;
                      }
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    key: const ValueKey('pos-barcode-input'),
                    controller: _barcodeController,
                    focusNode: _barcodeFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      hintText:
                          'Scan barcode or type product name + Enter...',
                      helperText:
                          'Keyboard + Mouse: ↑↓ + Enter add item • Esc Clear • F2 Search • F4 Customer • F6 Discount • F8 Cash • F9 Credit • F10 Package',
                      prefixIcon: const Icon(Icons.qr_code_scanner),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: _barcodeChanged,
                    onEditingComplete: () {},
                    onSubmitted: _submitBarcode,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ErpFilterChip(
                  icon: Icons.apps_rounded,
                  label: 'All Items',
                  selected: _selectedCategory == null,
                  onSelected: (_) => setState(() => _selectedCategory = null),
                ),
                const SizedBox(width: 8),
                ...ProductCategory.values.map((cat) {
                  final icon = switch (cat) {
                    ProductCategory.bathware => Icons.bathtub_outlined,
                    ProductCategory.tile => Icons.grid_on_rounded,
                    ProductCategory.hardware => Icons.handyman_outlined,
                  };
                  final label = switch (cat) {
                    ProductCategory.bathware => 'Bathware',
                    ProductCategory.tile => 'Tiles',
                    ProductCategory.hardware => 'Hardware',
                  };
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ErpFilterChip(
                      icon: icon,
                      label: label,
                      selected: _selectedCategory == cat,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 280,
                mainAxisExtent: 220,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final product = items[index];
                final isHighlighted =
                    _keyboardSelectingProduct &&
                    index ==
                        _highlightedProductIndex.clamp(0, items.length - 1);
                if (product.hasParts) {
                  return _buildCompleteProductCard(
                    context,
                    product,
                    highlighted: isHighlighted,
                  );
                }
                final item = product.parts.single;
                return Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: isHighlighted
                          ? const Color(0xFFC4161C)
                          : _isDisplayedLowStock(item)
                          ? Colors.red.shade300
                          : Colors.grey.shade300,
                      width: isHighlighted ? 2.0 : 1.0,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _showTypeQuantityDialog(context, item),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  item.sku,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _isDisplayedLowStock(item)
                                      ? Colors.red.shade100
                                      : Colors.green.shade100,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                  child: Text(
                                    widget.store.shouldHideExactStock
                                        ? (item.stockQty > 0 ? 'In Stock' : 'Out')
                                        : 'Stock: ${_displayStock(item.stockQty)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: _isDisplayedLowStock(item)
                                          ? Colors.red.shade900
                                          : Colors.green.shade900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          if (item.tileSize != null &&
                              item.tileSize!.trim().isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              'Size: ${item.tileSize}'
                              '${item.shadeBatch != null && item.shadeBatch!.trim().isNotEmpty ? ' • ${item.shadeBatch}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ],
                          const Spacer(),
                          Text(
                            item.hasDiscount
                                ? 'Rs. ${item.effectiveUnitPrice.toStringAsFixed(0)}'
                                : 'Rs. ${item.unitPrice.toStringAsFixed(0)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.teal,
                            ),
                          ),
                          if (item.hasDiscount || item.itemsPerBox > 1) ...[
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (item.hasDiscount)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFDF2F8),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFFBCFE8),
                                      ),
                                    ),
                                    child: Text(
                                      item.discountSummary,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFDB2777),
                                      ),
                                    ),
                                  ),
                                  if (item.itemsPerBox > 1)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.orange.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        widget.store.shouldHideExactStock
                                            ? 'Box: ${item.itemsPerBox} pcs'
                                            : 'Box: ${item.itemsPerBox} pcs • ${_displayStock(item.stockQty) ~/ item.itemsPerBox} bx',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.orange.shade900,
                                        ),
                                      ),
                                    ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 6),
                          Builder(
                            builder: (context) {
                              final remaining = widget.store
                                  .remainingStockForProduct(item);
                              return Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                      ),
                                      onPressed: remaining > 0
                                          ? () async {
                                              final batch =
                                                  await _selectStockBatch(
                                                    context,
                                                    item,
                                                  );
                                              if (batch == null ||
                                                  !context.mounted)
                                                return;
                                              final err = widget.store
                                                  .addSingleItemToCart(
                                                    item,
                                                    stockBatchId: batch.id,
                                                  );
                                              if (err != null) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(content: Text(err)),
                                                );
                                              }
                                            }
                                          : null,
                                      child: const Text(
                                        '+1',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                      ),
                                      onPressed: remaining > 0
                                          ? () => _showTypeQuantityDialog(
                                              context,
                                              item,
                                            )
                                          : null,
                                      child: const Text(
                                        'Qty',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                  if (item.itemsPerBox > 1) ...[
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: FilledButton.tonal(
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: remaining > 0
                                            ? () => _showBoxQuantityPickDialog(
                                                context,
                                                item,
                                              )
                                            : null,
                                        child: Text(
                                          'Box(${item.itemsPerBox})',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompleteProductCard(
    BuildContext context,
    InventoryProductGroup product, {
    bool highlighted = false,
  }) {
    final available = widget.store.remainingCompleteProducts(product);
    return Card(
      key: ValueKey('pos-product-${product.sku}'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: highlighted
              ? const Color(0xFFC4161C)
              : available == 0
              ? Colors.red.shade300
              : Colors.grey.shade300,
          width: highlighted ? 2.0 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showProductPartsDialog(context, product),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      product.sku,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFC4161C),
                      ),
                    ),
                  ),
                  Text(
                    widget.store.shouldHideExactStock
                        ? (available > 0 ? 'In Stock' : 'Out')
                        : 'Stock: ${_displayStock(available)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: available == 0 ? Colors.red : Colors.green,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              Text(
                '${product.parts.length} parts • Complete product',
                style: const TextStyle(fontSize: 11),
              ),
              const Spacer(),
              if (product.hasDiscount)
                Text(
                  product.discountSummary,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFFDB2777),
                  ),
                ),
              Text(
                'Rs. ${product.effectiveSellingPrice.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: Colors.teal,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _showProductPartsDialog(context, product),
                  child: const Text(
                    'Choose Product / Parts',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showProductPartsDialog(
    BuildContext context,
    InventoryProductGroup product,
  ) async {
    _scanTimer?.cancel();
    final quantities = {for (final part in product.parts) part.id: '0'};
    final stockBatchIds = <String, String>{};
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void finish(String? result) {
            if (result != null) {
              update(() => error = result);
              return;
            }
            Navigator.pop(ctx);
            setState(() {});
          }

          return AlertDialog(
            title: Text(product.name),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Code: ${product.sku}'),
                    if (product.hasDiscount)
                      Text(
                        product.discountSummary,
                        style: const TextStyle(color: Color(0xFFDB2777)),
                      ),
                    Text(
                      'Complete product: Rs. ${product.effectiveSellingPrice.toStringAsFixed(0)}',
                    ),
                    if (!widget.store.shouldHideExactStock)
                      Text(
                        'Available: ${_displayStock(widget.store.remainingCompleteProducts(product))} complete products',
                      ),
                    const SizedBox(height: 16),
                    const Text(
                      'Choose quantities to sell individual parts:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final part in product.parts)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    part.component.isEmpty
                                        ? part.name
                                        : part.component,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Rs. ${part.effectiveUnitPrice.toStringAsFixed(0)} each • ${_displayStock(widget.store.remainingStockForProduct(part))} available',
                                  ),
                                  Text(
                                    '${product.quantityPerProduct(part)} included per complete product',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  if (part.batches.length > 1)
                                    DropdownButtonFormField<String>(
                                      key: ValueKey('part-stock-${part.id}'),
                                      isExpanded: true,
                                      initialValue: stockBatchIds[part.id],
                                      decoration: const InputDecoration(
                                        labelText: 'Stock batch',
                                        isDense: true,
                                      ),
                                      hint: const Text('Oldest stock first'),
                                      items: [
                                        for (final batch in part.batches)
                                          if (widget.store
                                                  .remainingStockForBatch(
                                                    part,
                                                    batch.id,
                                                  ) >
                                              0)
                                            DropdownMenuItem(
                                              value: batch.id,
                                              child: Text(
                                                widget.store.shouldHideExactStock
                                                    ? '${batch.label} • Rs. ${batch.sellingPrice.toStringAsFixed(2)}'
                                                    : '${batch.label} • Rs. ${batch.sellingPrice.toStringAsFixed(2)} • ${_displayStock(widget.store.remainingStockForBatch(part, batch.id))} pcs',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                      ],
                                      onChanged: (value) => update(() {
                                        if (value != null)
                                          stockBatchIds[part.id] = value;
                                      }),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 100,
                              child: TextFormField(
                                key: ValueKey('part-quantity-${part.id}'),
                                initialValue: '0',
                                autofocus: part.id == product.parts.first.id,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Quantity',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (value) =>
                                    quantities[part.id] = value,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              OutlinedButton(
                onPressed: () {
                  final selected = <ProductItem, int>{};
                  for (final part in product.parts) {
                    final quantity = int.tryParse(quantities[part.id]!.trim());
                    if (quantity == null || quantity < 0) {
                      update(
                        () => error =
                            'Enter valid whole quantities for each part.',
                      );
                      return;
                    }
                    selected[part] = quantity;
                  }
                  finish(
                    widget.store.addSelectedPartsToCart(
                      selected,
                      stockBatchIds: stockBatchIds,
                    ),
                  );
                },
                child: const Text('Add Selected Parts'),
              ),
              FilledButton(
                onPressed: () =>
                    finish(widget.store.addCompleteProductToCart(product)),
                child: const Text('Add Complete Product'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCartAndCheckoutArea(BuildContext context) {
    final store = widget.store;
    return Container(
      color: Colors.grey.shade50,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Customer Bill Cart',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              if (store.cartLines.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.delete_sweep, size: 18),
                  label: const Text('Clear'),
                  onPressed: () async {
                    final confirmed = await showErpDeleteConfirmDialog(
                      context,
                      title: 'Clear Cart',
                      message:
                          'Are you sure you want to remove all ${store.cartLines.length} item(s) from the current cart?',
                      confirmLabel: 'Clear Cart',
                    );
                    if (confirmed) {
                      store.clearCart();
                    }
                  },
                ),
            ],
          ),
          const Divider(),
          // Customer Selection / Quick Add Bar
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: store.selectedCartCustomer == null
                ? Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          icon: const Icon(
                            Icons.person_search_outlined,
                            size: 17,
                          ),
                          label: const Text(
                            'Select Customer',
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () => _showSelectCustomerDialog(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 17,
                        ),
                        label: const Text('New'),
                        onPressed: () => _showQuickAddCustomerDialog(context),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      const Icon(
                        Icons.person_rounded,
                        size: 18,
                        color: Color(0xFFC4161C),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.selectedCartCustomer!.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111114),
                              ),
                            ),
                            Text(
                              '${store.selectedCartCustomer!.phone}${store.selectedCartCustomer!.hasDiscount ? ' • ${store.selectedCartCustomer!.discountSummary}' : ''}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove customer',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 17),
                        onPressed: () => store.selectCartCustomer(null),
                      ),
                    ],
                  ),
          ),
          Expanded(
            child: store.cartLines.isEmpty
                ? const Center(
                    child: Text(
                      'Cart is empty.\nSelect items, Box items (e.g. 1 of 3), or a Custom Bathroom Package.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    itemCount: store.cartLines.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final line = store.cartLines[index];
                      final stockProduct = store.products
                          .where((p) => p.id == line.productId)
                          .firstOrNull;
                      final batchLabel = stockProduct?.batches
                          .where((b) => b.id == line.stockBatchId)
                          .firstOrNull
                          ?.label;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        title: Text(
                          line.name,
                          style: TextStyle(
                            fontWeight: line.isPackageHeader
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: line.isPackageChild
                                ? Colors.grey.shade700
                                : Colors.black87,
                          ),
                        ),
                        subtitle: Text(
                          line.isPackageChild
                              ? 'Qty: ${line.quantity} (Deducted from stock | Price hidden on bill)'
                              : 'SKU: ${line.sku} | Qty: ${line.quantity}${line.isFromBox ? '\n${line.quantity} pcs x Rs. ${line.unitPrice.toStringAsFixed(2)} = Rs. ${line.grossTotal.toStringAsFixed(2)}' : ''}${batchLabel == null ? '' : '\nStock: $batchLabel'}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!line.isPackageChild &&
                                !line.isPackageHeader) ...[
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _showEditCartLineQtyDialog(
                                  context,
                                  index,
                                  line,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFFECACA),
                                    ),
                                  ),
                                  child: Text(
                                    'Qty: ${line.quantity}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF991B1B),
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _showEditLineDiscountDialog(
                                  context,
                                  index,
                                  line,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    color: line.discountAmount > 0
                                        ? const Color(0xFFECFDF5)
                                        : const Color(0xFFF4F4F5),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: line.discountAmount > 0
                                          ? const Color(0xFFA7F3D0)
                                          : const Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  child: Text(
                                    line.discountAmount > 0
                                        ? (line.quantity > 1
                                              ? '-Rs. ${line.discountAmount.toStringAsFixed(0)} (${(line.discountAmount / line.quantity).toStringAsFixed(0)}/pc)'
                                              : '-Rs. ${line.discountAmount.toStringAsFixed(0)}')
                                        : 'Disc',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: line.discountAmount > 0
                                          ? const Color(0xFF059669)
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            Text(
                              line.isPackageChild
                                  ? 'INCLUDED'
                                  : 'Rs. ${line.lineTotal.toStringAsFixed(0)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: line.isPackageChild
                                    ? Colors.teal
                                    : Colors.black,
                              ),
                            ),
                            if (!line.isPackageChild)
                              IconButton(
                                icon: const Icon(
                                  Icons.close,
                                  size: 18,
                                  color: Colors.red,
                                ),
                                onPressed: () => store.removeCartLineAt(index),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const Divider(thickness: 1.5),
          if (store.cartBillDiscountAmount > 0) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Subtotal:',
                  style: TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
                ),
                Text(
                  'Rs. ${store.cartSubtotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: store.cartLines.isEmpty
                    ? null
                    : () => _showEditBillDiscountDialog(context),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.discount_outlined,
                        size: 15,
                        color: Color(0xFF059669),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        store.cartBillDiscountAmount > 0
                            ? 'Bill Discount (Edit · F6)'
                            : '+ Add Bill Discount (F6)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (store.cartBillDiscountAmount > 0)
                Text(
                  '-Rs. ${store.cartBillDiscountAmount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF059669),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              const Text(
                'Final Customer Total:',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              Text(
                'Rs. ${store.cartTotal.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFC4161C),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.credit_score),
                  label: const Text('Credit Bill (F9)'),
                  onPressed: store.cartLines.isEmpty
                      ? null
                      : () => _showCompleteCheckoutDialog(
                          context,
                          isCreditDefault: true,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.check_circle),
                  label: const Text('Cash Checkout (F8)'),
                  onPressed: store.cartLines.isEmpty
                      ? null
                      : () => _showCompleteCheckoutDialog(
                          context,
                          isCreditDefault: false,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Requirement 1: Check-out එකේදී Box එක ඇතුළේ ප්‍රමාණය බලා, පාරිභෝගිකයාට දෙන ගණන (උදා: 3න් 1ක්) ඇතුළත් කිරීම
  Future<void> _showSelectCustomerDialog(BuildContext context) async {
    String query = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtered = widget.store.customers.where((c) {
              final q = query.trim().toLowerCase();
              if (q.isEmpty) return true;
              return c.name.toLowerCase().contains(q) ||
                  c.phone.toLowerCase().contains(q);
            }).toList();

            return AlertDialog(
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Select Customer'),
                  TextButton.icon(
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                    label: const Text('New'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showQuickAddCustomerDialog(context);
                    },
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                height: 360,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search name or phone...',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setDialogState(() => query = v),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No customers found.\nClick "+ New" to create one.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey),
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final c = filtered[i];
                                return ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    radius: 16,
                                    child: Text(
                                      c.name.isNotEmpty
                                          ? c.name[0].toUpperCase()
                                          : 'C',
                                    ),
                                  ),
                                  title: Text(
                                    c.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(c.phone),
                                  trailing: c.hasDiscount
                                      ? Chip(
                                          label: Text(
                                            c.discountSummary,
                                            style: const TextStyle(
                                              fontSize: 11,
                                            ),
                                          ),
                                        )
                                      : null,
                                  onTap: () {
                                    widget.store.selectCartCustomer(c);
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showQuickAddCustomerDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    CustomerDiscountType discountType = CustomerDiscountType.none;
    final discountCtrl = TextEditingController();
    String? nameError;
    String? phoneError;
    String? discountError;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Quick Add Customer'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        autofocus: true,
                        onChanged: (_) {
                          if (nameError != null) {
                            setDialogState(() => nameError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Customer Name *',
                          errorText: nameError,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) {
                          if (phoneError != null) {
                            setDialogState(() => phoneError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Phone Number *',
                          errorText: phoneError,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: addressCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Address (Optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Customer Discount (Optional):',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SegmentedButton<CustomerDiscountType>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: CustomerDiscountType.none,
                            label: Text('None'),
                          ),
                          ButtonSegment(
                            value: CustomerDiscountType.percentage,
                            label: Text('%'),
                          ),
                          ButtonSegment(
                            value: CustomerDiscountType.amount,
                            label: Text('Rs.'),
                          ),
                        ],
                        selected: {discountType},
                        onSelectionChanged: (sel) {
                          setDialogState(() {
                            discountType = sel.first;
                            discountError = null;
                            if (discountType == CustomerDiscountType.none) {
                              discountCtrl.clear();
                            }
                          });
                        },
                      ),
                      if (discountType != CustomerDiscountType.none) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: discountCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) {
                            if (discountError != null) {
                              setDialogState(() => discountError = null);
                            }
                          },
                          decoration: InputDecoration(
                            labelText:
                                discountType == CustomerDiscountType.percentage
                                ? 'Discount Percentage (%)'
                                : 'Discount Amount (Rs.)',
                            errorText: discountError,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final phone = phoneCtrl.text.trim();
                    bool valid = true;

                    if (name.isEmpty) {
                      nameError = 'Name is required';
                      valid = false;
                    }
                    if (phone.isEmpty) {
                      phoneError = 'Phone is required';
                      valid = false;
                    }

                    double discVal = 0;
                    if (discountType != CustomerDiscountType.none) {
                      final parsed = double.tryParse(discountCtrl.text.trim());
                      if (parsed == null || parsed <= 0) {
                        discountError = 'Enter a valid discount';
                        valid = false;
                      } else if (discountType ==
                              CustomerDiscountType.percentage &&
                          parsed > 100) {
                        discountError = 'Max 100%';
                        valid = false;
                      } else {
                        discVal = parsed;
                      }
                    }

                    if (!valid) {
                      setDialogState(() {});
                      return;
                    }

                    final created = widget.store.addCustomer(
                      name: name,
                      phone: phone,
                      address: addressCtrl.text,
                      discountType: discountType,
                      discountValue: discVal,
                    );
                    widget.store.selectCartCustomer(created);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save & Select'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditLineDiscountDialog(
    BuildContext context,
    int index,
    BillLineItem line,
  ) async {
    _LineDiscountMode mode = _LineDiscountMode.finalUnitPrice;
    final initialPerUnitDiscount = line.quantity > 0
        ? (line.discountAmount / line.quantity)
        : 0.0;
    String fmtNum(double v) =>
        v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    final initialFinalUnitPrice =
        (line.unitPrice - initialPerUnitDiscount).clamp(0.0, line.unitPrice);
    final ctrl = TextEditingController(text: fmtNum(initialFinalUnitPrice));
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              final rawVal = double.tryParse(ctrl.text.trim()) ?? 0.0;
              double previewTotalDiscount = 0.0;
              if (rawVal > 0) {
                switch (mode) {
                  case _LineDiscountMode.perUnit:
                    previewTotalDiscount = (rawVal * line.quantity).clamp(
                      0.0,
                      line.grossTotal,
                    );
                    break;
                  case _LineDiscountMode.finalUnitPrice:
                    previewTotalDiscount =
                        ((line.unitPrice - rawVal.clamp(0.0, line.unitPrice)) *
                                line.quantity)
                            .clamp(0.0, line.grossTotal);
                    break;
                  case _LineDiscountMode.totalLine:
                    previewTotalDiscount = rawVal.clamp(0.0, line.grossTotal);
                    break;
                  case _LineDiscountMode.percentage:
                    previewTotalDiscount =
                        (line.grossTotal * (rawVal.clamp(0.0, 100.0) / 100.0))
                            .clamp(0.0, line.grossTotal);
                    break;
                }
              }
              final previewPerUnit = line.quantity > 0
                  ? previewTotalDiscount / line.quantity
                  : 0.0;
              final previewNetUnit = (line.unitPrice - previewPerUnit).clamp(
                0.0,
                line.unitPrice,
              );
              final previewNetLine = (line.grossTotal - previewTotalDiscount)
                  .clamp(0.0, line.grossTotal);

              void submitDiscount() {
                final raw = ctrl.text.trim();
                final val = raw.isEmpty ? 0.0 : double.tryParse(raw);
                if (val == null || val < 0 || !val.isFinite) {
                  setDialogState(() => errorText = 'Enter a valid number');
                  return;
                }
                switch (mode) {
                  case _LineDiscountMode.perUnit:
                    if (val > line.unitPrice) {
                      setDialogState(
                        () => errorText =
                            'Cannot exceed unit price Rs. ${fmtNum(line.unitPrice)}',
                      );
                      return;
                    }
                    widget.store.setCartLinePerUnitDiscount(index, val);
                    break;
                  case _LineDiscountMode.finalUnitPrice:
                    if (val > line.unitPrice) {
                      setDialogState(
                        () => errorText =
                            'Cannot exceed unit price Rs. ${fmtNum(line.unitPrice)}',
                      );
                      return;
                    }
                    widget.store.setCartLinePerUnitDiscount(
                      index,
                      line.unitPrice - val,
                    );
                    break;
                  case _LineDiscountMode.totalLine:
                    if (val > line.grossTotal) {
                      setDialogState(
                        () => errorText =
                            'Cannot exceed Rs. ${line.grossTotal.toStringAsFixed(0)}',
                      );
                      return;
                    }
                    widget.store.setCartLineDiscount(index, val);
                    break;
                  case _LineDiscountMode.percentage:
                    if (val > 100) {
                      setDialogState(() => errorText = 'Max 100%');
                      return;
                    }
                    widget.store.setCartLineDiscount(
                      index,
                      line.grossTotal * (val / 100),
                    );
                    break;
                }
                Navigator.pop(ctx);
              }

              return AlertDialog(
                title: Text('Item Discount — ${line.name}'),
                content: SizedBox(
                  width: 420,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Line Gross: Rs. ${line.grossTotal.toStringAsFixed(0)} (${line.quantity} pcs × Rs. ${line.unitPrice.toStringAsFixed(0)})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<_LineDiscountMode>(
                        initialValue: mode,
                        decoration: const InputDecoration(
                          labelText: 'Discount method',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: _LineDiscountMode.perUnit,
                            child: Text('Per Piece (Rs.)'),
                          ),
                          DropdownMenuItem(
                            value: _LineDiscountMode.finalUnitPrice,
                            child: Text('Final Unit Price (Rs.)'),
                          ),
                          DropdownMenuItem(
                            value: _LineDiscountMode.totalLine,
                            child: Text('Total Line Discount (Rs.)'),
                          ),
                          DropdownMenuItem(
                            value: _LineDiscountMode.percentage,
                            child: Text('Percentage Off (%)'),
                          ),
                        ],
                        onChanged: (selected) {
                          if (selected == null) return;
                          setDialogState(() {
                            mode = selected;
                            errorText = null;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: ctrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: mode == _LineDiscountMode.perUnit
                              ? 'Discount per piece (Rs.) × ${line.quantity} pcs'
                              : mode == _LineDiscountMode.finalUnitPrice
                              ? 'Final price per piece (Rs.)'
                              : mode == _LineDiscountMode.percentage
                              ? 'Discount % (0 - 100)'
                              : 'Total line discount (Rs.)',
                          hintText: mode == _LineDiscountMode.perUnit
                              ? 'e.g. 50 → Rs. ${(50 * line.quantity)} total off'
                              : mode == _LineDiscountMode.finalUnitPrice
                              ? 'e.g. ${fmtNum(line.unitPrice)} → enter the price customer pays'
                              : '0 to clear',
                          errorText: errorText,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          setDialogState(() {
                            if (errorText != null) errorText = null;
                          });
                        },
                        onSubmitted: (_) => submitDiscount(),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Offer: Rs. ${fmtNum(previewPerUnit)} / pc × ${line.quantity} pcs = -Rs. ${previewTotalDiscount.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF059669),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'New Unit Price: Rs. ${fmtNum(previewNetUnit)}  •  Line Total: Rs. ${previewNetLine.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      widget.store.setCartLineDiscount(index, 0);
                      Navigator.pop(ctx);
                    },
                    child: const Text('Clear'),
                  ),
                  FilledButton(
                    onPressed: submitDiscount,
                    child: const Text('Apply'),
                  ),
                ],
              );
            },
          );
        },
      );
  }

  Future<void> _showEditBillDiscountDialog(BuildContext context) async {
    final store = widget.store;
    CustomerDiscountType type =
        store.billDiscountType == CustomerDiscountType.none
        ? CustomerDiscountType.percentage
        : store.billDiscountType;
    final ctrl = TextEditingController(
      text: store.billDiscountValue > 0
          ? store.billDiscountValue.toStringAsFixed(
              store.billDiscountValue % 1 == 0 ? 0 : 1,
            )
          : '',
    );
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Whole Bill Discount'),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bill Subtotal: Rs. ${store.cartSubtotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<CustomerDiscountType>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: CustomerDiscountType.percentage,
                          label: Text('Percentage (%)'),
                        ),
                        ButtonSegment(
                          value: CustomerDiscountType.amount,
                          label: Text('Amount (Rs.)'),
                        ),
                      ],
                      selected: {type},
                      onSelectionChanged: (sel) {
                        setDialogState(() {
                          type = sel.first;
                          errorText = null;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: type == CustomerDiscountType.percentage
                            ? 'Discount % (0 - 100)'
                            : 'Discount Amount (Rs.)',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (errorText != null) {
                          setDialogState(() => errorText = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    store.setBillDiscount(
                      type: CustomerDiscountType.none,
                      value: 0,
                    );
                    Navigator.pop(ctx);
                  },
                  child: const Text('Remove'),
                ),
                FilledButton(
                  onPressed: () {
                    final raw = ctrl.text.trim();
                    final val = raw.isEmpty ? 0.0 : double.tryParse(raw);
                    if (val == null || val < 0) {
                      setDialogState(() => errorText = 'Enter a valid number');
                      return;
                    }
                    if (type == CustomerDiscountType.percentage && val > 100) {
                      setDialogState(() => errorText = 'Max 100%');
                      return;
                    }
                    if (type == CustomerDiscountType.amount &&
                        val > store.cartSubtotal) {
                      setDialogState(
                        () => errorText =
                            'Cannot exceed Rs. ${store.cartSubtotal.toStringAsFixed(0)}',
                      );
                      return;
                    }
                    store.setBillDiscount(type: type, value: val);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Apply Discount'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<StockBatch?> _selectStockBatch(
    BuildContext context,
    ProductItem product,
  ) async {
    _scanTimer?.cancel();
    final current =
        widget.store.products.where((p) => p.id == product.id).firstOrNull ??
        product;
    final batches = current.batches
        .where((b) => widget.store.remainingStockForBatch(current, b.id) > 0)
        .toList();
    final scannedBatchId = current.batchIdForBarcode(_searchQuery);
    if (scannedBatchId != null) {
      final scanned = batches.where((b) => b.id == scannedBatchId).firstOrNull;
      if (scanned == null)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The scanned stock batch has no available stock.'),
          ),
        );
      return scanned;
    }
    if (batches.isEmpty) return null;
    if (batches.length == 1) return batches.single;
    return showDialog<StockBatch>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Select Stock - ${product.displayName}'),
        content: SizedBox(
          width: 480,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Choose the stock batch to add to this bill.'),
              ),
              for (final batch in batches)
                Card(
                  child: ListTile(
                    title: Text(
                      '${batch.label} • Rs. ${batch.sellingPrice.toStringAsFixed(2)} / pc',
                    ),
                    subtitle: Text(
                      widget.store.shouldHideExactStock
                          ? batch.location
                          : '${batch.location}\nAvailable: ${_displayStock(widget.store.remainingStockForBatch(current, batch.id))} pcs',
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.add_shopping_cart),
                    onTap: () => Navigator.pop(ctx, batch),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _showTypeQuantityDialog(
    BuildContext context,
    ProductItem product, {
    StockBatch? selectedBatch,
    bool boxMode = false,
  }) async {
    final batch = selectedBatch ?? await _selectStockBatch(context, product);
    if (batch == null || !context.mounted) return;
    final remaining = widget.store.remainingStockForBatch(product, batch.id);
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No more stock available for "${product.displayName}".',
          ),
        ),
      );
      return;
    }

    final qtyCtrl = TextEditingController(
      text: boxMode ? '${product.itemsPerBox}' : '1',
    );
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        var submitted = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            void submit() {
              if (submitted) return;
              final qty = int.tryParse(qtyCtrl.text.trim());
              if (qty == null || qty <= 0) {
                setDialogState(
                  () => errorText = 'Enter a valid quantity (min 1)',
                );
                return;
              }
              if (qty > remaining) {
                setDialogState(
                  () =>
                      errorText = 'Cannot exceed available stock ($remaining)',
                );
                return;
              }
              final err = boxMode
                  ? widget.store.addBoxSelectionToCart(
                      product: product,
                      givenPiecesFromBox: qty,
                      stockBatchId: batch.id,
                    )
                  : widget.store.addSingleItemToCart(
                      product,
                      quantity: qty,
                      stockBatchId: batch.id,
                    );
              if (err != null) {
                setDialogState(() => errorText = err);
                return;
              }
              submitted = true;
              Navigator.pop(ctx);
              setState(() {});
            }

            return AlertDialog(
              title: Text(
                '${boxMode ? 'Box Quantity' : 'Add Quantity'} — ${product.displayName}',
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.store.shouldHideExactStock
                          ? '${batch.label}\nRs. ${batch.sellingPrice.toStringAsFixed(2)} / pc${boxMode ? '\n1 full box = ${product.itemsPerBox} pcs • Rs. ${(batch.sellingPrice * product.itemsPerBox).toStringAsFixed(2)}' : ''}'
                          : '${batch.label}\nRs. ${batch.sellingPrice.toStringAsFixed(2)} / pc • Available: ${_displayStock(remaining)} pcs${boxMode ? '\n1 full box = ${product.itemsPerBox} pcs • Rs. ${(batch.sellingPrice * product.itemsPerBox).toStringAsFixed(2)}' : ''}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF059669),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _QuantityInput(
                      controller: qtyCtrl,
                      onSubmitted: submit,
                      decoration: InputDecoration(
                        labelText: widget.store.isReducedStockCashier
                            ? 'Quantity (pieces)'
                            : boxMode
                            ? 'Pieces to bill (1 - $remaining)'
                            : 'Quantity (1 - $remaining)',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (errorText != null) {
                          setDialogState(() => errorText = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Add to Bill'),
                  onPressed: submit,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditCartLineQtyDialog(
    BuildContext context,
    int index,
    BillLineItem line,
  ) async {
    final prodIdx = widget.store.products.indexWhere(
      (p) => p.id == line.productId,
    );
    final product = prodIdx != -1 ? widget.store.products[prodIdx] : null;
    final maxAllowed = product == null
        ? 999999
        : line.stockBatchId != null
        ? widget.store.remainingStockForBatch(
            product,
            line.stockBatchId!,
            excludingLine: index,
          )
        : (product.stockQty -
                  (widget.store.cartQtyForProduct(line.productId) -
                      line.quantity))
              .clamp(0, product.stockQty);

    final qtyCtrl = TextEditingController(text: '${line.quantity}');
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            void submit() {
              final qty = int.tryParse(qtyCtrl.text.trim());
              if (qty == null || qty < 0) {
                setDialogState(
                  () => errorText = 'Enter a valid number (0 or more)',
                );
                return;
              }
              final err = widget.store.updateCartLineQuantity(index, qty);
              if (err != null) {
                setDialogState(() => errorText = err);
                return;
              }
              Navigator.pop(ctx);
              setState(() {});
            }

            return AlertDialog(
              title: Text('Update Quantity — ${line.name}'),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (product != null && !widget.store.shouldHideExactStock)
                      Text(
                        'Available stock: ${_displayStock(maxAllowed)} pcs',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _QuantityInput(
                      controller: qtyCtrl,
                      onSubmitted: submit,
                      decoration: InputDecoration(
                        labelText: 'Quantity (0 to remove)',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (errorText != null) {
                          setDialogState(() => errorText = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(onPressed: submit, child: const Text('Update')),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showBoxQuantityPickDialog(
    BuildContext context,
    ProductItem product,
  ) async {
    final batch = await _selectStockBatch(context, product);
    if (batch == null || !context.mounted) return;
    int selectedQty = 1;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Box Checkout — ${product.displayName}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.amber.shade400),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Box Barcode: ${product.boxBarcode}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Items inside 1 Full Box: ${product.itemsPerBox} items/tags',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.deepOrange,
                          ),
                        ),
                        Text(
                          widget.store.shouldHideExactStock
                              ? batch.label
                              : '${batch.label}\nAvailable: ${_displayStock(widget.store.remainingStockForBatch(product, batch.id))} pcs',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Select how many items from the Box to give the customer:',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(product.itemsPerBox, (idx) {
                      final count = idx + 1;
                      return ChoiceChip(
                        label: Text(
                          '$count of ${product.itemsPerBox} (${count == product.itemsPerBox ? "Full Box" : "Partial"})',
                        ),
                        selected: selectedQty == count,
                        onSelected: (_) =>
                            setDialogState(() => selectedQty = count),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Line Amount: Rs. ${(batch.sellingPrice * selectedQty).toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_shopping_cart),
                  label: Text(
                    'Add $selectedQty / ${product.itemsPerBox} from Box',
                  ),
                  onPressed: () {
                    final err = widget.store.addBoxSelectionToCart(
                      product: product,
                      givenPiecesFromBox: selectedQty,
                      stockBatchId: batch.id,
                    );
                    Navigator.pop(ctx);
                    if (err != null && context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(err)));
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Requirement 6: Select a Custom Bathroom Package + Add Extra Items (Add-ons) at Checkout
  Future<void> _showAddPackageWithAddOnsDialog(BuildContext context) async {
    final store = widget.store;
    final customPackages = store.customPackages;
    if (customPackages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No custom packages available yet. Create one in Custom Packages first.',
          ),
        ),
      );
      return;
    }

    CustomPackageBundle selectedPkg = customPackages.first;
    final excludedItems = <String>{};
    final reductionCtrl = TextEditingController(text: '0.00');
    void updateAutomaticReduction() {
      reductionCtrl.text = store
          .packageRemovalReduction(
            selectedPkg,
            selectedPkg.items
                .where((item) => !excludedItems.contains(item.productId))
                .toList(),
          )
          .toStringAsFixed(2);
    }

    final Map<String, int> extraAddOnQtyById = {};

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final priceReduction = double.tryParse(reductionCtrl.text.trim());
            final validReduction =
                priceReduction != null &&
                priceReduction.isFinite &&
                priceReduction >= 0 &&
                priceReduction <= selectedPkg.effectivePrice;
            final adjustedPackageTotal =
                (selectedPkg.effectivePrice -
                        (validReduction ? priceReduction : 0))
                    .clamp(0.0, selectedPkg.effectivePrice);
            final addOnTotal = extraAddOnQtyById.entries.fold<double>(
              0.0,
              (sum, e) {
                final match = store.products
                    .where((p) => p.id == e.key)
                    .firstOrNull;
                return match == null
                    ? sum
                    : sum + (match.effectiveUnitPrice * e.value);
              },
            );
            return AlertDialog(
              title: const Text('Select Custom Package & Extra Add-ons'),
              content: SizedBox(
                width: 620,
                height: 460,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '1. Choose Package Bundle (Customer sees only item list & package total):',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<CustomPackageBundle>(
                        initialValue: selectedPkg,
                        isExpanded: true,
                        items: customPackages.map((pkg) {
                          return DropdownMenuItem(
                            value: pkg,
                            child: Text(
                              '${pkg.name} — Rs. ${pkg.effectivePrice.toStringAsFixed(0)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() {
                              selectedPkg = v;
                              excludedItems.clear();
                              extraAddOnQtyById.clear();
                              reductionCtrl.text = '0.00';
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Included Items in ${selectedPkg.name}:',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ...selectedPkg.items.map((item) {
                              final removed = excludedItems.contains(
                                item.productId,
                              );
                              return Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${item.productName} (Qty: ${item.quantity})${removed ? ' — Removed' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        decoration: removed
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: ValueKey(
                                      'package-item-${item.productId}',
                                    ),
                                    tooltip: removed
                                        ? 'Restore item'
                                        : 'Remove included item',
                                    icon: Icon(
                                      removed
                                          ? Icons.undo
                                          : Icons.remove_circle_outline,
                                    ),
                                    onPressed: () => setDialogState(() {
                                      if (removed) {
                                        excludedItems.remove(item.productId);
                                      } else {
                                        excludedItems.add(item.productId);
                                      }
                                      updateAutomaticReduction();
                                    }),
                                  ),
                                ],
                              );
                            }),
                            TextField(
                              key: const ValueKey('package-price-reduction'),
                              controller: reductionCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: 'Price reduction (Rs.)',
                                helperText: 'Automatically calculated when items are removed. You can edit this amount.',
                                helperMaxLines: 2,
                                errorText: validReduction
                                    ? null
                                    : 'Enter an amount from 0 to ${selectedPkg.effectivePrice.toStringAsFixed(2)}.',
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                            const Text(
                              'Automatic reduction uses the removed items\' selling prices. Extra items are charged separately.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        '2. Optional Extra Items (Add-ons) for this Package:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      ...store.products.map((prod) {
                        final count = extraAddOnQtyById[prod.id] ?? 0;
                        return ListTile(
                          dense: true,
                          title: Text(prod.displayName),
                          subtitle: Text(
                            store.shouldHideExactStock
                                ? 'Rs. ${prod.effectiveUnitPrice.toStringAsFixed(0)}'
                                : 'Rs. ${prod.effectiveUnitPrice.toStringAsFixed(0)} | Stock: ${_displayStock(store.remainingStockForProduct(prod))}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: count > 0
                                    ? () => setDialogState(() {
                                        if (count <= 1) {
                                          extraAddOnQtyById.remove(prod.id);
                                        } else {
                                          extraAddOnQtyById[prod.id] =
                                              count - 1;
                                        }
                                      })
                                    : null,
                              ),
                              Text(
                                '$count',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                key: ValueKey('addon-add-${prod.id}'),
                                onPressed: () => setDialogState(
                                  () => extraAddOnQtyById[prod.id] = count + 1,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const Divider(),
                      // Customer Selection / Quick Add Bar
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE4E4E7)),
                        ),
                        child: store.selectedCartCustomer == null
                            ? Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.person_search_outlined,
                                        size: 17,
                                      ),
                                      label: const Text(
                                        'Select Customer',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onPressed: () async {
                                        await _showSelectCustomerDialog(ctx);
                                        if (ctx.mounted) setDialogState(() {});
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.person_add_alt_1_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('New'),
                                    onPressed: () async {
                                      await _showQuickAddCustomerDialog(ctx);
                                      if (ctx.mounted) setDialogState(() {});
                                    },
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  const Icon(
                                    Icons.person_rounded,
                                    size: 18,
                                    color: Color(0xFFC4161C),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          store.selectedCartCustomer!.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF111114),
                                          ),
                                        ),
                                        Text(
                                          '${store.selectedCartCustomer!.phone}${store.selectedCartCustomer!.hasDiscount ? ' • ${store.selectedCartCustomer!.discountSummary}' : ''}',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Remove customer',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.close, size: 17),
                                    onPressed: () => setDialogState(
                                      () => store.selectCartCustomer(null),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      Text(
                        'Package Total: Rs. ${adjustedPackageTotal.toStringAsFixed(2)} + Extra Add-ons: Rs. ${addOnTotal.toStringAsFixed(2)} = Rs. ${(adjustedPackageTotal + addOnTotal).toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFFC4161C),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Add Package + Add-ons to Bill'),
                  onPressed: () {
                    if (!validReduction) return;
                    final resolvedAddOns = <ProductItem, int>{};
                    for (final entry in extraAddOnQtyById.entries) {
                      if (entry.value <= 0) continue;
                      final match = store.products
                          .where((p) => p.id == entry.key)
                          .firstOrNull;
                      if (match != null) {
                        resolvedAddOns[match] = entry.value;
                      }
                    }
                    final err = store.addPackageToCart(
                      packageBundle: selectedPkg,
                      packagePriceReduction: priceReduction,
                      includedItems: selectedPkg.items
                          .where(
                            (item) => !excludedItems.contains(item.productId),
                          )
                          .toList(),
                      extraAddOns: resolvedAddOns,
                    );
                    if (err != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFFDC2626),
                          content: Text(err),
                        ),
                      );
                      return;
                    }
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

  Future<void> _showCompleteCheckoutDialog(
    BuildContext context, {
    required bool isCreditDefault,
  }) async {
    if (_checkoutDialogOpen) return;
    _checkoutDialogOpen = true;
    final store = widget.store;
    bool isCredit = isCreditDefault;
    bool isSubmitting = false;
    final customerNameCtrl = TextEditingController(
      text: store.selectedCartCustomer?.name ?? '',
    );
    final customerPhoneCtrl = TextEditingController(
      text: store.selectedCartCustomer?.phone ?? '',
    );
    final paidAmountCtrl = TextEditingController(
      text: isCreditDefault ? '0' : store.cartTotal.toStringAsFixed(0),
    );
    DateTime dueDate = DateTime.now().add(const Duration(days: 14));
    String? validationError;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            void submitCheckout() {
              if (isSubmitting) return;
              final name = customerNameCtrl.text.trim();
              final phone = customerPhoneCtrl.text.trim();
              final rawPaid = paidAmountCtrl.text.trim();
              final parsedPaid = isCredit
                  ? (rawPaid.isEmpty ? 0.0 : double.tryParse(rawPaid))
                  : store.cartTotal;

              if (isCredit && (name.isEmpty || phone.isEmpty)) {
                setDialogState(() {
                  validationError =
                      'Customer name and phone number are required for credit bills.';
                });
                return;
              }
              if (parsedPaid == null ||
                  !parsedPaid.isFinite ||
                  parsedPaid < 0 ||
                  parsedPaid > store.cartTotal + 0.001) {
                setDialogState(() {
                  validationError =
                      'Enter a valid advance payment between Rs. 0 and Rs. ${store.cartTotal.toStringAsFixed(2)}.';
                });
                return;
              }

              setDialogState(() => isSubmitting = true);
              final bill = store.completeCheckout(
                paidAmount: parsedPaid,
                isCreditBill: isCredit,
                customerName: name,
                customerPhone: phone,
                creditDueDate: isCredit ? dueDate : null,
              );
              Navigator.pop(ctx);
              if (bill != null) {
                showBillReceiptDialog(context, bill, store: store).whenComplete(
                  () {
                    if (mounted) _barcodeFocus.requestFocus();
                  },
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Stock has changed. Review the selected stock batches and quantities before checkout.',
                    ),
                  ),
                );
              }
            }

            return Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                    HardwareKeyboard.instance.isControlPressed) {
                  submitCheckout();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              elevation: 18,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: Color(0xFFE4E4E7)),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
              contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
              actionsAlignment: MainAxisAlignment.end,
              title: Text(
                isCredit
                    ? 'Issue Credit Bill'
                    : 'Complete Cash Bill Checkout',
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F7FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFEE2E2)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Bill Total',
                            style: TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Rs. ${store.cartTotal.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF991B1B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFFE4E4E7)),
                      ),
                      tileColor: const Color(0xFFF7F7F8),
                      title: const Text('Credit Bill'),
                      value: isCredit,
                      onChanged: (v) {
                        setDialogState(() {
                          isCredit = v;
                          validationError = null;
                          paidAmountCtrl.text = v
                              ? '0'
                              : store.cartTotal.toStringAsFixed(0);
                        });
                      },
                    ),
                    TextField(
                      controller: customerNameCtrl,
                      autofocus: true,
                      textInputAction: isCredit
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onSubmitted: (_) {
                        if (!isCredit) {
                          submitCheckout();
                        }
                      },
                      decoration: InputDecoration(
                        labelText: isCredit
                            ? 'Customer Name (Required)'
                            : 'Customer Name (Enter to finish walk-in cash)',
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                        filled: true,
                        fillColor: const Color(0xFFF7F7F8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFE4E4E7),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: customerPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      textInputAction: isCredit
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onSubmitted: (_) {
                        if (!isCredit) {
                          submitCheckout();
                        }
                      },
                      decoration: InputDecoration(
                        labelText: isCredit
                            ? 'Customer Phone (Required)'
                            : 'Customer Phone (Optional · Enter to finish)',
                        prefixIcon: const Icon(Icons.phone_outlined),
                        filled: true,
                        fillColor: const Color(0xFFF7F7F8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFE4E4E7),
                          ),
                        ),
                      ),
                    ),
                    if (isCredit) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: paidAmountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => submitCheckout(),
                        decoration: InputDecoration(
                          labelText: 'Advance Paid Now (Rs.)',
                          prefixIcon: const Icon(Icons.payments_outlined),
                          filled: true,
                          fillColor: const Color(0xFFF7F7F8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFE4E4E7),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Due Date: ${dueDate.toString().substring(0, 10)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF334155),
                            ),
                          ),
                          TextButton(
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
                            child: const Text('Change Date'),
                          ),
                        ],
                      ),
                    ],
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          validationError!,
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    isSubmitting
                        ? 'Saving Bill...'
                        : 'Confirm & Save Bill (Enter)',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC4161C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: isSubmitting ? null : submitCheckout,
                ),
              ],
            ),
            );
          },
        );
      },
    );
    } finally {
      _checkoutDialogOpen = false;
      customerNameCtrl.dispose();
      customerPhoneCtrl.dispose();
      paidAmountCtrl.dispose();
    }
  }

  /// Requirement 5: Bill Return / Cancel requires Admin Pop-up Code
  Widget _buildBillHistoryAndReturnView(BuildContext context) {
    final store = widget.store;
    final visibleBills = store.dashboardBills
        .where((bill) => store.billMatchesBarcodeOrQuery(bill, _cashierBillQuery))
        .toList();

    void handleBillScanSubmit(String raw) {
      final code = raw.trim();
      if (code.isEmpty) return;
      final returnable = visibleBills
          .where(
            (b) =>
                b.status == BillStatus.completed &&
                b.lines.any((l) => !l.isPackageChild && l.remainingQty > 0),
          )
          .toList();
      if (returnable.isEmpty) return;
      final exactInvoice = returnable.where(
        (b) => b.invoiceNo.toLowerCase() == code.toLowerCase(),
      );
      if (exactInvoice.length == 1) {
        _showCashierReturnWithAdminCodeDialog(context, exactInvoice.single);
        return;
      }
      final matchedByBarcode = returnable
          .where((b) => store.resolveReturnBarcodeForBill(b, code) != null)
          .toList();
      if (matchedByBarcode.length == 1) {
        _showCashierReturnWithAdminCodeDialog(
          context,
          matchedByBarcode.single,
          initialScannedBarcode: code,
        );
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _cashierBillQuery = v),
            onSubmitted: handleBillScanSubmit,
            decoration: InputDecoration(
              hintText:
                  'Search or scan invoice #, returned item barcode, customer, phone...',
              prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE4E4E7)),
              ),
            ),
          ),
        ),
        Expanded(
          child: visibleBills.isEmpty
              ? const Center(child: Text('No matching bills found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: visibleBills.length,
                  itemBuilder: (context, index) {
                    final bill = visibleBills[index];
                    final isCompleted = bill.status == BillStatus.completed;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isCompleted
                              ? Colors.teal.shade100
                              : Colors.red.shade100,
                          child: Icon(
                            isCompleted
                                ? Icons.receipt
                                : Icons.assignment_return,
                            color: isCompleted ? Colors.teal : Colors.red,
                          ),
                        ),
                        title: Text(
                          '${bill.invoiceNo} — Rs. ${bill.grandTotal.toStringAsFixed(2)} (${bill.status.name.toUpperCase()})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${(bill.customerName?.trim().isNotEmpty == true) ? 'Customer: ${bill.customerName} | ' : ''}Cashier: ${bill.cashierDisplayName} | ${bill.isCreditBill ? "CREDIT (Due: Rs.${bill.creditBalance.toStringAsFixed(0)})" : "CASH"}'
                          '${bill.returnApprovalCodeUsed != null ? " | Approved with Admin Code: ${bill.returnApprovalCodeUsed}" : ""}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(
                                Icons.share_rounded,
                                size: 16,
                                color: Color(0xFF15803D),
                              ),
                              label: const Text(
                                'WhatsApp',
                                style: TextStyle(color: Color(0xFF15803D)),
                              ),
                              onPressed: () =>
                                  showWhatsAppEBillDialog(context, bill),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.print, size: 16),
                              label: const Text('View / Print'),
                              onPressed: () => showBillReceiptDialog(
                                context,
                                bill,
                                store: store,
                              ),
                            ),
                            if (isCompleted)
                              FilledButton.tonalIcon(
                                icon: const Icon(Icons.lock_clock, size: 16),
                                label: const Text(
                                  'Return / Cancel (Admin Code)',
                                ),
                                onPressed: () {
                                  final preScan =
                                      _cashierBillQuery.trim().isNotEmpty &&
                                              store.resolveReturnBarcodeForBill(
                                                    bill,
                                                    _cashierBillQuery,
                                                  ) !=
                                                  null
                                          ? _cashierBillQuery.trim()
                                          : null;
                                  _showCashierReturnWithAdminCodeDialog(
                                    context,
                                    bill,
                                    initialScannedBarcode: preScan,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Cashier-safe Barcode Sticker Printer picker.
  /// Lets Cashiers print sequential or box barcode stickers without exposing
  /// buying/cost prices or allowing stock edits.
  Future<void> _showCashierBarcodeStickerPickerDialog(
    BuildContext context,
  ) async {
    final store = widget.store;
    final searchCtrl = TextEditingController();
    var query = '';
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final q = query.trim().toLowerCase();
            final items = store.products.where((p) {
              if (q.isEmpty) return true;
              return p.displayName.toLowerCase().contains(q) ||
                  p.sku.toLowerCase().contains(q) ||
                  (p.tileSize?.toLowerCase().contains(q) ?? false) ||
                  p.boxBarcode.toLowerCase().contains(q);
            }).toList();

            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: const Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, color: Color(0xFFC4161C)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Print Barcode Stickers (Cashier)',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 600,
                height: 460,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      onChanged: (v) => setDialogState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Search product name, SKU, or tile size...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: items.isEmpty
                          ? const Center(
                              child: Text('No matching items found.'),
                            )
                          : ListView.separated(
                              itemCount: items.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, idx) {
                                final item = items[idx];
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    item.displayName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'SKU: ${item.sku}'
                                    '${item.tileSize != null && item.tileSize!.isNotEmpty ? ' • Size: ${item.tileSize}' : ''}'
                                    ' • Sell: Rs. ${item.effectiveUnitPrice.toStringAsFixed(0)}',
                                  ),
                                  trailing: FilledButton.icon(
                                    icon: const Icon(
                                      Icons.print_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Print Stickers'),
                                    onPressed: () {
                                      showLabelPrinterDialog(
                                        ctx,
                                        product: item,
                                        store: store,
                                        initialCount: 3,
                                        onLabelsPrinted: (count) => store
                                            .recordPrintedLabels(
                                              item.id,
                                              count,
                                            ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      searchCtrl.dispose();
    }
  }

  Future<void> _showCashierReturnWithAdminCodeDialog(
    BuildContext context,
    SaleBill bill, {
    String? initialScannedBarcode,
  }) async {
    final store = widget.store;
    String actionType = 'RETURN';
    final reasonCtrl = TextEditingController(text: 'Customer item return');
    final codeInputCtrl = TextEditingController();
    final scanCtrl = TextEditingController();
    final scanFocus = FocusNode();
    ReturnApprovalRequest? activeRequest;
    String? errorMessage;
    String? scanMessage;
    bool scanMessageIsError = false;
    int? lastScannedLineIndex;
    var submitted = false;

    final returnableIndexes = <int>[];
    final selectedQtys = <int, int>{};
    final damagedIndexes = <int>{};
    for (var i = 0; i < bill.lines.length; i++) {
      final line = bill.lines[i];
      if (!line.isPackageChild && line.remainingQty > 0) {
        returnableIndexes.add(i);
        selectedQtys[i] = 0;
      }
    }

    void applyBarcodeScan(String rawCode) {
      final trimmed = rawCode.trim();
      if (trimmed.isEmpty) return;
      final match = store.resolveReturnBarcodeForBill(bill, trimmed);
      if (match == null) {
        scanMessage =
            'Barcode "$trimmed" does not match any item on ${bill.invoiceNo}.';
        scanMessageIsError = true;
        return;
      }
      final idx = match.lineIndex;
      final line = match.line;
      if (!selectedQtys.containsKey(idx) || line.remainingQty <= 0) {
        scanMessage = '"${line.name}" has already been fully returned.';
        scanMessageIsError = true;
        return;
      }
      final currentQty = selectedQtys[idx] ?? 0;
      if (currentQty >= line.remainingQty) {
        scanMessage =
            'All ${line.remainingQty} returnable pcs of "${line.name}" are already selected.';
        scanMessageIsError = true;
        lastScannedLineIndex = idx;
        return;
      }
      final int remaining = line.remainingQty - currentQty;
      final int addQty = remaining < match.suggestedQty
          ? remaining
          : match.suggestedQty;
      final int nextQty = currentQty + addQty;
      selectedQtys[idx] = nextQty;
      lastScannedLineIndex = idx;
      errorMessage = null;
      scanMessage =
          'Scanned: ${line.name} (+$addQty${match.isBoxScan ? ' box' : ''} → $nextQty / ${line.remainingQty} pcs)';
      scanMessageIsError = false;
    }

    if (initialScannedBarcode != null &&
        initialScannedBarcode.trim().isNotEmpty) {
      applyBarcodeScan(initialScannedBarcode);
    } else if (returnableIndexes.length == 1) {
      selectedQtys[returnableIndexes.single] = 1;
    }

    String buildRequestReason() {
      final base = reasonCtrl.text.trim();
      if (actionType != 'RETURN') {
        return base.isEmpty ? 'Full bill cancellation' : base;
      }
      final parts = <String>[];
      for (final idx in returnableIndexes) {
        final q = selectedQtys[idx] ?? 0;
        if (q > 0) {
          final l = bill.lines[idx];
          final dmg = damagedIndexes.contains(idx) ? ' [DAMAGED]' : '';
          parts.add('${l.name} x$q$dmg');
        }
      }
      if (parts.isEmpty) {
        return base.isEmpty ? 'Customer item return' : base;
      }
      final summary = 'Items: ${parts.join(', ')}';
      return base.isEmpty ? summary : '$base | $summary';
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              final hasSelectedReturnItems = selectedQtys.values.any(
                (q) => q > 0,
              );
              return AlertDialog(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.white,
                title: Text('Admin Code Required — ${bill.invoiceNo}'),
                content: SizedBox(
                  width: 540,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Select the specific items to return (or Full Cancel), send the Approval Code request to Admin, and enter the 6-digit code below:',
                          style: TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            ChoiceChip(
                              label: const Text('Return Specific Items'),
                              selected: actionType == 'RETURN',
                              onSelected: activeRequest != null
                                  ? null
                                  : (_) => setDialogState(() {
                                        actionType = 'RETURN';
                                        errorMessage = null;
                                      }),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('Cancel Entire Bill'),
                              selected: actionType == 'CANCEL',
                              onSelected: activeRequest != null
                                  ? null
                                  : (_) => setDialogState(() {
                                        actionType = 'CANCEL';
                                        errorMessage = null;
                                      }),
                            ),
                          ],
                        ),
                        if (actionType == 'RETURN' &&
                            returnableIndexes.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(10),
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
                                          'cashier-return-barcode-scan-field',
                                        ),
                                        controller: scanCtrl,
                                        focusNode: scanFocus,
                                        autofocus: true,
                                        textInputAction: TextInputAction.done,
                                        decoration: InputDecoration(
                                          labelText:
                                              'Scan Returned Item Barcode (Item / Box / SKU)',
                                          hintText:
                                              'Scan sticker & press Enter...',
                                          prefixIcon: const Icon(
                                            Icons.qr_code_scanner_rounded,
                                            color: Color(0xFF059669),
                                          ),
                                          isDense: true,
                                          filled: true,
                                          fillColor: Colors.white,
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                        onSubmitted: (v) {
                                          if (v.trim().isEmpty) return;
                                          setDialogState(
                                            () => applyBarcodeScan(v),
                                          );
                                          scanCtrl.clear();
                                          scanFocus.requestFocus();
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.tonalIcon(
                                      icon: const Icon(
                                        Icons.add_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Scan'),
                                      onPressed: () {
                                        if (scanCtrl.text.trim().isEmpty) {
                                          return;
                                        }
                                        setDialogState(
                                          () => applyBarcodeScan(scanCtrl.text),
                                        );
                                        scanCtrl.clear();
                                        scanFocus.requestFocus();
                                      },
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
                          Container(
                            constraints: const BoxConstraints(maxHeight: 200),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: returnableIndexes.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, listIdx) {
                                final lineIdx = returnableIndexes[listIdx];
                                final line = bill.lines[lineIdx];
                                final qty = selectedQtys[lineIdx] ?? 0;
                                final isDamaged = damagedIndexes.contains(
                                  lineIdx,
                                );
                                final isLastScanned =
                                    lastScannedLineIndex == lineIdx;
                                return Container(
                                  color: isLastScanned
                                      ? const Color(0xFFECFDF5)
                                      : null,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              line.name,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              'Sold: ${line.quantity} • Returnable: ${line.remainingQty} • Rs. ${line.unitPrice.toStringAsFixed(0)}',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (qty > 0)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Checkbox(
                                              value: isDamaged,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onChanged: (v) => setDialogState(
                                                () {
                                                  if (v == true) {
                                                    damagedIndexes.add(lineIdx);
                                                  } else {
                                                    damagedIndexes.remove(
                                                      lineIdx,
                                                    );
                                                  }
                                                },
                                              ),
                                            ),
                                            const Text(
                                              'Damaged',
                                              style: TextStyle(fontSize: 11),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                        ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                          size: 20,
                                        ),
                                        onPressed: qty > 0
                                            ? () => setDialogState(() {
                                                  selectedQtys[lineIdx] =
                                                      qty - 1;
                                                  if (qty - 1 == 0) {
                                                    damagedIndexes.remove(
                                                      lineIdx,
                                                    );
                                                  }
                                                })
                                            : null,
                                      ),
                                      Text(
                                        '$qty',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.add_circle_outline,
                                          size: 20,
                                        ),
                                        onPressed: qty < line.remainingQty
                                            ? () => setDialogState(() {
                                                  selectedQtys[lineIdx] =
                                                      qty + 1;
                                                })
                                            : null,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextField(
                          controller: reasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Reason for Return / Cancel',
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.notifications_active),
                          label: Text(
                            activeRequest == null
                                ? '1. Send Approval Code Request to Admin & Phone'
                                : 'Approval Request Sent to Admin & Phone',
                          ),
                          onPressed: activeRequest != null
                              ? null
                              : () {
                                  if (actionType == 'RETURN' &&
                                      returnableIndexes.isNotEmpty &&
                                      !hasSelectedReturnItems) {
                                    setDialogState(() {
                                      errorMessage =
                                          'Select at least 1 item quantity to return above, or switch to Cancel Entire Bill.';
                                    });
                                    return;
                                  }
                                  final req = store.requestReturnOrCancel(
                                    bill: bill,
                                    actionType: actionType,
                                    reason: buildRequestReason(),
                                  );
                                  setDialogState(() {
                                    activeRequest = req;
                                    errorMessage = null;
                                  });
                                },
                        ),
                        if (activeRequest != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFFECACA),
                              ),
                            ),
                            child: Text(
                              store.currentRole == UserRole.admin
                                  ? 'Approval Code Generated: ${activeRequest!.approvalCode}'
                                  : 'Approval request sent live to Admin PC & Phone Web App. Ask Admin for the 6-digit code.',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: codeInputCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: '2. Enter 6-Digit Admin Approval Code',
                            errorText: errorMessage,
                            prefixIcon: const Icon(Icons.key),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.verified_user),
                    label: Text(
                      actionType == 'RETURN'
                          ? 'Verify Code & Return Items'
                          : 'Verify Code & Cancel Bill',
                    ),
                    onPressed: () {
                      if (submitted) return;
                      if (actionType == 'RETURN' &&
                          returnableIndexes.isNotEmpty) {
                        if (!hasSelectedReturnItems) {
                          setDialogState(() {
                            errorMessage =
                                'Select at least 1 item quantity to return.';
                          });
                          return;
                        }
                        final err = store.processProductReturn(
                          billId: bill.id,
                          lineReturnQtys: Map<int, int>.from(selectedQtys),
                          reason: buildRequestReason(),
                          approvalCodeUsed: codeInputCtrl.text.trim(),
                          damagedLineIndexes: Set<int>.from(damagedIndexes),
                        );
                        if (err == null) {
                          submitted = true;
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: Colors.green.shade700,
                              content: Text(
                                'Item return processed for ${bill.invoiceNo}. Stock updated!',
                              ),
                            ),
                          );
                        } else {
                          setDialogState(() => errorMessage = err);
                        }
                        return;
                      }
                      final ok = store.verifyCodeAndProcessReturn(
                        billId: bill.id,
                        enteredCode: codeInputCtrl.text,
                      );
                      if (ok) {
                        submitted = true;
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Colors.green.shade700,
                            content: Text(
                              'Bill ${bill.invoiceNo} cancelled and stock restored!',
                            ),
                          ),
                        );
                      } else {
                        setDialogState(() {
                          errorMessage =
                              'Invalid Approval Code! Please request code and check Admin Pop-up.';
                        });
                      }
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
