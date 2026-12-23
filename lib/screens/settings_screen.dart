import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import '../services/backup_export_service.dart';
import '../services/invoice_print_service.dart';
import '../services/invoice_settings_service.dart';
import '../services/print_queue_service.dart';
import '../state/erp_store.dart';
import '../theme/brand_theme.dart';

class SettingsScreen extends StatefulWidget {
  final bool letterheadOnly;
  final ErpStore? store;

  const SettingsScreen({super.key, this.letterheadOnly = false, this.store});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final List<TextEditingController> _fields;
  bool _saving = false;
  String? _error;
  bool _saved = false;
  late StockLabelSize _labelSize;
  late double _labelHorizontalOffsetMm;
  late bool _hideStockFromCashier;
  late bool _isPrinterTerminal;
  late String _defaultPrinterName;
  late String _defaultLabelPrinterName;
  late bool _autoSilentPrint;
  late bool _autoSendCheckoutToCashier;
  late bool _canonDoubleCopy;
  List<Printer> _availablePrinters = const [];
  bool _loadingPrinters = false;
  static const _offsetOptions = <double>[
    -4.0,
    -3.0,
    -2.0,
    -1.0,
    0.0,
    0.5,
    1.0,
    1.5,
    2.0,
    3.0,
    4.0,
    5.0,
    6.0,
  ];
  static const _labels = [
    'Shop / Company Name',
    'Tagline / Subtitle',
    'Address',
    'Phone Number(s)',
    'Email',
    'Footer / Terms Note',
    'Bill conditions (Sinhala or English)',
    'Return / collection notice',
  ];

  @override
  void initState() {
    super.initState();
    _labelSize = InvoiceLetterheadConfig.labelSize;
    _labelHorizontalOffsetMm = _offsetOptions.contains(
      InvoiceLetterheadConfig.labelHorizontalOffsetMm,
    )
        ? InvoiceLetterheadConfig.labelHorizontalOffsetMm
        : 0.0;
    _hideStockFromCashier = InvoiceLetterheadConfig.hideStockFromCashier;
    _isPrinterTerminal = StationPrinterConfig.isPrinterTerminal;
    _defaultPrinterName = StationPrinterConfig.defaultPrinterName;
    _defaultLabelPrinterName = StationPrinterConfig.defaultLabelPrinterName;
    _autoSilentPrint = StationPrinterConfig.autoSilentPrint;
    _autoSendCheckoutToCashier =
        StationPrinterConfig.autoSendCheckoutToCashier;
    _canonDoubleCopy = StationPrinterConfig.canonDoubleCopy;
    _refreshPrinters();
    final value = InvoiceLetterheadConfig.current;
    _fields = [
      value.companyName,
      value.tagline,
      value.address,
      value.phone,
      value.email,
      value.footerNote,
      value.billConditions,
      value.returnNotice,
    ].map((value) => TextEditingController(text: value)).toList();
    for (final field in _fields) {
      field.addListener(_changed);
    }
  }

  void _changed() => setState(() {
    _saved = false;
    _error = null;
  });

