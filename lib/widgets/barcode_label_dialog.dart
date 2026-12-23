import '../screens/settings_screen.dart';
import '../services/invoice_settings_service.dart';
export '../services/invoice_settings_service.dart' show InvoiceLetterheadConfig;

import 'package:bathware_shop_erp/widgets/erp_button.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import '../services/ebill_share_service.dart';
import '../services/invoice_print_service.dart';
import '../services/label_print_service.dart';
import '../state/erp_store.dart';
import '../theme/brand_theme.dart';

/// Render the same valid Code 128 bars used in the printed PDF.
class BarcodeBarsPainter extends CustomPainter {
  final String data;

  BarcodeBarsPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    for (final element in pw.Barcode.code128().make(
      data,
      width: size.width - 12,
      height: size.height,
      drawText: false,
    )) {
      if (element is pw.BarcodeBar && element.black) {
        canvas.drawRect(
          Rect.fromLTWH(
            element.left + 6,
            element.top,
            element.width,
            element.height,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant BarcodeBarsPainter oldDelegate) =>
      oldDelegate.data != data;
}

/// Dialog for Requirement 1 & 3:
/// - Box Label Printing (shows Box Barcode + how many tags/items inside the box)
/// - Sequential Label Printing (prints sequential labels 001, 002, 003 side-by-side)
Future<void> showLabelPrinterDialog(
  BuildContext context, {
  required ProductItem product,
  ErpStore? store,
  int initialCount = 3,
  bool defaultBoxMode = false,
  String? initialBatchId,
  ValueChanged<int>? onLabelsPrinted,
}) async {
  int labelCount = initialCount.clamp(1, 50);
  bool isBoxLabelMode = defaultBoxMode || product.itemsPerBox > 1;
  final int startSeq = product.lastLabelSequence + 1;
  var selectedBatch =
      product.batches.where((b) => b.id == initialBatchId).firstOrNull ??
      product.batches.where((b) => b.quantity > 0).firstOrNull ??
      product.batches.first;
  bool isPrinting = false;
  bool isSendingRemote = false;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final useCashierRemotePrint =
              store != null &&
              (!StationPrinterConfig.isPrinterTerminal ||
                  (store.currentRole == UserRole.admin &&
                      StationPrinterConfig.defaultPrinterName.isEmpty &&
                      StationPrinterConfig.defaultLabelPrinterName.isEmpty &&
                      store.hasOnlineCashierPrinter));

          Future<void> printLabelsLocally(int count) async {
            if (isPrinting || isSendingRemote) return;
            setState(() => isPrinting = true);
            try {
              final printer = await _selectPrinter(ctx, labels: true);
              if (printer == null || !ctx.mounted) return;
              final accepted = await LabelPrintService.printLabels(
                printer: printer,
                product: product,
                batch: selectedBatch,
                count: count,
                startSequence: startSeq,
                boxMode: isBoxLabelMode,
              );
              if (!ctx.mounted) return;
              if (!accepted) {
                setState(() => isPrinting = false);
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Labels were not printed. You can try again.',
                    ),
                  ),
                );
                return;
              }
              onLabelsPrinted?.call(count);
              Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '$count label(s) submitted to the ${printer.name} print queue.',
                    ),
                  ),
                );
              }
            } catch (error) {
              if (!ctx.mounted) return;
              setState(() => isPrinting = false);
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(content: Text('Could not print labels. $error')),
              );
            } finally {
              if (ctx.mounted) setState(() => isPrinting = false);
            }
          }

          Future<void> sendLabelsToCashier(int count) async {
            if (store == null || isPrinting || isSendingRemote) return;
            setState(() => isSendingRemote = true);
            try {
              await store.sendLabelsToCashierPrinter(
                product: product,
                batch: selectedBatch,
                count: count,
                startSequence: startSeq,
                boxMode: isBoxLabelMode,
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '$count label(s) for ${product.sku} sent to Cashier printer queue.',
                    ),
                  ),
                );
              }
            } catch (error) {
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(content: Text('Could not send labels to Cashier: $error')),
              );
            } finally {
              if (ctx.mounted) setState(() => isSendingRemote = false);
            }
          }

          final isBusy = isPrinting || isSendingRemote;

          return PopScope(
            canPop: !isBusy,
            child: AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.print, color: Color(0xFFC4161C)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Sequential & Box Label Printer — ${product.displayName}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 720,
                height: 500,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Controls bar
                    DropdownButtonFormField<String>(
                      initialValue: selectedBatch.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Stock Batch',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final batch in product.batches)
                          DropdownMenuItem(
                            value: batch.id,
                            child: Text(
                              store != null && store.shouldHideExactStock
                                  ? '${batch.label} | Rs. ${batch.sellingPrice.toStringAsFixed(2)}'
                                  : '${batch.label} | ${store != null ? store.stockQuantityForDisplay(batch.quantity) : batch.quantity} pcs | Rs. ${batch.sellingPrice.toStringAsFixed(2)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: isBusy
                          ? null
                          : (value) => setState(() {
                              selectedBatch = product.batches.firstWhere(
                                (b) => b.id == value,
                              );
                            }),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${LabelPrintService.sizeDescription} labels • Test prints one label',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 210,
                          child: DropdownButtonFormField<StockLabelSize>(
                            initialValue: InvoiceLetterheadConfig.labelSize,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Label Size',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                            items: [
                              for (final size in StockLabelSize.values)
                                DropdownMenuItem(
                                  value: size,
                                  child: Text(
                                    size.description,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                            ],
                            onChanged: isBusy
                                ? null
                                : (value) async {
                                    if (value == null) return;
                                    await InvoiceLetterheadConfig.save(
                                      InvoiceLetterheadConfig.current,
                                      stockLabelSize: value,
                                    );
                                    store?.notifySettingsChanged();
                                    if (ctx.mounted) setState(() {});
                                  },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFC4161C).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFC4161C).withValues(alpha: 0.2),
                        ),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            label: const Text(
                              'Sequential Item Labels (1, 2, 3...)',
                            ),
                            selected: !isBoxLabelMode,
                            onSelected: isPrinting
                                ? null
                                : (_) => setState(() => isBoxLabelMode = false),
                          ),
                          ChoiceChip(
                            label: Text(
                              'Box Label (${product.itemsPerBox} Items / Box)',
                            ),
                            selected: isBoxLabelMode,
                            onSelected: isPrinting
                                ? null
                                : (_) => setState(() => isBoxLabelMode = true),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Labels Count: '),
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: !isPrinting && labelCount > 1
                                    ? () => setState(() => labelCount--)
                                    : null,
                              ),
                              Text(
                                '$labelCount',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: !isPrinting && labelCount < 50
                                    ? () => setState(() => labelCount++)
                                    : null,
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final preset in const [1, 5, 10, 20, 50])
                                ActionChip(
                                  label: Text(
                                    '$preset',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: labelCount == preset
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: labelCount == preset
                                          ? Colors.white
                                          : const Color(0xFF18181B),
                                    ),
                                  ),
                                  backgroundColor: labelCount == preset
                                      ? const Color(0xFFC4161C)
                                      : Colors.white,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: isPrinting
                                      ? null
                                      : () =>
                                            setState(() => labelCount = preset),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isBoxLabelMode
                          ? 'Previewing $labelCount Box Label(s) — Shows Box Capacity (${product.itemsPerBox} Tags/Items per Box) & Warehouse Location:'
                          : 'Previewing $labelCount Sequential Sticker Labels (Side-by-Side Roll Layout):',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: List.generate(labelCount, (index) {
                              final seqNum = (startSeq + index)
                                  .toString()
                                  .padLeft(4, '0');
                              final codeText = product.stockLabelCode(
                                selectedBatch,
                                startSeq + index,
                                box: isBoxLabelMode,
                              );
                                return Container(
                                  width: 230,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: Colors.black87,
                                      width: 1.2,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black12,
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              product.displayName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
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
                                              color: isBoxLabelMode
                                                  ? Colors.deepOrange.shade700
                                                  : const Color(0xFF111827),
                                              borderRadius: BorderRadius.circular(
                                                4,
                                              ),
                                            ),
                                            child: Text(
                                              isBoxLabelMode
                                                  ? 'BOX: ${product.itemsPerBox} PCS'
                                                  : 'ITEM #$seqNum',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      const Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: Colors.black87,
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            'Rs.${selectedBatch.sellingPrice.toStringAsFixed(2)}/pc',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              selectedBatch.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.right,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                color: Colors.grey.shade700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (product.tileSize != null &&
                                          product.tileSize!.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Tile: ${product.tileSize} (${product.shadeBatch ?? ""})',
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 6),
                                      SizedBox(
                                        height: 36,
                                        width: double.infinity,
                                        child: CustomPaint(
                                          painter: BarcodeBarsPainter(codeText),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Center(
                                        child: FittedBox(
                                          child: Text(
                                            codeText,
                                            style: const TextStyle(
                                              fontSize: 10,
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isBusy ? null : () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
                if (useCashierRemotePrint) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.print_outlined, size: 17),
                    label: const Text('Local Print'),
                    onPressed: isBusy ? null : () => printLabelsLocally(labelCount),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                    label: const Text('Send 1 to Cashier'),
                    onPressed: isBusy ? null : () => sendLabelsToCashier(1),
                  ),
                  FilledButton.icon(
                    icon: Icon(
                      isSendingRemote
                          ? Icons.sync_rounded
                          : Icons.cloud_upload_rounded,
                    ),
                    label: Text(
                      isSendingRemote
                          ? 'Sending...'
                          : 'Send $labelCount Label(s) to Cashier',
                    ),
                    onPressed:
                        isBusy ? null : () => sendLabelsToCashier(labelCount),
                  ),
                ] else ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Test Print 1 Label'),
                    onPressed: isBusy ? null : () => printLabelsLocally(1),
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.print),
                    label: Text(
                      isPrinting ? 'Printing...' : 'Print $labelCount Label(s)',
                    ),
                    onPressed:
                        isBusy ? null : () => printLabelsLocally(labelCount),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}

/// Customer Bill / Invoice Print Preview Dialog (Requirement 6: Custom Packages hide item prices)
Future<void> showBillReceiptDialog(
  BuildContext context,
  SaleBill bill, {
  ErpStore? store,
}) async {
  var isPrinting = false;
  var isSendingRemote = false;
  var doubleCopyOnCanon = StationPrinterConfig.canonDoubleCopy;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final subtotal = bill.lines.fold<double>(
            0.0,
            (sum, l) => sum + (l.isPackageChild ? 0.0 : l.lineTotal),
          );
          final dt = bill.createdAt;
          final dateStr =
              '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

          final statusColor = bill.status == BillStatus.completed
              ? (bill.isCreditBill
                    ? const Color(0xFFD97706)
                    : const Color(0xFF059669))
              : const Color(0xFFDC2626);
          final statusText = bill.status == BillStatus.completed
              ? (bill.isCreditBill ? 'CREDIT BILL' : 'PAID')
              : bill.status.name.toUpperCase();

          final useCashierRemotePrint =
              store != null &&
              (!StationPrinterConfig.isPrinterTerminal ||
                  (store.currentRole == UserRole.admin &&
                      StationPrinterConfig.defaultPrinterName.isEmpty &&
                      store.hasOnlineCashierPrinter));

          Future<void> triggerPrimaryPrint() async {
            if (useCashierRemotePrint) {
              final existingJob = store.latestPrintJobForBill(bill.id);
              if (isSendingRemote ||
                  isPrinting ||
                  (existingJob != null &&
                      (existingJob.isPending || existingJob.isPrinting))) {
                return;
              }
              setDialogState(() => isSendingRemote = true);
              try {
                await store.sendBillToCashierPrinter(bill);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Invoice ${bill.invoiceNo} sent to Cashier printer queue.',
                    ),
                  ),
                );
              } catch (error) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not send to Cashier: $error')),
                );
              } finally {
                if (ctx.mounted) {
                  setDialogState(() => isSendingRemote = false);
                }
              }
              return;
            }
            if (isPrinting) return;
            setDialogState(() => isPrinting = true);
            try {
              final printer = await _resolveBillPrinter(ctx);
              if (printer == null || !ctx.mounted) return;
              final printCopies =
                  InvoicePrintService.isCanonLaserPrinter(printer)
                  ? (doubleCopyOnCanon ? 2 : 1)
                  : 1;
              final submitted = await InvoicePrintService.printBill(
                bill,
                InvoiceLetterheadConfig.current,
                printer: printer,
                copies: printCopies,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    submitted
                        ? 'Invoice ${bill.invoiceNo}${printCopies > 1 ? ' ($printCopies copies)' : ''} submitted to ${printer.name} print queue.'
                        : 'Invoice was not printed. Please try again.',
                  ),
                ),
              );
            } catch (error, stack) {
              debugPrint('Invoice printing failed: $error');
              debugPrintStack(stackTrace: stack);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Could not print invoice. Check the selected printer connection and paper, then try again. $error',
                  ),
                ),
              );
            } finally {
              if (ctx.mounted) {
                setDialogState(() => isPrinting = false);
              }
            }
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              final ctrl = HardwareKeyboard.instance.isControlPressed;
              if (key == LogicalKeyboardKey.f12 ||
                  (ctrl && key == LogicalKeyboardKey.keyP)) {
                triggerPrimaryPrint();
                return KeyEventResult.handled;
              }
              if ((key == LogicalKeyboardKey.f7 ||
                      (ctrl && key == LogicalKeyboardKey.keyW)) &&
                  !isPrinting &&
                  !isSendingRemote) {
                showWhatsAppEBillDialog(ctx, bill);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740, maxHeight: 720),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Dialog Toolbar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF7F7F8),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      border: Border(
                        bottom: BorderSide(color: Color(0xFFE4E4E7)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Invoice — ${bill.invoiceNo}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111114),
                            ),
                          ),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          selected: doubleCopyOnCanon,
                          label: const Text(
                            'Canon 2x Double (Optional)',
                            style: TextStyle(fontSize: 12),
                          ),
                          tooltip:
                              'Optional: tick to print Customer Copy + Shop Copy on Canon F166400 / LBP6030 (off = 1 copy)',
                          onSelected: (val) =>
                              setDialogState(() => doubleCopyOnCanon = val),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () async {
                            await _showEditLetterheadDialog(ctx);
                            setDialogState(() {});
                          },
                          child: const Text('Edit Letterhead'),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),

                  // Invoice content preview; print layout follows the printer.
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Container(
                        width: 680,
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(
                            color: const Color(0xFFCBD5E1),
                            width: 1.2,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // LETTERHEAD
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const StarGlobalLogo(
                                  size: 52,
                                  borderRadius: 10,
                                  padding: EdgeInsets.all(2),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        InvoiceLetterheadConfig.companyName,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111114),
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        InvoiceLetterheadConfig.tagline,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFFC4161C),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${InvoiceLetterheadConfig.address} • Tel: ${InvoiceLetterheadConfig.phone} • ${InvoiceLetterheadConfig.email}',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text(
                                      'INVOICE',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF111114),
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(
                                          alpha: 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        statusText,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              height: 1.5,
                              color: const Color(0xFF111114),
                            ),
                            const SizedBox(height: 12),

                            // BILL TO & INVOICE META
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF7F7F8),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFE4E4E7),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'BILL TO',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.8,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          (bill.customerName != null &&
                                                  bill.customerName!
                                                      .trim()
                                                      .isNotEmpty)
                                              ? bill.customerName!
                                              : 'Walk-in Customer',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF111114),
                                          ),
                                        ),
                                        if (bill.customerPhone != null &&
                                            bill.customerPhone!
                                                .trim()
                                                .isNotEmpty)
                                          Text(
                                            'Tel: ${bill.customerPhone}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF475569),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF7F7F8),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFE4E4E7),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _metaRow('Invoice No', bill.invoiceNo),
                                        const SizedBox(height: 2),
                                        _metaRow('Date & Time', dateStr),
                                        const SizedBox(height: 2),
                                        _metaRow(
                                          'Cashier',
                                          bill.cashierDisplayName,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // ITEMS TABLE HEADER (Toner-saving white with crisp black border)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(
                                  color: const Color(0xFF111114),
                                  width: 1.2,
                                ),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '#',
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      'ITEM / PACKAGE DESCRIPTION',
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 44,
                                    child: Text(
                                      'QTY',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      'RATE',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 64,
                                    child: Text(
                                      'DISC.',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 86,
                                    child: Text(
                                      'AMOUNT',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: Color(0xFF111114),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // ITEMS TABLE ROWS
                            Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0xFFE4E4E7),
                                ),
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(6),
                                ),
                              ),
                              child: Column(
                                children: List.generate(bill.lines.length, (i) {
                                  final line = bill.lines[i];
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: i.isOdd
                                          ? const Color(0xFFF7F7F8)
                                          : Colors.white,
                                      border: i > 0
                                          ? const Border(
                                              top: BorderSide(
                                                color: Color(0xFFE4E4E7),
                                              ),
                                            )
                                          : null,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          child: Text(
                                            '${i + 1}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            line.name,
                                            style: TextStyle(
                                              fontSize: line.isPackageChild
                                                  ? 11
                                                  : 11.5,
                                              fontWeight: line.isPackageHeader
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: line.isPackageChild
                                                  ? const Color(0xFF64748B)
                                                  : const Color(0xFF111114),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 44,
                                          child: Text(
                                            '${line.quantity}',
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 72,
                                          child: Text(
                                            line.isPackageChild
                                                ? '—'
                                                : line.unitPrice
                                                      .toStringAsFixed(0),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 64,
                                          child: Text(
                                            line.isPackageChild ||
                                                    line.discountAmount <= 0
                                                ? '—'
                                                : '-${line.discountAmount.toStringAsFixed(0)}',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: line.discountAmount > 0
                                                  ? const Color(0xFF334155)
                                                  : const Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 86,
                                          child: Text(
                                            line.isPackageChild
                                                ? 'INCLUDED'
                                                : line.lineTotal
                                                      .toStringAsFixed(2),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: line.isPackageChild
                                                  ? const Color(0xFF475569)
                                                  : const Color(0xFF111114),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ),
                            const SizedBox(height: 14),

                            if (bill.isCreditBill) ...[
                              _creditPaymentHistory(bill),
                              const SizedBox(height: 14),
                            ],

                            // TOTALS & SIGNATURE FOOTER
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        InvoiceLetterheadConfig.footerNote,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF64748B),
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                      const SizedBox(height: 22),
                                      Container(
                                        width: 170,
                                        padding: const EdgeInsets.only(top: 4),
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            top: BorderSide(
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ),
                                        child: const Text(
                                          'Authorized Signature',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 20),
                                SizedBox(
                                  width: 250,
                                  child: Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF7F7F8),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: const Color(0xFFE4E4E7),
                                      ),
                                    ),
                                    child: Column(
                                      children: [
                                        if (bill.billDiscount > 0) ...[
                                          _totalRow(
                                            'Subtotal',
                                            'Rs. ${subtotal.toStringAsFixed(2)}',
                                          ),
                                          const SizedBox(height: 4),
                                          _totalRow(
                                            'Bill Discount',
                                            '-Rs. ${bill.billDiscount.toStringAsFixed(2)}',
                                            valueColor: const Color(0xFF059669),
                                          ),
                                          const Divider(height: 12),
                                        ],
                                        _totalRow(
                                          'GRAND TOTAL',
                                          'Rs. ${bill.grandTotal.toStringAsFixed(2)}',
                                          bold: true,
                                          valueColor: const Color(0xFF111114),
                                        ),
                                        const SizedBox(height: 6),
                                        _totalRow(
                                          bill.isCreditBill
                                              ? 'Total Paid'
                                              : 'Paid Cash',
                                          'Rs. ${bill.paidAmount.toStringAsFixed(2)}',
                                        ),
                                        if (bill.isCreditBill) ...[
                                          const SizedBox(height: 4),
                                          _totalRow(
                                            'Balance Due',
                                            'Rs. ${bill.creditBalance.toStringAsFixed(2)}',
                                            valueColor: const Color(0xFFDC2626),
                                            bold: true,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (InvoiceLetterheadConfig
                                    .current
                                    .billConditions
                                    .trim()
                                    .isNotEmpty ||
                                InvoiceLetterheadConfig
                                    .current
                                    .returnNotice
                                    .trim()
                                    .isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  border: Border.all(
                                    color: const Color(0xFF111114),
                                    width: 0.9,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (InvoiceLetterheadConfig
                                        .current
                                        .billConditions
                                        .trim()
                                        .isNotEmpty) ...[
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          border: Border(
                                            bottom: BorderSide(
                                              color: Color(0xFF111114),
                                              width: 0.8,
                                            ),
                                          ),
                                        ),
                                        child: const Text(
                                          'TERMS & CONDITIONS',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF111114),
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          10,
                                          6,
                                          10,
                                          6,
                                        ),
                                        child: Text(
                                          InvoiceLetterheadConfig
                                              .current
                                              .billConditions
                                              .trim(),
                                          style: const TextStyle(
                                            fontFamily: 'Nirmala UI',
                                            fontFamilyFallback: [
                                              'Iskoola Pota',
                                              'Noto Sans Sinhala',
                                            ],
                                            fontSize: 10.5,
                                            height: 1.4,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.black,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (InvoiceLetterheadConfig
                                        .current
                                        .returnNotice
                                        .trim()
                                        .isNotEmpty)
                                      Container(
                                        margin: const EdgeInsets.fromLTRB(
                                          10,
                                          0,
                                          10,
                                          8,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          border: Border.all(
                                            color: const Color(0xFF111114),
                                            width: 1.0,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          InvoiceLetterheadConfig
                                              .current
                                              .returnNotice
                                              .trim(),
                                          style: const TextStyle(
                                            fontFamily: 'Nirmala UI',
                                            fontFamilyFallback: [
                                              'Iskoola Pota',
                                              'Noto Sans Sinhala',
                                            ],
                                            fontSize: 11,
                                            height: 1.35,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.black,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Actions
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Color(0xFFE4E4E7))),
                    ),
                    child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (useCashierRemotePrint)
                              ListenableBuilder(
                                listenable: store,
                                builder: (context, _) {
                                  final job = store.latestPrintJobForBill(
                                    bill.id,
                                  );
                                  if (job == null) {
                                    return const Text(
                                      'Manual print: click "Print at Cashier" to print downstairs',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF64748B),
                                      ),
                                    );
                                  }
                                  final Color bg;
                                  final Color fg;
                                  final String label;
                                  if (job.isPrinted) {
                                    bg = const Color(0xFFDCFCE7);
                                    fg = const Color(0xFF166534);
                                    label =
                                        job.printerName != null &&
                                            job.printerName!.isNotEmpty
                                        ? 'Printed (${job.printerName})'
                                        : 'Printed';
                                  } else if (job.isFailed) {
                                    bg = const Color(0xFFFEE2E2);
                                    fg = const Color(0xFF991B1B);
                                    label =
                                        'Print failed: ${job.errorMessage ?? 'retry'}';
                                  } else {
                                    bg = const Color(0xFFFEF3C7);
                                    fg = const Color(0xFF92400E);
                                    label = 'Sent to Cashier...';
                                  }
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: bg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          job.isPrinted
                                              ? Icons.check_circle
                                              : job.isFailed
                                              ? Icons.error_outline
                                              : Icons.cloud_upload_outlined,
                                          size: 16,
                                          color: fg,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          label,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: fg,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              )
                            else
                              const SizedBox.shrink(),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Close'),
                                ),
                                FilledButton.icon(
                                  icon: const Icon(
                                    Icons.share_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('WhatsApp e-Bill'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF16A34A),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: isPrinting || isSendingRemote
                                      ? null
                                      : () =>
                                            showWhatsAppEBillDialog(ctx, bill),
                                ),
                                if (useCashierRemotePrint) ...[
                                  OutlinedButton.icon(
                                    icon: const Icon(
                                      Icons.print_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Local Print'),
                                    onPressed: isPrinting || isSendingRemote
                                        ? null
                                        : () async {
                                            setDialogState(
                                              () => isPrinting = true,
                                            );
                                            try {
                                              final printer =
                                                  await _selectPrinter(ctx);
                                              if (printer == null ||
                                                  !ctx.mounted) {
                                                return;
                                              }
                                              final submitted =
                                                  await InvoicePrintService.printBill(
                                                    bill,
                                                    InvoiceLetterheadConfig
                                                        .current,
                                                    printer: printer,
                                                  );
                                              if (!context.mounted) return;
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    submitted
                                                        ? 'Invoice ${bill.invoiceNo} submitted to ${printer.name} print queue.'
                                                        : 'Invoice was not printed. Please try again.',
                                                  ),
                                                ),
                                              );
                                            } catch (error) {
                                              if (!context.mounted) return;
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Could not print invoice locally. $error',
                                                  ),
                                                ),
                                              );
                                            } finally {
                                              if (ctx.mounted) {
                                                setDialogState(
                                                  () => isPrinting = false,
                                                );
                                              }
                                            }
                                          },
                                  ),
                                  ListenableBuilder(
                                    listenable: store,
                                    builder: (context, _) {
                                      final job = store.latestPrintJobForBill(
                                        bill.id,
                                      );
                                      final inFlight =
                                          isSendingRemote ||
                                          (job != null &&
                                              (job.isPending ||
                                                  job.isPrinting));
                                      final buttonLabel = isSendingRemote
                                          ? 'Sending...'
                                          : (job != null &&
                                                (job.isPending ||
                                                    job.isPrinting))
                                          ? 'Sending to Cashier...'
                                          : (job != null && job.isPrinted)
                                          ? 'Reprint at Cashier'
                                          : 'Print at Cashier';
                                      return FilledButton.icon(
                                        icon: const Icon(
                                          Icons.print_rounded,
                                          size: 18,
                                        ),
                                        label: Text(buttonLabel),
                                        onPressed: inFlight || isPrinting
                                            ? null
                                            : triggerPrimaryPrint,
                                      );
                                    },
                                  ),
                                ] else
                                  FilledButton.icon(
                                    icon: const Icon(
                                      Icons.print_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      isPrinting
                                          ? 'Printing...'
                                          : 'Print Invoice',
                                    ),
                                    onPressed: isPrinting
                                        ? null
                                        : triggerPrimaryPrint,
                                  ),
                              ],
                            ),
                          ],
                        ),
                  ),
                ],
              ),
            ),
            ),
          );
        },
      );
    },
  );
}

