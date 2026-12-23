import 'package:material_ui/material_ui.dart';
import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/erp_button.dart';

/// Reusable Add / Edit Supplier dialog.
/// Returns the created/updated [SupplierRecord] or null if cancelled.
Future<SupplierRecord?> showSupplierFormDialog(
  BuildContext context,
  ErpStore store, {
  SupplierRecord? existing,
}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
  final companyCtrl = TextEditingController(text: existing?.company ?? '');
  final emailCtrl = TextEditingController(text: existing?.email ?? '');
  final addressCtrl = TextEditingController(text: existing?.address ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');
  String? errorText;
  var submitted = false;

  InputDecoration fieldDec(String label, IconData icon, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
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

  return showDialog<SupplierRecord>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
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
                    Icons.local_shipping_outlined,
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
                        existing == null ? 'Add Supplier' : 'Edit Supplier',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111114),
                        ),
                      ),
                      const Text(
                        'Name & phone number are required. Other fields are optional.',
                        style: TextStyle(
                          fontSize: 12,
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
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(height: 16, color: Color(0xFFE4E4E7)),
                    if (errorText != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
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
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: fieldDec(
                              'Supplier Name *',
                              Icons.person_outline_rounded,
                              hint: 'e.g. Kasun Traders',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: fieldDec(
                              'Phone Number *',
                              Icons.phone_outlined,
                              hint: 'e.g. 0771234567',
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
                            controller: companyCtrl,
                            decoration: fieldDec(
                              'Company / Brand (Optional)',
                              Icons.business_outlined,
                              hint: 'e.g. Lanka Tiles Dist.',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: fieldDec(
                              'Email (Optional)',
                              Icons.email_outlined,
                              hint: 'sales@supplier.lk',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: addressCtrl,
                      decoration: fieldDec(
                        'Address (Optional)',
                        Icons.location_on_outlined,
                        hint: 'Showroom or warehouse address',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: fieldDec(
                        'Notes / Supply Category (Optional)',
                        Icons.notes_rounded,
                        hint: 'e.g. Bathware & Fittings, 14-day credit terms',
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
                label: existing == null ? 'Save Supplier' : 'Update Supplier',
                icon: Icons.check_rounded,
                variant: ErpButtonVariant.primary,
                onPressed: () {
                  if (submitted) return;
                  final name = nameCtrl.text.trim();
                  final phone = phoneCtrl.text.trim();
                  if (name.isEmpty) {
                    setDialogState(
                      () => errorText = 'Supplier name is required.',
                    );
                    return;
                  }
                  if (phone.isEmpty) {
                    setDialogState(
                      () => errorText = 'Supplier phone number is required.',
                    );
                    return;
                  }
                  submitted = true;
                  if (existing == null) {
                    final created = store.addSupplier(
                      name: name,
                      phone: phone,
                      company: companyCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
                      notes: notesCtrl.text,
                    );
                    Navigator.pop(ctx, created);
                  } else {
                    store.updateSupplier(
                      supplierId: existing.id,
                      name: name,
                      phone: phone,
                      company: companyCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
                      notes: notesCtrl.text,
                    );
                    final updated = store.suppliers.firstWhere(
                      (s) => s.id == existing.id,
                      orElse: () => existing,
                    );
                    Navigator.pop(ctx, updated);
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

class SuppliersScreen extends StatefulWidget {
  final ErpStore store;

  const SuppliersScreen({super.key, required this.store});

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final q = _searchQuery.trim().toLowerCase();
    final filtered = store.suppliers.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.phone.toLowerCase().contains(q) ||
          (s.company?.toLowerCase().contains(q) ?? false) ||
          (s.address?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Container(
      color: const Color(0xFFF7F7F8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Suppliers',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111114),
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${store.suppliers.length} Registered Supplier(s) • Selectable when adding or restocking products',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              ErpButton(
                label: 'Add Supplier',
                icon: Icons.add_business_rounded,
                variant: ErpButtonVariant.primary,
                onPressed: () => showSupplierFormDialog(context, store),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Search Bar
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE4E4E7)),
            ),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search supplier by name, phone, company or address...',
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
          const SizedBox(height: 16),

          // Suppliers List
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
                            Icons.local_shipping_outlined,
                            size: 48,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No suppliers found',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111114),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Add your suppliers here so you can pick them directly when adding products.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ErpButton(
                            label: 'Add First Supplier',
                            icon: Icons.add_business_rounded,
                            variant: ErpButtonVariant.primary,
                            onPressed: () =>
                                showSupplierFormDialog(context, store),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final sup = filtered[index];
                      final linkedProducts = store.products
                          .where(
                            (p) =>
                                p.supplierId == sup.id ||
                                (p.supplierName?.toLowerCase() ==
                                    sup.name.toLowerCase()),
                          )
                          .length;
                      final dueBalance = store.supplierReminders
                          .where(
                            (r) =>
                                !r.isSettled &&
                                r.supplierName.toLowerCase() ==
                                    sup.name.toLowerCase(),
                          )
                          .fold<double>(0.0, (sum, r) => sum + r.balanceDue);

                      return Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _showSupplierPurchaseHistoryDialog(
                            context,
                            store,
                            sup,
                          ),
                          hoverColor: const Color(0xFFF7F7F8),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE4E4E7),
                              ),
                            ),
                            child: Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: const Color(0xFFFEF2F2),
                              child: Text(
                                sup.name.isNotEmpty
                                    ? sup.name[0].toUpperCase()
                                    : 'S',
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
                                  Row(
                                    children: [
                                      Text(
                                        sup.name,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                      if (sup.company != null) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF4F4F5),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            sup.company!,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF475569),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 14,
                                    runSpacing: 4,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.phone_outlined,
                                            size: 14,
                                            color: Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            sup.phone,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: Color(0xFF334155),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (sup.email != null)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.email_outlined,
                                              size: 14,
                                              color: Color(0xFF64748B),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              sup.email!,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ],
                                        ),
                                      if (sup.address != null)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.location_on_outlined,
                                              size: 14,
                                              color: Color(0xFF64748B),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              sup.address!,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                  if (sup.notes != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      sup.notes!,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '$linkedProducts Product(s)',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  dueBalance > 0
                                      ? 'Due: Rs. ${dueBalance.toStringAsFixed(0)}'
                                      : 'No Pending Due',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: dueBalance > 0
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 14),
                            ErpButton(
                              label: 'Edit',
                              icon: Icons.edit_outlined,
                              variant: ErpButtonVariant.outline,
                              compact: true,
                              onPressed: () => showSupplierFormDialog(
                                context,
                                store,
                                existing: sup,
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Delete Supplier',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFDC2626),
                              ),
                              onPressed: () async {
                                final confirmed =
                                    await showErpDeleteConfirmDialog(
                                  context,
                                  title: 'Delete Supplier',
                                  message:
                                      'Are you sure you want to delete "${sup.name}"? This action cannot be undone.',
                                );
                                if (confirmed) {
                                  store.deleteSupplier(sup.id);
                                }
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

  Future<void> _showSupplierPurchaseHistoryDialog(
    BuildContext context,
    ErpStore store,
    SupplierRecord sup,
  ) async {
    String fmtDate(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final supProducts = store.products
        .where(
          (p) =>
              p.supplierId == sup.id ||
              (p.supplierName?.toLowerCase() == sup.name.toLowerCase()),
        )
        .toList();

    final supPurchases = store.supplierReminders
        .where(
          (r) => r.supplierName.toLowerCase() == sup.name.toLowerCase(),
        )
        .toList();

    final supBatches = <({ProductItem product, StockBatch batch})>[];
    for (final p in store.products) {
      final productBelongs =
          p.supplierId == sup.id ||
          (p.supplierName?.toLowerCase() == sup.name.toLowerCase());
      for (final b in p.batches) {
        final batchBelongs =
            b.supplierName?.toLowerCase() == sup.name.toLowerCase();
        if (productBelongs || batchBelongs) {
          supBatches.add((product: p, batch: b));
        }
      }
    }
    supBatches.sort((a, b) => b.batch.receivedAt.compareTo(a.batch.receivedAt));
    final totalReceivedQty = supBatches.fold<int>(
      0,
      (sum, entry) => sum + entry.batch.receivedQuantity,
    );
    final totalRemainingQty = supBatches.fold<int>(
      0,
      (sum, entry) => sum + entry.batch.quantity,
    );

    final totalPurchased = supPurchases.fold<double>(
      0.0,
      (sum, r) => sum + r.totalAmountToPay,
    );
    final totalPaid = supPurchases.fold<double>(
      0.0,
      (sum, r) => sum + r.paidAmount,
    );
    final totalDue = supPurchases.fold<double>(
      0.0,
      (sum, r) => sum + r.balanceDue,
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
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFFFEF2F2),
                child: Text(
                  sup.name.isNotEmpty ? sup.name[0].toUpperCase() : 'S',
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
                      sup.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    Text(
                      '${sup.phone}${sup.company != null ? ' • ${sup.company}' : ''}',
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
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 16, color: Color(0xFFE4E4E7)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _statBox(
                          'Total Purchases',
                          'Rs. ${totalPurchased.toStringAsFixed(0)}',
                          const Color(0xFF111114),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statBox(
                          'Total Paid',
                          'Rs. ${totalPaid.toStringAsFixed(0)}',
                          const Color(0xFF059669),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statBox(
                          'Balance Due',
                          'Rs. ${totalDue.toStringAsFixed(0)}',
                          totalDue > 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _statBox(
                          'Total Stock Brought',
                          '$totalReceivedQty pcs',
                          const Color(0xFF0F766E),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statBox(
                          'Remaining Stock',
                          '$totalRemainingQty pcs',
                          const Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statBox(
                          'Sold From Intake',
                          '${(totalReceivedQty - totalRemainingQty).clamp(0, totalReceivedQty)} pcs',
                          const Color(0xFFC4161C),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Purchase & Payment History (${supPurchases.length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111114),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (supPurchases.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE4E4E7)),
                      ),
                      child: const Text(
                        'No purchase orders or payment records for this supplier yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    )
                  else
                    ...supPurchases.map((rem) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F7F8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE4E4E7)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          rem.itemsSummary,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF111114),
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: rem.isSettled
                                              ? const Color(0xFFECFDF5)
                                              : const Color(0xFFFEF3C7),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          rem.isSettled ? 'SETTLED' : 'PENDING',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: rem.isSettled
                                                ? const Color(0xFF059669)
                                                : const Color(0xFFD97706),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Purchased: ${fmtDate(rem.purchaseDate)} • Due: ${fmtDate(rem.dueDate)} • Total: Rs. ${rem.totalAmountToPay.toStringAsFixed(0)} • Paid: Rs. ${rem.paidAmount.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (rem.paidAmount > 0) ...[
                              const SizedBox(width: 10),
                              ErpButton(
                                label: 'Get Bill',
                                icon: Icons.receipt_long_rounded,
                                variant: ErpButtonVariant.outline,
                                compact: true,
                                onPressed: () => showSupplierPaymentBillDialog(
                                  context,
                                  reminder: rem,
                                  paidNow: 0,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  if (supBatches.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Stock Received Batches (${supBatches.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...supBatches.take(25).map((entry) {
                      final p = entry.product;
                      final b = entry.batch;
                      final dt = b.receivedAt.year <= 1971
                          ? 'Opening'
                          : fmtDate(b.receivedAt.toLocal());
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${p.name} (${p.sku})',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                  Text(
                                    '$dt • Brought: ${b.receivedQuantity} pcs • Left: ${b.quantity} pcs @ Rs. ${b.buyingPrice.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              'Rs. ${(b.receivedQuantity * b.buyingPrice).toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                  if (supProducts.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Linked Products (${supProducts.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...supProducts.map((p) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE4E4E7)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${p.name} (${p.sku})',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                            ),
                            Text(
                              'Stock: ${p.stockQty} • Cost: Rs. ${p.costPrice.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 12,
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
          ),
          actions: [
            ErpButton(
              label: 'Close',
              variant: ErpButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        );
      },
    );
  }

  Widget _statBox(String label, String value, Color valueColor) {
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
}
