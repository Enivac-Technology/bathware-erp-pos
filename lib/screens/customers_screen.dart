import 'package:material_ui/material_ui.dart';
import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/erp_button.dart';

class CustomersScreen extends StatefulWidget {
  final ErpStore store;

  const CustomersScreen({super.key, required this.store});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _searchQuery = '';
  bool _onlyWithDiscount = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final discountCount = store.customers.where((c) => c.hasDiscount).length;

    final filtered = store.customers.where((c) {
      if (_onlyWithDiscount && !c.hasDiscount) return false;
      final q = _searchQuery.trim().toLowerCase();
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          (c.address?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Container(
      color: const Color(0xFFF7F7F8),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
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
                      'Customers',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111114),
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${store.customers.length} Registered Customers • $discountCount With Special Discounts',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                ErpButton(
                  icon: Icons.person_add_alt_1_rounded,
                  label: 'Add Customer',
                  onPressed: () => _showCustomerFormDialog(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Search & Filter Bar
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
                        hintText: 'Search by customer name, phone or address...',
                        prefixIcon: const Icon(Icons.search_rounded),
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
                  FilterChip(
                    label: Text('All (${store.customers.length})'),
                    selected: !_onlyWithDiscount,
                    onSelected: (_) =>
                        setState(() => _onlyWithDiscount = false),
                  ),
                  FilterChip(
                    avatar: const Icon(Icons.discount_outlined, size: 16),
                    label: Text('With Discount ($discountCount)'),
                    selected: _onlyWithDiscount,
                    onSelected: (v) => setState(() => _onlyWithDiscount = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Customer List
            Expanded(
              child: filtered.isEmpty
                  ? Center(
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
                              Icons.people_outline_rounded,
                              size: 48,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No customers found',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111114),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Click "Add Customer" to register a customer with optional address and discount.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final customer = filtered[index];
                        return _buildCustomerCard(context, customer);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomerCard(BuildContext context, CustomerRecord customer) {
    final initial = customer.name.trim().isNotEmpty
        ? customer.name.trim()[0].toUpperCase()
        : 'C';
    final customerBills = _billsForCustomer(customer);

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
          onTap: () => _showCustomerBillsDialog(context, customer),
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
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: const Color(0xFFFEF2F2),
                        child: Text(
                          initial,
                          style: const TextStyle(
                            color: Color(0xFFC4161C),
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customer.name,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111114),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(
                                  Icons.phone_outlined,
                                  size: 14,
                                  color: Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  customer.phone,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                              ],
                            ),
                            if (customer.address != null &&
                                customer.address!.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.location_on_outlined,
                                    size: 14,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      customer.address!,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF64748B),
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

                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${customerBills.length} Bill(s)',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: customer.hasDiscount
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF4F4F5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        customer.discountSummary,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: customer.hasDiscount
                              ? const Color(0xFF059669)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ErpButton(
                      variant: ErpButtonVariant.outline,
                      compact: true,
                      icon: Icons.edit_outlined,
                      label: 'Edit',
                      onPressed: () =>
                          _showCustomerFormDialog(context, existing: customer),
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

  List<SaleBill> _billsForCustomer(CustomerRecord customer) {
    final normPhone = customer.phone.trim();
    final normName = customer.name.trim().toLowerCase();
    return widget.store.bills.where((b) {
      if (b.customerId != null && b.customerId == customer.id) return true;
      if (normPhone.isNotEmpty &&
          b.customerPhone != null &&
          b.customerPhone!.trim() == normPhone) {
        return true;
      }
      if (normName.isNotEmpty &&
          b.customerName != null &&
          b.customerName!.trim().toLowerCase() == normName) {
        return true;
      }
      return false;
    }).toList();
  }

  Future<void> _showCustomerBillsDialog(
    BuildContext context,
    CustomerRecord customer,
  ) async {
    final bills = _billsForCustomer(customer);
    final totalSpent = bills
        .where((b) => b.status == BillStatus.completed)
        .fold<double>(0.0, (s, b) => s + b.grandTotal);
    final totalCredit = bills
        .where((b) => b.status == BillStatus.completed && b.isCreditBill)
        .fold<double>(0.0, (s, b) => s + b.creditBalance);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.fromLTRB(24, 18, 16, 16),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFE4E4E7)),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: const Color(0xFFFEF2F2),
                        child: Text(
                          customer.name.isNotEmpty
                              ? customer.name[0].toUpperCase()
                              : 'C',
                          style: const TextStyle(
                            color: Color(0xFFC4161C),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customer.name,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF111114),
                              ),
                            ),
                            Text(
                              '${customer.phone}${customer.address != null && customer.address!.isNotEmpty ? ' • ${customer.address}' : ''}',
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

                // Summary Strip
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  color: const Color(0xFFF7F7F8),
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Total Bills: ${bills.length}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111114),
                        ),
                      ),
                      Text(
                        'Total Purchased: Rs. ${totalSpent.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFC4161C),
                        ),
                      ),
                      Text(
                        'Credit Due: Rs. ${totalCredit.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: totalCredit > 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // Bills List
                Flexible(
                  child: bills.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(36),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 42,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'No previous bills for this customer yet.',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(16),
                          itemCount: bills.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 12),
                          itemBuilder: (_, i) {
                            final b = bills[i];
                            final dt = b.createdAt;
                            final dateStr =
                                '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
                                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFFEF2F2),
                                child: const Icon(
                                  Icons.receipt_long_rounded,
                                  color: Color(0xFFC4161C),
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                '${b.invoiceNo} — Rs. ${b.grandTotal.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                '$dateStr • ${b.lines.length} item(s) • ${b.status.name.toUpperCase()}${b.isCreditBill && b.creditBalance > 0 ? ' • Due: Rs. ${b.creditBalance.toStringAsFixed(0)}' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: ErpButton(
                                variant: ErpButtonVariant.outline,
                                compact: true,
                                icon: Icons.print_outlined,
                                label: 'Invoice',
                                onPressed: () => showBillReceiptDialog(
                                  context,
                                  b,
                                  store: widget.store,
                                ),
                              ),
                              onTap: () => showBillReceiptDialog(
                                context,
                                b,
                                store: widget.store,
                              ),
                            );
                          },
                        ),
                ),

                // Footer
                Container(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Color(0xFFE4E4E7)),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ErpButton(
                        variant: ErpButtonVariant.outline,
                        label: 'Close',
                        onPressed: () => Navigator.pop(ctx),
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
  }

  InputDecoration _inputDecoration({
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

  Future<void> _showCustomerFormDialog(
    BuildContext context, {
    CustomerRecord? existing,
  }) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    CustomerDiscountType discountType =
        existing?.discountType ?? CustomerDiscountType.none;
    final discountCtrl = TextEditingController(
      text: (existing != null && existing.discountValue > 0)
          ? existing.discountValue.toStringAsFixed(
              existing.discountValue % 1 == 0 ? 0 : 1,
            )
          : '',
    );

    String? nameError;
    String? phoneError;
    String? discountError;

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
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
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
                            child: Icon(
                              isEdit
                                  ? Icons.edit_note_rounded
                                  : Icons.person_add_alt_1_rounded,
                              color: const Color(0xFFC4161C),
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEdit ? 'Edit Customer' : 'Add New Customer',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111114),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Saved locally & synced to Firestore',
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

                    // Form
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'REQUIRED DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: nameCtrl,
                              autofocus: !isEdit,
                              onChanged: (_) {
                                if (nameError != null) {
                                  setDialogState(() => nameError = null);
                                }
                              },
                              decoration: _inputDecoration(
                                label: 'Customer Name *',
                                hint: 'e.g. Mr. Samantha Perera',
                                prefixIcon: Icons.person_outline_rounded,
                              ).copyWith(errorText: nameError),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: phoneCtrl,
                              keyboardType: TextInputType.phone,
                              onChanged: (_) {
                                if (phoneError != null) {
                                  setDialogState(() => phoneError = null);
                                }
                              },
                              decoration: _inputDecoration(
                                label: 'Phone Number *',
                                hint: 'e.g. 077-1234567',
                                prefixIcon: Icons.phone_outlined,
                              ).copyWith(errorText: phoneError),
                            ),
                            const SizedBox(height: 20),

                            const Text(
                              'OPTIONAL DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: addressCtrl,
                              maxLines: 2,
                              decoration: _inputDecoration(
                                label: 'Address (Optional)',
                                hint: 'Street, City',
                                prefixIcon: Icons.location_on_outlined,
                              ),
                            ),
                            const SizedBox(height: 16),

                            const Text(
                              'Discount (Optional)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF334155),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SegmentedButton<CustomerDiscountType>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: CustomerDiscountType.none,
                                  label: Text('None'),
                                ),
                                ButtonSegment(
                                  value: CustomerDiscountType.percentage,
                                  label: Text('Percentage (%)'),
                                ),
                                ButtonSegment(
                                  value: CustomerDiscountType.amount,
                                  label: Text('Amount (Rs.)'),
                                ),
                              ],
                              selected: {discountType},
                              onSelectionChanged: (sel) {
                                setDialogState(() {
                                  discountType = sel.first;
                                  discountError = null;
                                  if (discountType ==
                                      CustomerDiscountType.none) {
                                    discountCtrl.clear();
                                  }
                                });
                              },
                            ),
                            if (discountType != CustomerDiscountType.none) ...[
                              const SizedBox(height: 12),
                              TextField(
                                controller: discountCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) {
                                  if (discountError != null) {
                                    setDialogState(() => discountError = null);
                                  }
                                },
                                decoration: _inputDecoration(
                                  label:
                                      discountType ==
                                          CustomerDiscountType.percentage
                                      ? 'Discount Percentage (%)'
                                      : 'Discount Amount (Rs.)',
                                  hint:
                                      discountType ==
                                          CustomerDiscountType.percentage
                                      ? 'e.g. 10'
                                      : 'e.g. 1500',
                                  prefixIcon: Icons.discount_outlined,
                                ).copyWith(errorText: discountError),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Footer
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
                          ErpButton(
                            variant: ErpButtonVariant.outline,
                            label: 'Cancel',
                            onPressed: () => Navigator.pop(ctx),
                          ),
                          const SizedBox(width: 12),
                          ErpButton(
                            icon: Icons.save_rounded,
                            label: isEdit ? 'Save Changes' : 'Save Customer',
                            onPressed: () {
                              final name = nameCtrl.text.trim();
                              final phone = phoneCtrl.text.trim();
                              bool valid = true;

                              if (name.isEmpty) {
                                nameError = 'Customer name is required';
                                valid = false;
                              }
                              if (phone.isEmpty) {
                                phoneError = 'Phone number is required';
                                valid = false;
                              }

                              double discountVal = 0.0;
                              if (discountType != CustomerDiscountType.none) {
                                final parsed = double.tryParse(
                                  discountCtrl.text.trim(),
                                );
                                if (parsed == null || parsed <= 0) {
                                  discountError =
                                      'Enter a valid discount greater than 0';
                                  valid = false;
                                } else if (discountType ==
                                        CustomerDiscountType.percentage &&
                                    parsed > 100) {
                                  discountError =
                                      'Percentage cannot exceed 100%';
                                  valid = false;
                                } else {
                                  discountVal = parsed;
                                }
                              }

                              if (!valid) {
                                setDialogState(() {});
                                return;
                              }

                              if (isEdit) {
                                widget.store.updateCustomer(
                                  customerId: existing.id,
                                  name: name,
                                  phone: phone,
                                  address: addressCtrl.text,
                                  discountType: discountType,
                                  discountValue: discountVal,
                                );
                              } else {
                                widget.store.addCustomer(
                                  name: name,
                                  phone: phone,
                                  address: addressCtrl.text,
                                  discountType: discountType,
                                  discountValue: discountVal,
                                );
                              }

                              Navigator.pop(ctx);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isEdit
                                          ? 'Updated customer "$name"'
                                          : 'Added customer "$name"',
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
}