/// Customer WhatsApp e-Bill & PDF Share Dialog.
/// Pre-fills the customer's phone number from the bill so the cashier/admin can
/// send a formatted digital e-Bill or save the crisp A5 PDF to attach in 1 click.
Future<void> showWhatsAppEBillDialog(
  BuildContext context,
  SaleBill bill,
) async {
  final phoneCtrl = TextEditingController(
    text: (bill.customerPhone ?? '').trim(),
  );
  final letterhead = InvoiceLetterheadConfig.current;
  final eBillText = EBillShareService.buildWhatsAppEBillText(bill, letterhead);
  var isBusy = false;
  String? lastSavedPdfPath;
  bool pdfOnClipboard = false;

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final normalized = EBillShareService.normalizeWhatsAppPhone(
            phoneCtrl.text,
          );

          Future<void> sendPdfViaWhatsApp() async {
            if (isBusy) return;
            setState(() => isBusy = true);
            try {
              final result = await EBillShareService.openWhatsAppEBillWithPdf(
                bill,
                letterhead,
                phoneOverride: phoneCtrl.text.trim(),
              );
              if (!ctx.mounted) return;
              setState(() {
                lastSavedPdfPath = result.pdfPath;
                pdfOnClipboard = result.pdfCopiedToClipboard;
              });
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 6),
                  content: Text(
                    result.pdfCopiedToClipboard
                        ? (normalized.isEmpty
                              ? 'e-Bill PDF ready! Pick customer in WhatsApp and press Ctrl+V to send PDF.'
                              : 'WhatsApp opened for +$normalized with PDF on clipboard — press Ctrl+V & Send!')
                        : 'WhatsApp opened with e-Bill text. PDF saved at ${result.pdfPath}.',
                  ),
                ),
              );
            } catch (error) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Could not send WhatsApp e-Bill: $error'),
                ),
              );
            } finally {
              if (ctx.mounted) setState(() => isBusy = false);
            }
          }

          return AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.share_rounded,
                    color: Color(0xFF15803D),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Share Customer e-Bill (WhatsApp + PDF)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Invoice ${bill.invoiceNo} • Rs. ${bill.grandTotal.toStringAsFixed(2)}',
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
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: phoneCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.send,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => sendPdfViaWhatsApp(),
                    decoration: InputDecoration(
                      labelText: 'Customer WhatsApp Number',
                      hintText: 'e.g. 0771234567 or +94771234567',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      helperText: normalized.isEmpty
                          ? 'Enter customer mobile (e.g. 0771234567) or leave empty to choose in WhatsApp.'
                          : 'Ready for WhatsApp: +$normalized (PDF auto-copied for Ctrl+V attach)',
                      helperStyle: TextStyle(
                        color: normalized.isEmpty
                            ? const Color(0xFF64748B)
                            : const Color(0xFF15803D),
                        fontWeight: normalized.isEmpty
                            ? FontWeight.normal
                            : FontWeight.w600,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  if (lastSavedPdfPath != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.picture_as_pdf_rounded,
                            color: Color(0xFF059669),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              pdfOnClipboard
                                  ? 'PDF ready on Clipboard! In WhatsApp chat press Ctrl + V then Send.\nSaved: $lastSavedPdfPath'
                                  : 'e-Bill PDF saved at:\n$lastSavedPdfPath',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF065F46),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                EBillShareService.openEBillFolder(
                                  lastSavedPdfPath!,
                                ),
                            child: const Text('Open Folder'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    'e-Bill Message Preview:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 200,
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        eBillText,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.35,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isBusy ? null : () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Text'),
                onPressed: isBusy
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: eBillText));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('e-Bill copied to clipboard.'),
                          ),
                        );
                      },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('Save PDF As...'),
                onPressed: isBusy
                    ? null
                    : () async {
                        setState(() => isBusy = true);
                        try {
                          final savedPath = await EBillShareService.saveEBillPdf(
                            bill,
                            letterhead,
                          );
                          if (!ctx.mounted) return;
                          if (savedPath != null) {
                            await EBillShareService.copyFileToWindowsClipboard(
                              savedPath,
                            );
                            if (ctx.mounted) {
                              setState(() {
                                lastSavedPdfPath = savedPath;
                                pdfOnClipboard = true;
                              });
                            }
                          }
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                savedPath == null
                                    ? 'PDF save cancelled.'
                                    : 'e-Bill PDF saved & copied: $savedPath',
                              ),
                            ),
                          );
                        } catch (error) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Could not save PDF: $error'),
                            ),
                          );
                        } finally {
                          if (ctx.mounted) setState(() => isBusy = false);
                        }
                      },
              ),
              FilledButton.icon(
                icon: const Icon(Icons.send_rounded, size: 17),
                label: Text(isBusy ? 'Preparing PDF...' : 'Send e-Bill PDF (WhatsApp)'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: isBusy ? null : sendPdfViaWhatsApp,
              ),
            ],
          );
        },
      ),
    );
  } finally {
    phoneCtrl.dispose();
  }
}

