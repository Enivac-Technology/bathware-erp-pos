import 'package:material_ui/material_ui.dart';

import '../state/erp_store.dart';

class ReturnsScreen extends StatefulWidget {
  final ErpStore store;
  const ReturnsScreen({super.key, required this.store});

  @override
  State<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends State<ReturnsScreen> {
  String _search = '';
  bool _damagedOnly = false;

  String _date(DateTime value) {
    final date = value.toLocal();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.trim().toLowerCase();
    final rows = widget.store.returnHistory.where((row) {
      if (_damagedOnly && !row.record.items.any((item) => item.isDamaged))
        return false;
      return query.isEmpty ||
          row.bill.invoiceNo.toLowerCase().contains(query) ||
          (row.bill.customerName ?? '').toLowerCase().contains(query) ||
          row.record.reason.toLowerCase().contains(query) ||
          row.record.items.any(
            (item) =>
                item.name.toLowerCase().contains(query) ||
                item.sku.toLowerCase().contains(query),
          );
    }).toList();
    final refund = rows.fold<double>(
      0,
      (sum, row) => sum + row.record.totalRefund,
    );
    final loss = rows.fold<double>(
      0,
      (sum, row) => sum + row.record.damageLoss,
    );
    return ColoredBox(
      color: const Color(0xFFF7F7F8),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Returns & Damage Loss',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Returns reduce sales income. Usable items return to stock; damaged / expired items are recorded as a loss at cost price.',
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              _summary('Return records', '${rows.length}'),
              _summary(
                'Sales refunded / reversed',
                'Rs. ${refund.toStringAsFixed(2)}',
              ),
              _summary(
                'Damage / expiry loss at cost',
                'Rs. ${loss.toStringAsFixed(2)}',
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 340,
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search invoice, customer or product',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) => setState(() => _search = value),
                ),
              ),
              FilterChip(
                label: const Text('Damaged / expired only'),
                selected: _damagedOnly,
                onSelected: (value) => setState(() => _damagedOnly = value),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No returns found.'),
            ),
          for (final row in rows)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 20,
                      runSpacing: 8,
                      children: [
                        Text(
                          row.bill.invoiceNo,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(_date(row.record.returnedAt)),
                        Text('Processed by: ${row.record.processedBy}'),
                        Text(
                          'Refund: Rs. ${row.record.totalRefund.toStringAsFixed(2)}',
                        ),
                        Text(
                          'Damage loss: Rs. ${row.record.damageLoss.toStringAsFixed(2)}',
                          style: const TextStyle(color: Color(0xFFDC2626)),
                        ),
                      ],
                    ),
                    if (row.bill.customerName?.isNotEmpty == true)
                      Text('Customer: ${row.bill.customerName}'),
                    Text('Reason: ${row.record.reason}'),
                    const Divider(),
                    for (final item in row.record.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(
                          spacing: 20,
                          runSpacing: 6,
                          children: [
                            SizedBox(
                              width: 280,
                              child: Text(
                                '${item.name} (${item.sku})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text('Qty: ${item.quantity}'),
                            Text(
                              item.isDamaged
                                  ? 'Damaged / expired — not restocked'
                                  : 'Usable — returned to stock',
                              style: TextStyle(
                                color: item.isDamaged
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF059669),
                              ),
                            ),
                            Text(
                              'Refund: Rs. ${item.refundAmount.toStringAsFixed(2)}',
                            ),
                            if (item.isDamaged)
                              Text(
                                'Loss at cost: Rs. ${item.damageLoss.toStringAsFixed(2)}',
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summary(String label, String value) => Container(
    width: 270,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE4E4E7)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFF64748B))),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}