  Future<void> _refreshPrinters() async {
    if (_loadingPrinters) return;
    setState(() => _loadingPrinters = true);
    try {
      final printers = await Printing.listPrinters();
      if (!mounted) return;
      setState(() {
        _availablePrinters = printers.where((p) => p.isAvailable).toList();
      });
    } catch (_) {
      // Ignore in headless tests or unsupported platforms.
    } finally {
      if (mounted) setState(() => _loadingPrinters = false);
    }
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_fields[0].text.trim().isEmpty) {
      setState(() => _error = 'Enter a shop / company name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await InvoiceLetterheadConfig.save(
        InvoiceLetterhead(
          companyName: _fields[0].text.trim(),
          tagline: _fields[1].text.trim(),
          address: _fields[2].text.trim(),
          phone: _fields[3].text.trim(),
          email: _fields[4].text.trim(),
          footerNote: _fields[5].text.trim(),
          billConditions: _fields[6].text.trim(),
          returnNotice: _fields[7].text.trim(),
        ),
        stockLabelSize: _labelSize,
        horizontalOffsetMm: _labelHorizontalOffsetMm,
        hideStockFromCashierValue: _hideStockFromCashier,
      );
      await StationPrinterConfig.save(
        printerTerminal: _isPrinterTerminal,
        printerName: _defaultPrinterName,
        labelPrinterName: _defaultLabelPrinterName,
        silentAutoPrint: _autoSilentPrint,
        autoSendCheckout: _autoSendCheckoutToCashier,
        doubleCopyOnCanon: _canonDoubleCopy,
      );
      widget.store?.notifySettingsChanged();
      if (mounted) setState(() => _saved = true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save settings. $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final printerNames = <String>{
          '',
          for (final printer in _availablePrinters) printer.name,
          if (_defaultPrinterName.isNotEmpty) _defaultPrinterName,
          if (_defaultLabelPrinterName.isNotEmpty) _defaultLabelPrinterName,
        }.toList();
        final form = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.letterheadOnly &&
                widget.store != null &&
                widget.store!.currentRole == UserRole.admin &&
                widget.store!.currentLocalUserId != null) ...[
              _buildAdminSecurityCard(context, widget.store!),
              const SizedBox(height: 20),
            ],
            if (!widget.letterheadOnly) ...[
            const Text(
              'Printer station & remote cloud print queue',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE4E4E7)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'This PC is the Cashier Printer Terminal',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _isPrinterTerminal
                          ? 'Cashier mode: prints to local printer and listens in background for Owner print jobs from Firebase.'
                          : 'Owner mode (upstairs): clicking Print sends the invoice to Firebase print_queue for Cashier printing.',
                    ),
                    value: _isPrinterTerminal,
                    onChanged: _saving
                        ? null
                        : (val) => setState(() {
                            _isPrinterTerminal = val;
                            _saved = false;
                            _error = null;
                          }),
                  ),
                  if (_isPrinterTerminal) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _defaultPrinterName,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Default bill printer (manual & silent)',
                              border: OutlineInputBorder(),
                              helperText:
                                  'Used for manual bill printing and incoming Owner bills without a print dialog.',
                            ),
                            items: [
                              for (final name in printerNames)
                                DropdownMenuItem(
                                  value: name,
                                  child: Text(
                                    name.isEmpty
                                        ? 'Ask / Auto-detect printer'
                                        : (_availablePrinters.any(
                                                (p) => p.name == name,
                                              ) ||
                                              _loadingPrinters)
                                        ? name
                                        : '$name (not detected now)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _saving
                                ? null
                                : (val) {
                                    if (val == null) return;
                                    setState(() {
                                      _defaultPrinterName = val;
                                      _saved = false;
                                      _error = null;
                                    });
                                  },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: IconButton.outlined(
                            tooltip: 'Refresh Windows printers',
                            onPressed: _loadingPrinters ? null : _refreshPrinters,
                            icon: const Icon(Icons.refresh),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _defaultLabelPrinterName,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Default barcode label printer (optional)',
                        border: OutlineInputBorder(),
                        helperText:
                            'Used for remote & barcode sticker jobs. Leave Auto to prefer any thermal label printer first.',
                      ),
                      items: [
                        for (final name in printerNames)
                          DropdownMenuItem(
                            value: name,
                            child: Builder(
                              builder: (_) {
                                final match = _availablePrinters
                                    .where((p) => p.name == name)
                                    .firstOrNull;
                                final isReceiptBlocked = match != null &&
                                    InvoicePrintService.isReceiptPrinter(match) &&
                                    !InvoicePrintService.isThermalLabelPrinter(
                                      match,
                                    );
                                return Text(
                                  name.isEmpty
                                      ? 'Auto-detect Thermal Label Printer first (Receipt Xprinter excluded)'
                                      : isReceiptBlocked
                                      ? '$name (Receipt printer — blocked for barcode labels)'
                                      : (_availablePrinters.any(
                                              (p) => p.name == name,
                                            ) ||
                                            _loadingPrinters)
                                      ? name
                                      : '$name (not detected now)',
                                  overflow: TextOverflow.ellipsis,
                                );
                              },
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (val) {
                              if (val == null) return;
                              setState(() {
                                _defaultLabelPrinterName = val;
                                _saved = false;
                                _error = null;
                              });
                            },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Auto-print incoming Owner bills silently',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Automatically sends new Firebase bills to the Default Printer with sound & Windows toast alert.',
                      ),
                      value: _autoSilentPrint,
                      onChanged: _saving
                          ? null
                          : (val) => setState(() {
                              _autoSilentPrint = val;
                              _saved = false;
                              _error = null;
                            }),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Canon F166400 / LBP6030: Auto-print Double Copy (Optional)',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Off by default (1 copy). Enable only if you want every Canon bill to print Customer Copy + Shop Copy automatically.',
                      ),
                      value: _canonDoubleCopy,
                      onChanged: _saving
                          ? null
                          : (val) => setState(() {
                              _canonDoubleCopy = val;
                              _saved = false;
                              _error = null;
                            }),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.print_rounded,
                            size: 18,
                            color: Color(0xFF334155),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Manual Print Only: bills & barcode labels are sent to the downstairs Cashier printer ONLY when you click "Print / Send to Cashier".',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF334155),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 18, color: Color(0xFFE4E4E7)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Hide exact stock counts on Cashier POS',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'When enabled, normal Cashier logins do not see exact remaining piece quantities on POS cards (Demo 7788 remains reduced). Syncs across terminals.',
                    ),
                    value: _hideStockFromCashier,
                    onChanged: _saving
                        ? null
                        : (val) => setState(() {
                            _hideStockFromCashier = val;
                            _saved = false;
                            _error = null;
                          }),
                  ),
                ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Stock labels',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<StockLabelSize>(
              initialValue: _labelSize,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Label size',
                border: OutlineInputBorder(),
                helperText:
                    'Choose the size of the loaded label roll. Gap: 3 mm.',
              ),
              items: [
                for (final size in StockLabelSize.values)
                  DropdownMenuItem(
                    value: size,
                    child: Text(
                      size.settingLabel,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() {
                        _labelSize = value;
                        _saved = false;
                        _error = null;
                      });
                    },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<double>(
              initialValue: _labelHorizontalOffsetMm,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Thermal label horizontal offset (mm)',
                border: OutlineInputBorder(),
                helperText:
                    'Shift TSPL print right (+) or left (-) if your 58 mm label roll is off-center.',
              ),
              items: [
                for (final mm in _offsetOptions)
                  DropdownMenuItem(
                    value: mm,
                    child: Text(
                      mm == 0
                          ? '0 mm (Centered default)'
                          : '${mm > 0 ? '+' : ''}${mm == mm.roundToDouble() ? mm.toInt() : mm} mm',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() {
                        _labelHorizontalOffsetMm = value;
                        _saved = false;
                        _error = null;
                      });
                    },
            ),
            const SizedBox(height: 28),
            ],
            const Text(
              'Bill header details',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Your business details appear on printed invoices and receipts.',
            ),
            const SizedBox(height: 24),
            for (var i = 0; i < _fields.length; i++) ...[
              TextField(
                controller: _fields[i],
                enabled: !_saving,
                minLines: i == 2 || i >= 5 ? 2 : 1,
                maxLines: i == 6
                    ? 8
                    : i == 2 || i >= 5
                    ? 3
                    : 1,
                decoration: InputDecoration(
                  labelText: _labels[i],
                  border: const OutlineInputBorder(),
                  helperText: i == 0 ? 'Required' : null,
                ),
              ),
              const SizedBox(height: 18),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            if (_saved)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Settings saved.',
                  style: TextStyle(color: Colors.green),
                ),
              ),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Saving...' : 'Save settings'),
            ),
          ],
        );
        final preview = Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE4E4E7)),
          ),
          child: Column(
            children: [
              const Text(
                'RECEIPT HEADER PREVIEW',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.5,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 24),
              const StarGlobalLogo(size: 52),
              const SizedBox(height: 14),
              Text(
                _fields[0].text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              for (var i = 1; i < 5; i++)
                if (_fields[i].text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_fields[i].text, textAlign: TextAlign.center),
                  ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Divider(),
              ),
              const Text(
                'SALES RECEIPT',
                style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 2),
              ),
              const SizedBox(height: 24),
              Text(
                _fields[5].text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 20),
              if (_fields[6].text.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _fields[6].text,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              if (_fields[7].text.trim().isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFF94A3B8)),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _fields[7].text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const Text(
                'Customer / Dealer Sig.          Issued By',
                style: TextStyle(fontSize: 10),
              ),
              const SizedBox(height: 16),
              const Text(
                '72 mm print area · 80 mm roll',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.letterheadOnly) ...[
              const Text(
                'Settings',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 24),
            ],
            if (constraints.maxWidth >= 880)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: form),
                  const SizedBox(width: 32),
                  SizedBox(width: 320, child: preview),
                ],
              )
            else ...[
              form,
              const SizedBox(height: 28),
              preview,
            ],
            if (!widget.letterheadOnly && widget.store != null) ...[
              const SizedBox(height: 36),
              _buildBackupAndDiagnosticsSection(widget.store!),
            ],
          ],
        );
      },
    ),
  );

  Widget _buildBackupAndDiagnosticsSection(ErpStore store) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final cfg = store.backupConfig;
        final lastSynced = store.lastLiveSyncedAt?.toLocal();
        final lastSyncedLabel = lastSynced == null
            ? 'Not synced yet'
            : '${lastSynced.year}-${lastSynced.month.toString().padLeft(2, '0')}-${lastSynced.day.toString().padLeft(2, '0')} '
                  '${lastSynced.hour.toString().padLeft(2, '0')}:${lastSynced.minute.toString().padLeft(2, '0')}:${lastSynced.second.toString().padLeft(2, '0')}';

        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        final allJobs = <PrintQueueJob>[
          ...store.incomingPrintJobs,
          ...store.sentPrintJobs.where(
            (s) => !store.incomingPrintJobs.any((i) => i.id == s.id),
          ),
        ]..sort((a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(color: Color(0xFFE4E4E7)),
            const SizedBox(height: 24),
            const Text(
              'Daily Local Backup & Export',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Keeps an automatic daily JSON snapshot of bills, inventory, credits, suppliers, and staff so your shop records stay safe even offline.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE4E4E7)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Automatic daily JSON backup',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Saves once per day automatically (retains last ${cfg.retentionCount} backups).',
                      ),
                      value: cfg.autoDailyBackup,
                      onChanged: (v) =>
                          store.updateBackupConfig(autoDailyBackup: v),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Last backup: ${cfg.lastBackupDate ?? 'None yet'}'
                      '${cfg.lastBackupFilePath != null ? '\nFile: ${cfg.lastBackupFilePath}' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF475569),
                      ),
                    ),
                    if (store.lastBackupError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        store.lastBackupError!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: store.isBackingUp
                              ? null
                              : () async {
                                  final res = await store
                                      .exportManualBackupNow();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        res != null
                                            ? 'Backup saved (${res.totalRecords} records): ${res.file.path}'
                                            : (store.lastBackupError ??
                                                  'Could not create backup.'),
                                      ),
                                    ),
                                  );
                                },
                          icon: Icon(
                            store.isBackingUp
                                ? Icons.hourglass_top
                                : Icons.backup_outlined,
                            size: 18,
                          ),
                          label: Text(
                            store.isBackingUp ? 'Backing up...' : 'Backup Now',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _showBackupFolderDialog(store),
                          icon: const Icon(
                            Icons.folder_open_outlined,
                            size: 18,
                          ),
                          label: const Text('Backup Folder'),
                        ),
                        if (!kIsWeb && Platform.isWindows)
                          OutlinedButton.icon(
                            onPressed: () async {
                              try {
                                final dir =
                                    await BackupExportService.resolveBackupDirectory(
                                      store.localDb,
                                      customFolderPath: cfg.customFolderPath,
                                    );
                                await Process.run('explorer.exe', [dir.path]);
                              } catch (_) {}
                            },
                            icon: const Icon(Icons.launch, size: 17),
                            label: const Text('Open Folder'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Multi-Terminal & Live Sync Diagnostics',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Real-time health of connected Cashier, Owner, and Mobile terminals sharing this Shop ID.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE4E4E7)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: store.isLiveSyncConnected
                                ? const Color(0xFFECFDF5)
                                : store.isCloudQuotaExceeded
                                ? const Color(0xFFFEF2F2)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            store.isLiveSyncConnected
                                ? 'Live Sync Connected'
                                : store.isCloudQuotaExceeded
                                ? 'Cloud Quota Limit (429)'
                                : store.isOfflineMode
                                ? 'Offline (No Internet)'
                                : 'Reconnecting to Cloud',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: store.isLiveSyncConnected
                                  ? const Color(0xFF047857)
                                  : store.isCloudQuotaExceeded
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                        Text(
                          'Shop ID: ${StationPrinterConfig.shopSyncId}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Last sync: $lastSyncedLabel',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          'Pending local writes: ${store.pendingSyncChanges}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    if (store.lastLiveSyncError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Last error: ${store.lastLiveSyncError}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await store.syncShopLiveOnce(force: true);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  store.isLiveSyncConnected
                                      ? 'Live sync completed.'
                                      : (store.lastLiveSyncError ??
                                            'Live sync could not reach cloud.'),
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.sync_rounded, size: 17),
                          label: const Text('Sync Now'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              store.pollPrintQueueOnce(force: true),
                          icon: const Icon(Icons.print_outlined, size: 17),
                          label: const Text('Check Print Queue'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _showShopSyncIdDialog(store),
                          icon: const Icon(Icons.hub_outlined, size: 17),
                          label: const Text('Change Shop ID'),
                        ),
                      ],
                    ),
                    const Divider(height: 24, color: Color(0xFFE4E4E7)),
                    const Text(
                      'Connected Terminals',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (store.connectedTerminals.isEmpty)
                      const Text(
                        'No terminal heartbeats synced yet. Once terminals come online with this Shop ID, they appear here.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      )
                    else
                      ...store.connectedTerminals.map((t) {
                        final isSelf = t.id == store.terminalId;
                        final diffMin = DateTime.now()
                            .toUtc()
                            .difference(t.lastSeenAt.toUtc())
                            .inMinutes;
                        final seenLabel = t.isRecentlyOnline
                            ? 'Online'
                            : (diffMin < 60
                                  ? '${diffMin}m ago'
                                  : '${(diffMin / 60).floor()}h ago');
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: t.isRecentlyOnline
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${t.name}${isSelf ? ' (This device)' : ''} • ${t.platform.toUpperCase()}'
                                  '${t.activeUser.isNotEmpty ? ' • ${t.activeUser}' : ''}'
                                  '${t.isPrinterTerminal && t.printerName.isNotEmpty ? ' • Printer: ${t.printerName}' : ''}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                              Text(
                                seenLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: t.isRecentlyOnline
                                      ? const Color(0xFF047857)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    const Divider(height: 24, color: Color(0xFFE4E4E7)),
                    const Text(
                      'Recent Print Queue Activity',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (allJobs.isEmpty)
                      const Text(
                        'No remote print jobs queued during this session.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      )
                    else
                      ...allJobs.take(8).map((job) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${job.displayTitle} from ${job.createdBy}'
                                  '${job.printerName != null && job.printerName!.isNotEmpty ? ' -> ${job.printerName}' : ''}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                              Text(
                                job.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: job.isPrinted
                                      ? const Color(0xFF047857)
                                      : job.isFailed
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showBackupFolderDialog(ErpStore store) async {
    final ctrl = TextEditingController(
      text: store.backupConfig.customFolderPath,
    );
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backup Destination Folder'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Leave blank to use the default Documents/StarGlobalCeramic_Backups folder, or enter a custom folder path (for example D:\\ShopBackups).',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Custom Backup Folder Path',
                  border: OutlineInputBorder(),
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
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null) return;
    await store.updateBackupConfig(customFolderPath: updated);
  }

  Future<void> _showShopSyncIdDialog(ErpStore store) async {
    final ctrl = TextEditingController(text: StationPrinterConfig.shopSyncId);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Shop Sync ID'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'All PCs and Phones belonging to the same shop must use the same Shop Sync ID.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Shop Sync ID',
                  border: OutlineInputBorder(),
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
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save & Sync'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null || updated.isEmpty) return;
    await StationPrinterConfig.save(
      printerTerminal: StationPrinterConfig.isPrinterTerminal,
      printerName: StationPrinterConfig.defaultPrinterName,
      silentAutoPrint: StationPrinterConfig.autoSilentPrint,
      autoSendCheckout: StationPrinterConfig.autoSendCheckoutToCashier,
      syncId: updated,
    );
    await store.syncShopLiveOnce();
  }

  Widget _buildAdminSecurityCard(BuildContext context, ErpStore store) {
    final adminAccount = store.staffAccounts
        .where((a) => a.uid == store.currentLocalUserId)
        .firstOrNull;
    final hasKey = store.adminHasRecoveryKey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Super Admin account, email & password recovery',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE4E4E7)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.admin_panel_settings_rounded,
                        color: BrandColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            adminAccount?.displayName ?? store.currentUserName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'Login Email: ${adminAccount?.email ?? 'Synced Admin'} • Quick PIN: ${(adminAccount?.hasPin ?? false) ? 'Active' : 'Not Set'}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  hasKey
                      ? 'Master Recovery Key is ACTIVE. You can reset a forgotten password offline or online from the Login screen.'
                      : 'Generate a Master Recovery Key so you can reset your Super Admin password anytime from "Forgot password?".',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: hasKey
                        ? const Color(0xFF047857)
                        : const Color(0xFF92400E),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          _showEditAdminCredentialsDialog(context, store),
                      icon: const Icon(Icons.manage_accounts_rounded, size: 18),
                      label: const Text('Change Email, Password & PIN'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _generateRecoveryKey(context, store),
                      icon: const Icon(Icons.vpn_key_rounded, size: 18),
                      label: Text(
                        hasKey
                            ? 'Rotate Recovery Key'
                            : 'Generate Recovery Key',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showEditAdminCredentialsDialog(
    BuildContext context,
    ErpStore store,
  ) async {
    final uid = store.currentLocalUserId;
    if (uid == null) return;
    final current = store.staffAccounts.where((a) => a.uid == uid).firstOrNull;
    final nameCtrl = TextEditingController(
      text: current?.displayName ?? store.currentUserName,
    );
    final emailCtrl = TextEditingController(text: current?.email ?? '');
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    bool busy = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> save() async {
            if (busy) return;
            final email = emailCtrl.text.trim();
            final name = nameCtrl.text.trim();
            final pass = passCtrl.text;
            final pin = pinCtrl.text.trim();
            if (email.isEmpty || !email.contains('@')) {
              setDialogState(() => errorText = 'Enter a valid email address.');
              return;
            }
            if (pass.isNotEmpty && pass.length < 6) {
              setDialogState(
                () => errorText = 'New password must be at least 6 characters.',
              );
              return;
            }
            if (pin.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(pin)) {
              setDialogState(() => errorText = 'Quick PIN must be 4–8 digits.');
              return;
            }
            setDialogState(() {
              busy = true;
              errorText = null;
            });
            final err = await store.updateStaffAccount(
              uid: uid,
              name: name.isEmpty ? null : name,
              email: email,
              newPassword: pass.isEmpty ? null : pass,
              newPin: pin.isEmpty ? null : pin,
            );
            if (!ctx.mounted) return;
            if (err != null) {
              setDialogState(() {
                busy = false;
                errorText = err;
              });
              return;
            }
            Navigator.pop(ctx);
            if (mounted) {
              setState(() {});
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Super Admin email/credentials updated & syncing to all devices.',
                  ),
                ),
              );
            }
          }

          return AlertDialog(
            title: const Text('Update Super Admin Login & Email'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Display Name',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Login Email',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'New Password (leave blank to keep current)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText:
                            'New Admin Quick PIN (4-8 digits, blank to keep)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
                        style: const TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(busy ? 'Saving...' : 'Save Changes'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();
    pinCtrl.dispose();
  }

  Future<void> _generateRecoveryKey(
    BuildContext context,
    ErpStore store,
  ) async {
    final key = await store.generateAdminRecoveryKey();
    if (!context.mounted) return;
    if (key == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not generate recovery key.')),
      );
      return;
    }
    if (mounted) setState(() {});
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: BrandColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Save Your Master Recovery Key')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Write down or store this Recovery Key safely. It will only be shown once and allows you to reset a forgotten Super Admin password even offline:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E11),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                key,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: key));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Recovery Key copied!')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy Key'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('I Saved It'),
          ),
        ],
      ),
    );
  }
}
