import 'package:material_ui/material_ui.dart';
import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/barcode_label_dialog.dart';
import '../widgets/erp_button.dart';

class CreditsRemindersScreen extends StatefulWidget {
  final ErpStore store;

  const CreditsRemindersScreen({super.key, required this.store});

  @override
  State<CreditsRemindersScreen> createState() => _CreditsRemindersScreenState();
}

class _CreditsRemindersScreenState extends State<CreditsRemindersScreen> {
  bool _showSupplierTable = true;
  String _statusFilter = 'all'; // 'all', 'pending', 'settled'

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final allReminders = store.supplierReminders;
    final allCreditBills = store.bills.where((b) => b.isCreditBill).toList();

    final filteredReminders = allReminders.where((r) {
      if (_statusFilter == 'pending') return !r.isSettled;
      if (_statusFilter == 'settled') return r.isSettled;
      return true;
    }).toList();

    final filteredCreditBills = allCreditBills.where((b) {
      if (_statusFilter == 'pending') return b.creditBalance > 0;
      if (_statusFilter == 'settled') return b.creditBalance <= 0;
      return true;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ErpFilterChip(
                    icon: Icons.local_shipping_outlined,
                    label:
                        'Supplier Payment Reminders Table (${allReminders.length})',
                    selected: _showSupplierTable,
                    onSelected: (_) => setState(() => _showSupplierTable = true),
                  ),
                  ErpFilterChip(
                    icon: Icons.credit_score_outlined,
                    label: 'Customer Credit Bills (${allCreditBills.length})',
                    selected: !_showSupplierTable,
                    onSelected: (_) =>
                        setState(() => _showSupplierTable = false),
                  ),
                ],
              ),
              if (_showSupplierTable)
                FilledButton.icon(
                  icon: const Icon(Icons.add_alarm),
                  label: const Text('Add Supplier Payment Reminder'),
                  onPressed: () => _showAddSupplierReminderDialog(context),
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
                'Status Filter:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              ErpFilterChip(
                label: 'All',
                selected: _statusFilter == 'all',
                onSelected: (_) => setState(() => _statusFilter = 'all'),
              ),
              ErpFilterChip(
                icon: Icons.schedule_rounded,
                label: 'Pending / Due',
                accentColor: const Color(0xFFD97706),
                selected: _statusFilter == 'pending',
                onSelected: (_) => setState(() => _statusFilter = 'pending'),
              ),
              ErpFilterChip(
                icon: Icons.check_circle_outline_rounded,
                label: 'Settled',
                accentColor: const Color(0xFF059669),
                selected: _statusFilter == 'settled',
                onSelected: (_) => setState(() => _statusFilter = 'settled'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _showSupplierTable
                ? _buildSupplierRemindersTable(context, store, filteredReminders)
                : _buildCustomerCreditBillsList(
                    context,
                    store,
                    filteredCreditBills,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupplierRemindersTable(
    BuildContext context,
    ErpStore store,
    List<SupplierPaymentReminder> reminders,
  ) {
    if (reminders.isEmpty) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE4E4E7)),
          ),
          child: const Text(
            'No supplier payment reminders match this filter.',
            style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4E4E7)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: const BoxDecoration(
              color: Color(0xFFF4F4F5),
              borderRadius: BorderRadius.vertical(top: Radius.circular(13)),
              border: Border(bottom: BorderSide(color: Color(0xFFE4E4E7))),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    'Supplier',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Stock Items',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Responsible',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Due Date',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Total (Rs.)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Balance Due',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Status / Action',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Rows
          Expanded(
            child: ListView.separated(
              itemCount: reminders.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: Color(0xFFE4E4E7)),
              itemBuilder: (context, index) {
                final rem = reminders[index];
                final dueStr = rem.dueDate.toString().substring(0, 10);
                return Material(
                  color: rem.isOverdue
                      ? const Color(0xFFFEF2F2)
                      : Colors.white,
                  child: InkWell(
                    onTap: () => _showSupplierPaymentsDialog(context, rem),
                    hoverColor: const Color(0xFFF7F7F8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        rem.supplierName.isEmpty
                                            ? 'Supplier'
                                            : rem.supplierName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ],
                                ),
                                if (rem.supplierPhone.isNotEmpty)
                                  Text(
                                    rem.supplierPhone,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              rem.itemsSummary,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              rem.responsiblePerson ?? '-',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.event_outlined,
                                  size: 15,
                                  color: rem.isOverdue
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    dueStr,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: rem.isOverdue
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF111114),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              'Rs. ${rem.totalAmountToPay.toStringAsFixed(0)}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              'Rs. ${rem.balanceDue.toStringAsFixed(0)}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: rem.isSettled
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFDC2626),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: rem.isSettled
                                  ? Wrap(
                                      spacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFECFDF5),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: const Color(0xFFA7F3D0),
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.check_circle_rounded,
                                                size: 14,
                                                color: Color(0xFF059669),
                                              ),
                                              SizedBox(width: 4),
                                              Text(
                                                'SETTLED',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF059669),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ErpButton(
                                          label: 'Bill',
                                          icon: Icons.receipt_long_rounded,
                                          variant: ErpButtonVariant.outline,
                                          compact: true,
                                          onPressed: () =>
                                              showSupplierPaymentBillDialog(
                                            context,
                                            reminder: rem,
                                            paidNow: 0,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Wrap(
                                      spacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (rem.paidAmount > 0)
                                          ErpButton(
                                            label: 'Bill',
                                            icon: Icons.receipt_long_rounded,
                                            variant: ErpButtonVariant.outline,
                                            compact: true,
                                            onPressed: () =>
                                                showSupplierPaymentBillDialog(
                                              context,
                                              reminder: rem,
                                              paidNow: 0,
                                            ),
                                          ),
                                        ErpButton(
                                          label: 'Pay / Settle',
                                          icon: Icons.payments_outlined,
                                          variant: ErpButtonVariant.primary,
                                          compact: true,
                                          onPressed: () =>
                                              _showPaySupplierDialog(
                                            context,
                                            rem,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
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

  Future<void> _showSupplierPaymentsDialog(
    BuildContext context,
    SupplierPaymentReminder rem,
  ) async {
    String fmtDateTime(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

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
                  Icons.storefront_outlined,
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
                      rem.supplierName.isEmpty
                          ? 'Supplier Payments'
                          : rem.supplierName,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111114),
                      ),
                    ),
                    Text(
                      '${rem.itemsSummary}${rem.supplierPhone.isNotEmpty ? ' • ${rem.supplierPhone}' : ''}',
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
                      child: _summaryStatBox(
                        'Total Payable',
                        'Rs. ${rem.totalAmountToPay.toStringAsFixed(0)}',
                        const Color(0xFF111114),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryStatBox(
                        'Total Paid',
                        'Rs. ${rem.paidAmount.toStringAsFixed(0)}',
                        const Color(0xFF059669),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryStatBox(
                        'Balance Due',
                        'Rs. ${rem.balanceDue.toStringAsFixed(0)}',
                        rem.isSettled
                            ? const Color(0xFF059669)
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Payment History',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 8),
                if (rem.payments.isEmpty && rem.paidAmount <= 0)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7F8),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE4E4E7)),
                    ),
                    child: const Text(
                      'No payments recorded yet for this supplier.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: rem.payments.isNotEmpty ? rem.payments.length : 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        if (rem.payments.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF7F7F8),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFE4E4E7)),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.payments_outlined,
                                  size: 18,
                                  color: Color(0xFFC4161C),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Rs. ${rem.paidAmount.toStringAsFixed(0)} Paid',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                      Text(
                                        'Responsible: ${rem.responsiblePerson ?? "-"}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ErpButton(
                                  label: 'Get Bill',
                                  icon: Icons.receipt_long_rounded,
                                  variant: ErpButtonVariant.outline,
                                  compact: true,
                                  onPressed: () =>
                                      showSupplierPaymentBillDialog(
                                    context,
                                    reminder: rem,
                                    paidNow: rem.paidAmount,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final entry = rem.payments[index];
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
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
                                      'Rs. ${entry.amount.toStringAsFixed(0)}',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF111114),
                                      ),
                                    ),
                                    Text(
                                      '${fmtDateTime(entry.paidAt)} • By ${entry.recordedBy}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ErpButton(
                                label: 'Get Bill',
                                icon: Icons.receipt_long_rounded,
                                variant: ErpButtonVariant.outline,
                                compact: true,
                                onPressed: () => showSupplierPaymentBillDialog(
                                  context,
                                  reminder: rem,
                                  paidNow: entry.amount,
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
          ),
          actions: [
            ErpButton(
              label: 'Close',
              variant: ErpButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx),
            ),
            if (rem.paidAmount > 0)
              ErpButton(
                label: 'Summary Bill',
                icon: Icons.receipt_long_rounded,
                variant: ErpButtonVariant.secondary,
                onPressed: () {
                  Navigator.pop(ctx);
                  showSupplierPaymentBillDialog(
                    context,
                    reminder: rem,
                    paidNow: 0,
                  );
                },
              ),
            if (!rem.isSettled)
              ErpButton(
                label: 'Pay / Settle',
                icon: Icons.payments_outlined,
                variant: ErpButtonVariant.primary,
                onPressed: () {
                  Navigator.pop(ctx);
                  _showPaySupplierDialog(context, rem);
                },
              ),
          ],
        );
      },
    );
  }

  Widget _summaryStatBox(String label, String value, Color valueColor) {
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

  Widget _buildCustomerCreditBillsList(
    BuildContext context,
    ErpStore store,
    List<SaleBill> creditBills,
  ) {
    if (creditBills.isEmpty) {
      return const Center(child: Text('No Customer Credit Bills recorded yet.'));
    }
    return ListView.builder(
      itemCount: creditBills.length,
      itemBuilder: (context, index) {
        final bill = creditBills[index];
        final isSettled = bill.creditBalance <= 0;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  isSettled ? Colors.green.shade100 : Colors.orange.shade100,
              child: Icon(
                isSettled ? Icons.check_circle : Icons.pending_actions,
                color: isSettled ? Colors.green : Colors.deepOrange,
              ),
            ),
            title: Text(
              '${bill.customerName ?? "Credit Customer"} (${bill.customerPhone ?? "No Phone"}) — ${bill.invoiceNo}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Bill Total: Rs. ${bill.grandTotal.toStringAsFixed(0)} | Paid: Rs. ${bill.paidAmount.toStringAsFixed(0)} | Due Date: ${bill.creditDueDate?.toString().substring(0, 10) ?? "-"}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Balance: Rs. ${bill.creditBalance.toStringAsFixed(0)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: isSettled ? Colors.green : Colors.red,
                  ),
                ),
                const SizedBox(width: 10),
                if (!isSettled)
                  FilledButton.tonal(
                    onPressed: () =>
                        _showSettleCustomerCreditDialog(context, bill),
                    child: const Text('Receive Payment'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showPaySupplierDialog(
    BuildContext context,
    SupplierPaymentReminder rem,
  ) async {
    final amountCtrl = TextEditingController(
      text: rem.balanceDue.toStringAsFixed(0),
    );
    String? errorText;
    var submitted = false;
    await showDialog<void>(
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
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pay & Settle Supplier',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111114),
                    ),
                  ),
                  Text(
                    rem.supplierName.isEmpty ? 'Supplier' : rem.supplierName,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE4E4E7)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rem.itemsSummary,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total: Rs. ${rem.totalAmountToPay.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              Text(
                                'Balance Due: Rs. ${rem.balanceDue.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Payment Amount',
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
                  label: 'Pay & Generate Bill',
                  icon: Icons.receipt_long_rounded,
                  variant: ErpButtonVariant.primary,
                  onPressed: () {
                    if (submitted) return;
                    final amt = double.tryParse(amountCtrl.text.trim());
                    if (amt == null ||
                        !amt.isFinite ||
                        amt <= 0 ||
                        amt > rem.balanceDue + 0.001) {
                      setDialogState(() {
                        errorText =
                            'Enter an amount between Rs. 1 and Rs. ${rem.balanceDue.toStringAsFixed(0)}.';
                      });
                      return;
                    }
                    submitted = true;
                    widget.store.recordSupplierPayment(rem.id, amt);
                    final updated = widget.store.supplierReminders.firstWhere(
                      (s) => s.id == rem.id,
                      orElse: () => rem.copyWith(
                        paidAmount: (rem.paidAmount + amt)
                            .clamp(0.0, rem.totalAmountToPay),
                        isSettled:
                            (rem.paidAmount + amt) >= rem.totalAmountToPay,
                      ),
                    );
                    Navigator.pop(ctx);
                    showSupplierPaymentBillDialog(
                      context,
                      reminder: updated,
                      paidNow: amt,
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

  Future<void> _showSettleCustomerCreditDialog(
    BuildContext context,
    SaleBill bill,
  ) async {
    final amountCtrl = TextEditingController(
      text: bill.creditBalance.toStringAsFixed(0),
    );
    String? errorText;
    var submitted = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Receive Credit Payment — ${bill.invoiceNo}'),
              content: TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Received Amount',
                  prefixText: 'Rs. ',
                  errorText: errorText,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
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
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save Receipt'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showAddSupplierReminderDialog(BuildContext context) async {
    final supCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final itemsCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final personCtrl = TextEditingController(text: widget.store.currentUserName);
    DateTime due = DateTime.now().add(const Duration(days: 14));

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Add Supplier Payment Reminder'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: supCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supplier Name',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supplier Phone',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: itemsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Stock Items Purchased',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Amount to Pay (Rs.)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: personCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Responsible Person',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Due Date: ${due.toString().substring(0, 10)}'),
                        TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: due,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365),
                              ),
                            );
                            if (picked != null) {
                              setDialogState(() => due = picked);
                            }
                          },
                          child: const Text('Pick Date'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (supCtrl.text.trim().isEmpty) return;
                    widget.store.addSupplierReminder(
                      supplierName: supCtrl.text.trim(),
                      supplierPhone: phoneCtrl.text.trim(),
                      itemsSummary: itemsCtrl.text.trim(),
                      totalAmountToPay:
                          double.tryParse(amountCtrl.text.trim()) ?? 0,
                      dueDate: due,
                      responsiblePerson: personCtrl.text.trim(),
                    );
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save Reminder'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
