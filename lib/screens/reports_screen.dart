import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/erp_models.dart';
import '../state/erp_store.dart';

class ReportsScreen extends StatefulWidget {
  final ErpStore store;

  const ReportsScreen({super.key, required this.store});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _selectedReport = 'sales';
  bool _isExporting = false;

  static const _reports = <String, String>{
    'sales': 'Sales & invoices',
    'profitLoss': 'Profit & loss (with expenses)',
    'expenses': 'Daily shop expenses',
    'inventory': 'Inventory valuation',
    'lowStock': 'Low stock',
    'credits': 'Customer credit',
    'payables': 'Supplier payables',
    'returns': 'Returns & refunds',
    'customers': 'Customers',
    'packages': 'Custom packages',
  };

  ErpStore get store => widget.store;

  String _money(num value) => value.toStringAsFixed(2);

  String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  ({List<String> headers, List<List<String>> rows}) _dataFor(String report) {
    switch (report) {
      case 'sales':
        final rows = store.dashboardBills
            .map(
              (bill) => <String>[
                bill.invoiceNo,
                _date(bill.createdAt),
                bill.customerName ?? 'Walk-in Customer',
                bill.status.name,
                _money(bill.grandTotal),
                _money(bill.paidAmount),
                _money(bill.creditBalance),
                _money(store.billDiscountTotal(bill)),
              ],
            )
            .toList();
        return (
          headers: const [
            'Invoice',
            'Date',
            'Customer',
            'Status',
            'Total (Rs.)',
            'Paid (Rs.)',
            'Balance (Rs.)',
            'Discount (Rs.)',
          ],
          rows: rows,
        );
      case 'profitLoss':
        return (
          headers: const ['Metric', 'Amount (Rs.)', 'Notes'],
          rows: [
            [
              'Gross Sales (Before Discounts)',
              _money(store.grossSalesBeforeDiscounts),
              '${store.completedBills.length} completed bill(s)',
            ],
            [
              'Total Discounts Given',
              '-${_money(store.totalDiscountsGiven)}',
              'Line + bill discounts',
            ],
            [
              'Total Net Revenue',
              _money(store.totalSalesRevenue),
              'After discounts & returns',
            ],
            [
              'Cost of Goods Sold (COGS)',
              '-${_money(store.totalCostOfGoodsSold)}',
              'Batch purchase cost',
            ],
            [
              'Damaged Return Loss',
              '-${_money(store.totalDamageLoss)}',
              'Unusable returned goods',
            ],
            [
              'Gross Profit (Before Expenses)',
              _money(store.grossProfit),
              '${store.grossMarginPercent.toStringAsFixed(1)}% gross margin',
            ],
            [
              'Total Daily Shop Expenses',
              '-${_money(store.totalExpenses)}',
              '${store.visibleExpenses.length} expense record(s) (Today: Rs. ${_money(store.todayExpenses)})',
            ],
            [
              'TRUE NET PROFIT (After Expenses)',
              _money(store.netProfit),
              '${store.profitMarginPercent.toStringAsFixed(1)}% net margin',
            ],
          ],
        );
      case 'expenses':
        return (
          headers: const [
            'Date',
            'Category',
            'Description',
            'Amount (Rs.)',
            'Recorded by',
            'Note',
          ],
          rows: store.visibleExpenses
              .map(
                (exp) => [
                  _date(exp.date),
                  exp.category,
                  exp.title,
                  _money(exp.amount),
                  exp.recordedBy,
                  exp.note,
                ],
              )
              .toList(),
        );
      case 'inventory':
        final rows = <List<String>>[
          ...store.products.map((product) {
            final shownQty = store.stockQuantityForDisplay(product.stockQty);
            final costVal = store.stockCostValueForProducts([product]);
            final retailVal = store.stockRetailValueForProducts([product]);
            return [
              product.sku,
              product.name,
              product.category.name,
              '$shownQty',
              _money(product.costPrice),
              _money(product.effectiveUnitPrice),
              _money(costVal),
              _money(retailVal),
            ];
          }),
          [
            'TOTAL-TILES',
            'TILES SUBTOTAL (${store.tileProductCount} items)',
            'tile',
            '${store.tileStockPieces}',
            '-',
            '-',
            _money(store.tileStockCostValue),
            _money(store.tileStockRetailValue),
          ],
          [
            'TOTAL-OTHER',
            'BATHWARE & HARDWARE SUBTOTAL (${store.otherProductCount} items)',
            'other',
            '${store.otherStockPieces}',
            '-',
            '-',
            _money(store.otherStockCostValue),
            _money(store.otherStockRetailValue),
          ],
          [
            'GRAND-TOTAL',
            'TOTAL STOCK VALUE (${store.products.length} items)',
            'all',
            '${store.totalStockPieces}',
            '-',
            '-',
            _money(store.inventoryCostValue),
            _money(store.inventoryRetailValue),
          ],
        ];
        return (
          headers: const [
            'SKU',
            'Product',
            'Category',
            'On hand',
            'Cost (Rs.)',
            'Retail (Rs.)',
            'Cost value (Rs.)',
            'Retail value (Rs.)',
          ],
          rows: rows,
        );
      case 'lowStock':
        final products = store.lowStockProducts;
        return (
          headers: const [
            'SKU',
            'Product',
            'On hand',
            'Minimum level',
            'Location',
          ],
          rows: products
              .map(
                (product) => [
                  product.sku,
                  product.name,
                  '${store.stockQuantityForDisplay(product.stockQty)}',
                  '${product.minStockLevel}',
                  product.location,
                ],
              )
              .toList(),
        );
      case 'credits':
        final bills = store.dashboardBills.where(
          (bill) =>
              bill.isCreditBill &&
              bill.status == BillStatus.completed &&
              bill.creditBalance > 0,
        );
        return (
          headers: const [
            'Invoice',
            'Customer',
            'Due date',
            'Original total (Rs.)',
            'Paid (Rs.)',
            'Outstanding (Rs.)',
          ],
          rows: bills
              .map(
                (bill) => [
                  bill.invoiceNo,
                  bill.customerName ?? 'Walk-in Customer',
                  bill.creditDueDate == null ? '-' : _date(bill.creditDueDate!),
                  _money(bill.grandTotal),
                  _money(bill.paidAmount),
                  _money(bill.creditBalance),
                ],
              )
              .toList(),
        );
      case 'payables':
        final reminders = store.supplierReminders;
        return (
          headers: const [
            'Supplier',
            'Phone',
            'Purchase date',
            'Due date',
            'Items',
            'Total (Rs.)',
            'Paid (Rs.)',
            'Balance (Rs.)',
            'Status',
          ],
          rows: reminders
              .map(
                (item) => [
                  item.supplierName,
                  item.supplierPhone,
                  _date(item.purchaseDate),
                  _date(item.dueDate),
                  item.itemsSummary,
                  _money(item.totalAmountToPay),
                  _money(item.paidAmount),
                  _money(item.balanceDue),
                  item.isSettled
                      ? 'Settled'
                      : (item.isOverdue ? 'Overdue' : 'Open'),
                ],
              )
              .toList(),
        );
      case 'returns':
        final rows = <List<String>>[];
        for (final bill in store.dashboardBills) {
          for (final returned in bill.returns) {
            rows.add([
              bill.invoiceNo,
              _date(returned.returnedAt),
              returned.processedBy,
              returned.reason,
              '${returned.items.fold<int>(0, (sum, item) => sum + item.quantity)}',
              _money(returned.totalRefund),
            ]);
          }
        }
        return (
          headers: const [
            'Invoice',
            'Return date',
            'Processed by',
            'Reason',
            'Quantity',
            'Refund (Rs.)',
          ],
          rows: rows,
        );
      case 'customers':
        return (
          headers: const ['Name', 'Phone', 'Address', 'Discount', 'Registered'],
          rows: store.customers
              .map(
                (customer) => [
                  customer.name,
                  customer.phone,
                  customer.address ?? '',
                  customer.discountSummary,
                  _date(customer.createdAt),
                ],
              )
              .toList(),
        );
      case 'packages':
        return (
          headers: const [
            'Code',
            'Package',
            'Description',
            'Items',
            'Package price (Rs.)',
          ],
          rows: store.packages
              .map(
                (item) => [
                  item.code,
                  item.name,
                  item.description,
                  '${item.items.length}',
                  _money(item.packagePrice),
                ],
              )
              .toList(),
        );
      default:
        return (headers: const [], rows: const []);
    }
  }