Future<Printer?> _resolveBillPrinter(BuildContext context) async {
  final preferred = StationPrinterConfig.defaultPrinterName.trim();
  if (preferred.isNotEmpty) {
    final printers = await Printing.listPrinters();
    final lower = preferred.toLowerCase();
    final exact = printers
        .where((p) => p.isAvailable && p.name.trim().toLowerCase() == lower)
        .firstOrNull;
    if (exact != null) return exact;
    final partial = printers
        .where((p) => p.isAvailable && p.name.trim().toLowerCase().contains(lower))
        .firstOrNull;
    if (partial != null) return partial;
  }
  if (!context.mounted) return null;
  return _selectPrinter(context);
}

Future<Printer?> pickAnyWindowsPrinter(BuildContext context) async {
  final printers = (await Printing.listPrinters())
      .where((p) => p.isAvailable)
      .toList();
  if (!context.mounted) return null;
  if (printers.isEmpty) {
    throw StateError('No available Windows printers found.');
  }
  return showDialog<Printer>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Select printer'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final printer in printers)
                ListTile(
                  leading: const Icon(Icons.print_outlined),
                  title: Text(printer.name),
                  subtitle: Text(
                    InvoicePrintService.isReceiptPrinter(printer)
                        ? '80 mm thermal receipt'
                        : 'Invoice / document printer',
                  ),
                  onTap: () => Navigator.pop(context, printer),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

Future<Printer?> _selectPrinter(
  BuildContext context, {
  bool labels = false,
}) async {
  final allAvailable = (await Printing.listPrinters())
      .where((printer) => printer.isAvailable)
      .toList();
  final printers = allAvailable
      .where(
        (printer) => labels
            ? (InvoicePrintService.isThermalLabelPrinter(printer) ||
                  (!InvoicePrintService.isReceiptPrinter(printer) &&
                      InvoicePrintService.supportsBillPrinter(printer)))
            : InvoicePrintService.supportsBillPrinter(printer),
      )
      .toList();
  if (labels) {
    printers.sort((a, b) {
      final aThermal = InvoicePrintService.isDedicatedLabelPrinter(a)
          ? 0
          : (InvoicePrintService.isThermalLabelPrinter(a) ? 1 : 2);
      final bThermal = InvoicePrintService.isDedicatedLabelPrinter(b)
          ? 0
          : (InvoicePrintService.isThermalLabelPrinter(b) ? 1 : 2);
      return aThermal.compareTo(bThermal);
    });
  }
  if (!context.mounted) return null;
  if (printers.isEmpty) {
    throw StateError(
      labels
          ? 'No Barcode Label Printer found (80mm receipt Xprinter is excluded from labels). Connect your Label Printer or Canon A5 printer and retry.'
          : 'No available printers found. Install or connect the Canon LBP6030 or 80mm receipt printer and retry.',
    );
  }
  return showDialog<Printer>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Select printer'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final printer in printers)
                ListTile(
                  leading: const Icon(Icons.print_outlined),
                  title: Text(printer.name),
                  subtitle: Text(
                    labels
                        ? InvoicePrintService.isThermalLabelPrinter(printer)
                              ? 'TSPL labels · ${LabelPrintService.sizeDescription} · 3 mm gap'
                              : '${LabelPrintService.sizeDescription} labels · A5 / A4 sheets'
                        : InvoicePrintService.isReceiptPrinter(printer)
                        ? '80 mm receipt · Portrait'
                        : 'Portrait invoice · Driver paper size',
                  ),
                  onTap: () => Navigator.pop(context, printer),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

Widget _metaRow(String label, String value) {
  return SizedBox(
    width: double.infinity,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '$label:',
          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111114),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _creditPaymentHistory(SaleBill bill) {
  String dateTime(DateTime value) {
    final date = value.toLocal();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  final payments = bill.paymentHistory;
  final installments = [...bill.creditPayments]
    ..sort((a, b) => a.paidAt.compareTo(b.paidAt));
  Widget cell(String text, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
        color: const Color(0xFF334155),
      ),
    ),
  );
  return Container(
    key: const ValueKey('credit-payment-history'),
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE4E4E7)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'PAYMENT HISTORY',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        if (payments.isEmpty)
          const Text(
            'No payments received yet.',
            style: TextStyle(fontSize: 11),
          )
        else
          Table(
            columnWidths: const {
              0: FlexColumnWidth(1.3),
              1: FlexColumnWidth(1.5),
              2: FlexColumnWidth(),
            },
            children: [
              TableRow(
                decoration: const BoxDecoration(color: Color(0xFFF7F7F8)),
                children: [
                  cell('Date & Time', bold: true),
                  cell('Payment / Received By', bold: true),
                  cell('Amount', bold: true),
                ],
              ),
              for (final payment in payments)
                TableRow(
                  children: [
                    cell(dateTime(payment.paidAt)),
                    cell(
                      '${payment.id == 'INITIAL-${bill.id}' ? 'Initial payment' : 'Payment ${installments.indexOf(payment) + 1}'}'
                      '${payment.recordedByDisplayName.isEmpty ? '' : '\n${payment.recordedByDisplayName}'}',
                    ),
                    cell(
                      'Rs. ${payment.amount.toStringAsFixed(2)}',
                      bold: true,
                    ),
                  ],
                ),
            ],
          ),
      ],
    ),
  );
}

Widget _totalRow(
  String label,
  String value, {
  Color valueColor = const Color(0xFF111114),
  bool bold = false,
}) {
  return SizedBox(
    width: double.infinity,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: bold ? 12.5 : 11.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? valueColor : const Color(0xFF475569),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          textAlign: TextAlign.right,
          style: TextStyle(
            fontSize: bold ? 14 : 11.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}

Future<void> _showEditLetterheadDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 680,
          height: 680,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Edit Invoice Letterhead & Terms',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              const Expanded(child: SettingsScreen(letterheadOnly: true)),
            ],
          ),
        ),
      ),
    );

