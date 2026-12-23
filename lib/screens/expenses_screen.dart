import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';
import '../state/erp_store.dart';
import '../widgets/erp_button.dart';

enum ExpenseTimeFilter { today, thisWeek, thisMonth, all, custom }

class ExpensesScreen extends StatefulWidget {
  final ErpStore store;

  const ExpensesScreen({super.key, required this.store});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  ExpenseTimeFilter _timeFilter = ExpenseTimeFilter.today;
  DateTimeRange? _customRange;
  String _selectedCategory = 'All';
  String _search = '';

  ErpStore get store => widget.store;

  String _fmtDate(DateTime d) {
    final l = d.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  String _fmtMoney(double value) {
    final neg = value < 0;
    final raw = value.abs().round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final posFromRight = raw.length - i;
      if (i > 0 && posFromRight % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    return '${neg ? '-' : ''}Rs. ${buf.toString()}';
  }

  bool _matchesTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    switch (_timeFilter) {
      case ExpenseTimeFilter.today:
        return local.year == now.year &&
            local.month == now.month &&
            local.day == now.day;
      case ExpenseTimeFilter.thisWeek:
        final weekStart = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(Duration(days: now.weekday - 1));
        return !local.isBefore(weekStart);
      case ExpenseTimeFilter.thisMonth:
        return local.year == now.year && local.month == now.month;
      case ExpenseTimeFilter.custom:
        final range = _customRange;
        if (range == null) return true;
        final start = DateTime(
          range.start.year,
          range.start.month,
          range.start.day,
        );
        final end = DateTime(
          range.end.year,
          range.end.month,
          range.end.day,
          23,
          59,
          59,
        );
        return !local.isBefore(start) && !local.isAfter(end);
      case ExpenseTimeFilter.all:
        return true;
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2022),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _timeFilter = ExpenseTimeFilter.custom;
      });
    }
  }

  Future<void> _showAddExpenseDialog() async {
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String category = ShopExpense.defaultCategories.first;
    DateTime selectedDate = DateTime.now();
    String? errorText;
    var submitting = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            void submit() {
              if (submitting) return;
              final title = titleCtrl.text.trim();
              final amount = double.tryParse(
                amountCtrl.text.trim().replaceAll(',', ''),
              );
              if (title.isEmpty) {
                setDialogState(() => errorText = 'Enter expense description.');
                return;
              }
              if (amount == null || !amount.isFinite || amount <= 0) {
                setDialogState(
                  () => errorText = 'Enter a valid amount greater than Rs. 0.',
                );
                return;
              }
              submitting = true;
              store.addExpense(
                title: title,
                category: category,
                amount: amount,
                date: selectedDate,
                note: noteCtrl.text.trim(),
              );
              Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Recorded expense "$title" (${_fmtMoney(amount)}). Net profit updated!',
                    ),
                  ),
                );
              }
            }

            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: const Row(
                children: [
                  Icon(Icons.receipt_long_rounded, color: Color(0xFFC4161C)),
                  SizedBox(width: 10),
                  Text(
                    'Record Daily Shop Expense',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Expense Category',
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
                          for (final cat in ShopExpense.defaultCategories)
                            ChoiceChip(
                              label: Text(
                                cat,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              selected: category == cat,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  setDialogState(() => category = cat),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: titleCtrl,
                        autofocus: true,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'Expense Description *',
                          hintText: 'e.g. Lorry unloading, Staff tea, CEB bill',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: amountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => submit(),
                              decoration: InputDecoration(
                                labelText: 'Amount (Rs.) *',
                                prefixText: 'Rs. ',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                            ),
                            label: Text(_fmtDate(selectedDate)),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: selectedDate,
                                firstDate: DateTime(2022),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 30),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  selectedDate = DateTime(
                                    picked.year,
                                    picked.month,
                                    picked.day,
                                    DateTime.now().hour,
                                    DateTime.now().minute,
                                  );
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: noteCtrl,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => submit(),
                        decoration: InputDecoration(
                          labelText: 'Note / Bill Ref (Optional)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          errorText!,
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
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
                FilledButton.icon(
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Save Expense'),
                  onPressed: submit,
                ),
              ],
            );
          },
        ),
      );
    } finally {
      titleCtrl.dispose();
      amountCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _confirmDelete(ShopExpense exp) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: Text(
          'Remove "${exp.title}" (${_fmtMoney(exp.amount)}) on ${_fmtDate(exp.date)}? Net profit will update automatically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      store.deleteExpense(exp.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allVisible = store.visibleExpenses;
    final q = _search.trim().toLowerCase();
    final filtered = allVisible.where((e) {
      if (!_matchesTime(e.date)) return false;
      if (_selectedCategory != 'All' && e.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          e.note.toLowerCase().contains(q) ||
          e.recordedBy.toLowerCase().contains(q);
    }).toList();

    final filteredSum = filtered.fold<double>(0.0, (s, e) => s + e.amount);

    return Container(
      color: const Color(0xFFF7F7F8),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Shop Expenses & Net Profit',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111114),
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Mark daily expenses (transport, electricity, rent, tea, salaries) to calculate true Net Profit automatically.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  ErpButton(
                    label: 'Record Daily Expense',
                    icon: Icons.add_rounded,
                    variant: ErpButtonVariant.primary,
                    onPressed: _showAddExpenseDialog,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  _summaryCard(
                    title: "Today's Expenses",
                    value: _fmtMoney(store.todayExpenses),
                    sub: 'Deducted from today net profit',
                    color: const Color(0xFFDC2626),
                  ),
                  _summaryCard(
                    title: 'This Month Expenses',
                    value: _fmtMoney(store.thisMonthExpenses),
                    sub: 'Current month total spend',
                    color: const Color(0xFFD97706),
                  ),
                  _summaryCard(
                    title: 'Gross Profit (Before Expenses)',
                    value: _fmtMoney(store.grossProfit),
                    sub: 'Sales ${_fmtMoney(store.totalSalesRevenue)} − COGS',
                    color: const Color(0xFF0284C7),
                  ),
                  _summaryCard(
                    title: 'True Net Profit (After Expenses)',
                    value: _fmtMoney(store.netProfit),
                    sub: 'Total Expenses: ${_fmtMoney(store.totalExpenses)}',
                    color: store.netProfit >= 0
                        ? const Color(0xFF059669)
                        : const Color(0xFFB91C1C),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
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
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 280,
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v),
                            decoration: InputDecoration(
                              hintText: 'Search expense description or note...',
                              prefixIcon: const Icon(Icons.search_rounded),
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        for (final entry in const [
                          (ExpenseTimeFilter.today, 'Today'),
                          (ExpenseTimeFilter.thisWeek, 'This Week'),
                          (ExpenseTimeFilter.thisMonth, 'This Month'),
                          (ExpenseTimeFilter.all, 'All Time'),
                        ])
                          ChoiceChip(
                            label: Text(entry.$2),
                            selected: _timeFilter == entry.$1,
                            onSelected: (_) =>
                                setState(() => _timeFilter = entry.$1),
                          ),
                        ActionChip(
                          avatar: const Icon(
                            Icons.date_range_rounded,
                            size: 16,
                          ),
                          label: Text(
                            _timeFilter == ExpenseTimeFilter.custom &&
                                    _customRange != null
                                ? '${_fmtDate(_customRange!.start)} -> ${_fmtDate(_customRange!.end)}'
                                : 'Custom Date',
                          ),
                          onPressed: _pickCustomRange,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in [
                            'All',
                            ...ShopExpense.defaultCategories,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                label: Text(
                                  cat,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: _selectedCategory == cat,
                                onSelected: (_) =>
                                    setState(() => _selectedCategory = cat),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Showing ${filtered.length} expense(s)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  Text(
                    'Filtered Total: ${_fmtMoney(filteredSum)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE4E4E7)),
                          ),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 42,
                                color: Color(0xFF94A3B8),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'No expenses recorded for this period',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Click "Record Daily Expense" above to log transport, tea, electricity, rent, or salaries.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE4E4E7)),
                        ),
                        child: ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1, color: Color(0xFFE4E4E7)),
                          itemBuilder: (context, idx) {
                            final exp = filtered[idx];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.payments_outlined,
                                  color: Color(0xFFDC2626),
                                  size: 20,
                                ),
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      exp.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      exp.category,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF334155),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Text(
                                '${_fmtDate(exp.date)} • By: ${exp.recordedBy}'
                                '${exp.note.isNotEmpty ? ' • ${exp.note}' : ''}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '-${_fmtMoney(exp.amount)}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Delete expense',
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      color: Color(0xFF94A3B8),
                                    ),
                                    onPressed: () => _confirmDelete(exp),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required String sub,
    required Color color,
  }) {
    return Container(
      width: 290,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4E4E7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            sub,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }
}