  String _csvCell(String value) => '"${value.replaceAll('"', '""')}"';

  String _csvFor(String key) {
    final data = _dataFor(key);
    return [
      data.headers.map(_csvCell).join(','),
      ...data.rows.map((row) => row.map(_csvCell).join(',')),
    ].join('\n');
  }

  String _allCsv() => _reports.entries
      .map((entry) => '${_csvCell(entry.value)}\n${_csvFor(entry.key)}')
      .join('\n\n');

  Future<void> _downloadCsv({required bool all}) async {
    await _download(
      all: all,
      extension: 'csv',
      mimeType: MimeType.csv,
      bytes: Uint8List.fromList(
        utf8.encode(all ? _allCsv() : _csvFor(_selectedReport)),
      ),
    );
  }

  Future<void> _downloadPdf({required bool all}) async {
    final document = pw.Document();
    final selected = all
        ? _reports.entries.toList()
        : [
            _reports.entries.firstWhere(
              (entry) => entry.key == _selectedReport,
            ),
          ];
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text(
            all
                ? 'Star Global Ceramic — All Reports'
                : 'Star Global Ceramic — ${_reports[_selectedReport]}',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 5),
          pw.Text('Generated ${_date(DateTime.now())}'),
          pw.SizedBox(height: 18),
          for (final entry in selected) ...[
            if (all)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 14, bottom: 8),
                child: pw.Text(
                  entry.value,
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            _pdfTable(_dataFor(entry.key)),
          ],
        ],
      ),
    );
    await _download(
      all: all,
      extension: 'pdf',
      mimeType: MimeType.pdf,
      bytes: Uint8List.fromList(await document.save()),
    );
  }

  pw.Widget _pdfTable(({List<String> headers, List<List<String>> rows}) data) {
    if (data.rows.isEmpty) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 10),
        child: pw.Text('No records.'),
      );
    }
    return pw.TableHelper.fromTextArray(
      headers: data.headers,
      data: data.rows,
      headerStyle: pw.TextStyle(
        color: PdfColors.white,
        fontSize: 8,
        fontWeight: pw.FontWeight.bold,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey800),
      cellStyle: const pw.TextStyle(fontSize: 7),
      cellPadding: const pw.EdgeInsets.all(5),
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    );
  }

  Future<void> _download({
    required bool all,
    required String extension,
    required MimeType mimeType,
    required Uint8List bytes,
  }) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final reportName = all ? 'all_reports' : _selectedReport;
      final savedPath = await FileSaver.instance.saveAs(
        name: 'star_global_ceramic_$reportName',
        bytes: bytes,
        fileExtension: extension,
        mimeType: mimeType,
        dialogTitle:
            'Save ${all ? 'all reports' : _reports[_selectedReport]} as ${extension.toUpperCase()}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedPath == null
                ? 'Download cancelled.'
                : 'Report saved: $savedPath',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save report: $error')));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _dataFor(_selectedReport);
    final totalRows = data.rows.length;
    return Container(
      color: const Color(0xFFF5F7FA),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reports',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111114),
                ),
              ),
              SizedBox(height: 3),
              Text(
                'Review and download your business reports.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
            ],
          ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isExporting
                        ? null
                        : () => _downloadCsv(all: true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF334155),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('All reports CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isExporting
                        ? null
                        : () => _downloadPdf(all: true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF334155),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('All reports PDF'),
                  ),
                ],
              ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _summary(
                'Sales revenue',
                'Rs. ${store.totalSalesRevenue.toStringAsFixed(0)}',
                Icons.payments_outlined,
                const Color(0xFF526174),
              ),
              _summary(
                'Inventory items',
                '${store.products.length}',
                Icons.inventory_2_outlined,
                const Color(0xFF526174),
              ),
              _summary(
                'Low stock',
                '${store.lowStockProducts.length}',
                Icons.warning_amber_rounded,
                const Color(0xFF526174),
              ),
              _summary(
                'Open payables',
                'Rs. ${store.totalSupplierPayablePending.toStringAsFixed(0)}',
                Icons.account_balance_wallet_outlined,
                const Color(0xFF526174),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFE4E4E7)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedReport,
                          decoration: const InputDecoration(
                            labelText: 'Select report',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: _reports.entries
                              .map(
                                (entry) => DropdownMenuItem(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setState(
                            () => _selectedReport = value ?? 'sales',
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isExporting
                            ? null
                            : () => _downloadCsv(all: false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF334155),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Download CSV'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isExporting
                            ? null
                            : () => _downloadPdf(all: false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF334155),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Download PDF'),
                      ),
                      Text(
                        '$totalRows rows',
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (data.rows.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 44),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.inbox_outlined,
                            size: 36,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No ${_reports[_selectedReport]!.toLowerCase()} data available.',
                            style: const TextStyle(color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: const WidgetStatePropertyAll(
                          Color(0xFFEEF1F5),
                        ),
                        columns: data.headers
                            .map(
                              (header) => DataColumn(
                                label: Text(
                                  header,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        rows: data.rows.map((row) {
                          return DataRow(
                            cells: row.map((cell) {
                              return DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 220,
                                  ),
                                  child: Text(
                                    cell,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        }).toList(),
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

  Widget _summary(String title, String value, IconData icon, Color color) =>
      Container(
        width: 245,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0xFFE4E4E7)),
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
                    title,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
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