/// Supplier Payment Settlement Bill / Voucher Print Preview Dialog
Future<void> showSupplierPaymentBillDialog(
  BuildContext context, {
  required SupplierPaymentReminder reminder,
  required double paidNow,
}) async {
  final now = DateTime.now();
  String fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final voucherNo =
      'SPV-${reminder.id.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase().padLeft(6, '0').substring(0, 6)}';
  final isSettled = reminder.isSettled || reminder.balanceDue <= 0.01;
  final statusColor = isSettled
      ? const Color(0xFF059669)
      : const Color(0xFFD97706);
  final statusText = isSettled ? 'SETTLED' : 'PARTIAL PAYMENT';
  final previouslyPaid = (reminder.paidAmount - paidNow).clamp(
    0.0,
    reminder.totalAmountToPay,
  );

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 700),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Toolbar
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFF7F7F8),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  border: Border(bottom: BorderSide(color: Color(0xFFE4E4E7))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Supplier Payment Bill — $voucherNo',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111114),
                            ),
                          ),
                          const Text(
                            'Supplier Settlement Voucher Preview',
                            style: TextStyle(
                              fontSize: 11.5,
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
              ),

              // Printable Sheet Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0D0F172A),
                          blurRadius: 14,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Letterhead
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const StarGlobalLogo(
                              size: 48,
                              borderRadius: 10,
                              padding: EdgeInsets.all(2),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    InvoiceLetterheadConfig.companyName,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF111114),
                                    ),
                                  ),
                                  Text(
                                    InvoiceLetterheadConfig.tagline,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF475569),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${InvoiceLetterheadConfig.address} • Tel: ${InvoiceLetterheadConfig.phone}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text(
                                  'PAYMENT VOUCHER',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                    color: Color(0xFFC4161C),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: statusColor.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    statusText,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 22, color: Color(0xFFCBD5E1)),

                        // Supplier & Meta Info
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF7F7F8),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFE4E4E7),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'PAID TO (SUPPLIER)',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF64748B),
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      reminder.supplierName.isEmpty
                                          ? 'Supplier'
                                          : reminder.supplierName,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF111114),
                                      ),
                                    ),
                                    if (reminder.supplierPhone.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        'Tel: ${reminder.supplierPhone}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 2),
                                    Text(
                                      'Responsible: ${reminder.responsiblePerson ?? "-"}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF7F7F8),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFE4E4E7),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    _metaRow('Voucher No', voucherNo),
                                    const SizedBox(height: 3),
                                    _metaRow(
                                      'Payment Date',
                                      '${fmtDate(now)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
                                    ),
                                    const SizedBox(height: 3),
                                    _metaRow(
                                      'Purchase Date',
                                      fmtDate(reminder.purchaseDate),
                                    ),
                                    const SizedBox(height: 3),
                                    _metaRow(
                                      'Due Date',
                                      fmtDate(reminder.dueDate),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Items & Particulars Table
                        Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFE4E4E7)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF111114),
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(5),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        'STOCK / GRN PARTICULARS',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: Text(
                                        'AMOUNT (Rs.)',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        reminder.itemsSummary,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: Text(
                                        reminder.totalAmountToPay
                                            .toStringAsFixed(2),
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF111114),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Totals Breakdown
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SizedBox(
                              width: 260,
                              child: Column(
                                children: [
                                  _totalRow(
                                    'Total Payable',
                                    'Rs. ${reminder.totalAmountToPay.toStringAsFixed(2)}',
                                  ),
                                  if (previouslyPaid > 0.01) ...[
                                    const SizedBox(height: 4),
                                    _totalRow(
                                      'Previously Paid',
                                      'Rs. ${previouslyPaid.toStringAsFixed(2)}',
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  _totalRow(
                                    paidNow > 0 ? 'Paid Now' : 'Total Paid',
                                    'Rs. ${(paidNow > 0 ? paidNow : reminder.paidAmount).toStringAsFixed(2)}',
                                    valueColor: const Color(0xFFC4161C),
                                    bold: true,
                                  ),
                                  const Divider(
                                    height: 14,
                                    color: Color(0xFFCBD5E1),
                                  ),
                                  _totalRow(
                                    'Balance Due',
                                    'Rs. ${reminder.balanceDue.toStringAsFixed(2)}',
                                    valueColor: statusColor,
                                    bold: true,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),

                        // Signatures
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              children: [
                                SizedBox(width: 140, child: Divider()),
                                Text(
                                  'Authorized Signature',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              children: [
                                SizedBox(width: 140, child: Divider()),
                                Text(
                                  'Supplier / Receiver Signature',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Footer Actions
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFF7F7F8),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(16),
                  ),
                  border: Border(top: BorderSide(color: Color(0xFFE4E4E7))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ErpButton(
                      label: 'Close',
                      variant: ErpButtonVariant.outline,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                    const SizedBox(width: 10),
                    Builder(
                      builder: (_) {
                        var isPrinting = false;
                        return StatefulBuilder(
                          builder: (btnCtx, setBtnState) {
                            return ErpButton(
                              label: isPrinting
                                  ? 'Printing...'
                                  : 'Print Payment Bill',
                              icon: Icons.print_rounded,
                              variant: ErpButtonVariant.primary,
                              onPressed: () async {
                                if (isPrinting) return;
                                setBtnState(() => isPrinting = true);
                                try {
                                  final pdf = pw.Document(
                                    title: 'Supplier Voucher $voucherNo',
                                  );
                                  pdf.addPage(
                                    pw.Page(
                                      pageFormat: PdfPageFormat.a5,
                                      margin: const pw.EdgeInsets.all(24),
                                      build: (_) => pw.Column(
                                        crossAxisAlignment:
                                            pw.CrossAxisAlignment.start,
                                        children: [
                                          pw.Text(
                                            InvoiceLetterheadConfig.companyName,
                                            style: pw.TextStyle(
                                              fontSize: 15,
                                              fontWeight: pw.FontWeight.bold,
                                            ),
                                          ),
                                          pw.Text(
                                            '${InvoiceLetterheadConfig.address} · Tel: ${InvoiceLetterheadConfig.phone}',
                                            style: const pw.TextStyle(
                                              fontSize: 9.5,
                                            ),
                                          ),
                                          pw.Divider(),
                                          pw.Text(
                                            'SUPPLIER PAYMENT VOUCHER — $voucherNo ($statusText)',
                                            style: pw.TextStyle(
                                              fontSize: 12,
                                              fontWeight: pw.FontWeight.bold,
                                            ),
                                          ),
                                          pw.SizedBox(height: 8),
                                          pw.Text('Date: ${fmtDate(now)}'),
                                          pw.Text(
                                            'Supplier: ${reminder.supplierName}',
                                          ),
                                          if (reminder.supplierPhone
                                              .trim()
                                              .isNotEmpty)
                                            pw.Text(
                                              'Phone: ${reminder.supplierPhone}',
                                            ),
                                          pw.Text(
                                            'Items: ${reminder.itemsSummary}',
                                          ),
                                          pw.SizedBox(height: 10),
                                          pw.Divider(),
                                          pw.Text(
                                            'Total Payable: Rs. ${reminder.totalAmountToPay.toStringAsFixed(2)}',
                                          ),
                                          pw.Text(
                                            'Previously Paid: Rs. ${previouslyPaid.toStringAsFixed(2)}',
                                          ),
                                          pw.Text(
                                            'Paid Now: Rs. ${paidNow.toStringAsFixed(2)}',
                                            style: pw.TextStyle(
                                              fontSize: 12,
                                              fontWeight: pw.FontWeight.bold,
                                            ),
                                          ),
                                          pw.Text(
                                            'Balance Due: Rs. ${reminder.balanceDue.toStringAsFixed(2)}',
                                          ),
                                          pw.Spacer(),
                                          pw.Row(
                                            mainAxisAlignment: pw
                                                .MainAxisAlignment
                                                .spaceBetween,
                                            children: [
                                              pw.Text(
                                                'Prepared By: _______________',
                                              ),
                                              pw.Text(
                                                'Receiver Sig.: _______________',
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                  final bytes = await pdf.save();
                                  await Printing.layoutPdf(
                                    name: 'Supplier Voucher $voucherNo',
                                    onLayout: (_) async => bytes,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx);
                                } catch (error) {
                                  if (btnCtx.mounted) {
                                    setBtnState(() => isPrinting = false);
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Could not print payment bill: $error',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                            );
                          },
                        );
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
}
