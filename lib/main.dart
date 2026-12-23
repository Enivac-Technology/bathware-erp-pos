import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/erp_models.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/bills_screen.dart';
import 'screens/credits_reminders_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/login_screen.dart';
import 'screens/packages_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/returns_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/user_management_screen.dart';
import 'screens/settings_screen.dart';
import 'services/invoice_settings_service.dart';
import 'services/print_queue_service.dart';
import 'state/erp_store.dart';
import 'theme/brand_theme.dart';
import 'widgets/barcode_label_dialog.dart';
import 'widgets/pin_number_pad.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ErpStore();
  try {
    await store.localDb.init();
    await InvoiceLetterheadConfig.load(store.localDb);
    await StationPrinterConfig.load(store.localDb);
    await store.init();
    // Connect live to Firebase before showing LoginScreen so cloud accounts,
    // updated passwords/PINs, and shop data are immediately ready online.
    await store.syncShopLiveOnce().timeout(
      const Duration(seconds: 4),
      onTimeout: () {},
    );
  } catch (error) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: SelectableText(
                'Shop data could not be opened.\n\n$error\n\nCheck storage permissions and available disk space, then restart. Your data files have been kept.',
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  runApp(BathwareErpApp(store: store));
}

class BathwareErpApp extends StatelessWidget {
  final ErpStore store;

  const BathwareErpApp({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Star Global Ceramic — ERP & POS',
      debugShowCheckedModeBanner: false,
      theme: BrandTheme.lightTheme,
      home: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final page = store.isAuthenticated
              ? MainErpShell(store: store)
              : LoginScreen(store: store);
          return Column(
            children: [
              SizedBox(
                child: store.localSaveError == null
                    ? null
                    : Material(
                        color: const Color(0xFFFEE2E2),
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  store.localSaveError!,
                                  style: const TextStyle(
                                    color: Color(0xFF991B1B),
                                  ),
                                ),
                                TextButton(
                                  onPressed: store.isSavingLocally
                                      ? null
                                      : store.retryLocalSave,
                                  child: const Text('Retry saving'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
              SizedBox(
                height: store.isSavingLocally ? 2 : 0,
                child: store.isSavingLocally
                    ? const LinearProgressIndicator(minHeight: 2)
                    : null,
              ),
              _RemotePrintQueueBanner(store: store),
              Expanded(child: page),
            ],
          );
        },
      ),
    );
  }
}

class _RemotePrintQueueBanner extends StatefulWidget {
  final ErpStore store;

  const _RemotePrintQueueBanner({required this.store});

  @override
  State<_RemotePrintQueueBanner> createState() =>
      _RemotePrintQueueBannerState();
}

class _RemotePrintQueueBannerState extends State<_RemotePrintQueueBanner> {
  bool _isPrinting = false;
  bool _popupOpen = false;
  final Set<String> _promptedJobIds = <String>{};

  Future<void> _printJobNow(BuildContext context, PrintQueueJob job) async {
    if (_isPrinting) return;
    setState(() => _isPrinting = true);
    try {
      var ok = await widget.store.printIncomingJob(job);
      if (!ok && context.mounted) {
        try {
          final chosen = await pickAnyWindowsPrinter(context);
          if (chosen != null) {
            ok = await widget.store.printIncomingJob(
              job,
              explicitPrinter: chosen,
            );
          }
        } catch (error) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('$error')),
            );
          }
        }
      }
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  void _maybeShowIncomingPopup(PrintQueueJob job) {
    final autoFailed =
        (job.errorMessage != null && job.errorMessage!.isNotEmpty) ||
        widget.store.remotePrintStatusIsError;
    if (_popupOpen ||
        job.isPrinted ||
        _promptedJobIds.contains(job.id) ||
        (StationPrinterConfig.autoSilentPrint && !autoFailed)) {
      return;
    }
    _promptedJobIds.add(job.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _popupOpen || job.isPrinted) return;
      _popupOpen = true;
      final bill = job.tryParseBill();
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.print_rounded, color: BrandColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Incoming Bill #${job.billNumber}',
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
          content: Text(
            'Sent live from ${job.createdBy}.'
            '${bill != null ? '\nTotal: Rs. ${bill.grandTotal.toStringAsFixed(0)} (${bill.lines.where((l) => !l.isPackageChild).length} item(s))' : ''}'
            '\nClick Print Now to print on this Cashier PC.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
            if (bill != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  showBillReceiptDialog(context, bill, store: widget.store);
                },
                icon: const Icon(Icons.receipt_long, size: 16),
                label: const Text('View Bill'),
              ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _printJobNow(context, job);
              },
              icon: const Icon(Icons.print, size: 16),
              label: const Text('Print Now'),
            ),
          ],
        ),
      ).whenComplete(() => _popupOpen = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    if (StationPrinterConfig.isPrinterTerminal) {
      if (store.incomingPrintJobs.isEmpty) {
        return const SizedBox.shrink();
      }
      final unprintedJobs =
          store.incomingPrintJobs.where((j) => !j.isPrinted).toList();
      final job =
          unprintedJobs.isNotEmpty ? unprintedJobs.first : store.incomingPrintJobs.first;
      final extraCount = unprintedJobs.length;
      final isPrinted = job.isPrinted;
      if (!isPrinted) {
        _maybeShowIncomingPopup(job);
      }
      final hasError =
          (job.errorMessage != null && job.errorMessage!.isNotEmpty) ||
          store.remotePrintStatusIsError;
      final bg = isPrinted
          ? const Color(0xFFDCFCE7)
          : hasError
          ? const Color(0xFFFEF3C7)
          : const Color(0xFFDBEAFE);
      final fg = isPrinted
          ? const Color(0xFF166534)
          : hasError
          ? const Color(0xFF92400E)
          : const Color(0xFF1E40AF);

      return Material(
        color: bg,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  isPrinted
                      ? Icons.check_circle
                      : Icons.notifications_active,
                  color: fg,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isPrinted
                        ? 'Printed ${job.displayTitle} from ${job.createdBy}'
                              '${job.printerName != null ? ' (${job.printerName})' : ''}'
                        : 'New ${job.displayTitle} from ${job.createdBy} — Ready to Print'
                              '${extraCount > 1 ? ' (+${extraCount - 1} more)' : ''}'
                              '${job.errorMessage != null && job.errorMessage!.isNotEmpty ? ' • ${job.errorMessage}' : ''}',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (!isPrinted)
                  Flexible(
                    fit: FlexFit.loose,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (job.tryParseBill() != null)
                          OutlinedButton.icon(
                            onPressed: _isPrinting
                                ? null
                                : () {
                                    final parsed = job.tryParseBill();
                                    if (parsed != null) {
                                      showBillReceiptDialog(
                                        context,
                                        parsed,
                                        store: store,
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.receipt_long, size: 16),
                            label: const Text('View Bill'),
                          ),
                        FilledButton.icon(
                          onPressed: _isPrinting
                              ? null
                              : () => _printJobNow(context, job),
                          icon: const Icon(Icons.print, size: 16),
                          label: Text(_isPrinting ? 'Printing...' : 'Print Now'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: Icon(Icons.close, color: fg, size: 18),
                  onPressed: () => store.dismissIncomingPrintJob(job.id),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (store.sentPrintJobs.isEmpty) {
      return const SizedBox.shrink();
    }
    final PrintQueueJob latest = store.sentPrintJobs.first;
    final bg = latest.isPrinted
        ? const Color(0xFFDCFCE7)
        : latest.isFailed
        ? const Color(0xFFFEE2E2)
        : const Color(0xFFFEF3C7);
    final fg = latest.isPrinted
        ? const Color(0xFF166534)
        : latest.isFailed
        ? const Color(0xFF991B1B)
        : const Color(0xFF92400E);
    final statusText = latest.isPrinted
        ? '${latest.displayTitle}: Printed'
              '${latest.printerName != null && latest.printerName!.isNotEmpty ? ' (${latest.printerName})' : ''}'
        : latest.isFailed
        ? '${latest.displayTitle}: Print failed (${latest.errorMessage ?? 'error'})'
        : '${latest.displayTitle}: Sent to Cashier...';

    return Material(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Icon(
                latest.isPrinted
                    ? Icons.check_circle
                    : latest.isFailed
                    ? Icons.error_outline
                    : Icons.cloud_upload_outlined,
                color: fg,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                icon: Icon(Icons.close, color: fg, size: 16),
                onPressed: () => store.dismissSentPrintJob(latest.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MainErpShell extends StatefulWidget {
  final ErpStore store;

  const MainErpShell({super.key, required this.store});

  @override
  State<MainErpShell> createState() => _MainErpShellState();
}

class _MainErpShellState extends State<MainErpShell> {
  int _selectedIndex = 0;

  void _selectTab(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final isCashier = store.currentRole == UserRole.cashier;

    // Requirement 5: Cashier can ONLY access POS Billing
    final activeIndex = isCashier ? 1 : _selectedIndex;

    final pages = <Widget>[
      AdminDashboardScreen(store: store, onNavigateTab: _selectTab),
      PosScreen(store: store),
      InventoryScreen(store: store),
      PackagesScreen(store: store, onGoToPos: () => _selectTab(1)),
      CreditsRemindersScreen(store: store),
      BillsScreen(store: store),
      CustomersScreen(store: store),
      SuppliersScreen(store: store),
      UserManagementScreen(store: store),
      ReportsScreen(store: store),
      ReturnsScreen(store: store),
      SettingsScreen(store: store),
      ExpensesScreen(store: store),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 780;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: BrandColors.obsidian,
            foregroundColor: Colors.white,
            elevation: 0,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(2),
              child: Container(
                height: 2,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      BrandColors.primary,
                      BrandColors.primaryDark,
                      BrandColors.charcoalBorder,
                    ],
                  ),
                ),
              ),
            ),
            title: Row(
              children: [
                const StarGlobalLogo(
                  size: 36,
                  borderRadius: 8,
                  padding: EdgeInsets.all(2),
                  showBorder: false,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    children: [
                      const Flexible(
                        child: Text(
                          'STAR GLOBAL',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (isWide) ...[
                        const SizedBox(width: 6),
                        const Text(
                          'CERAMIC',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.0,
                            color: BrandColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ] else
                        const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: BrandColors.charcoalElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: BrandColors.charcoalBorder,
                            ),
                          ),
                          child: Text(
                            isCashier
                                ? 'Cashier POS • ${store.currentUserName}'
                                : 'Admin Control',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: BrandColors.textLightOnDark,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: store.isLiveSyncConnected
                        ? const Color(0xFF065F46)
                        : store.isCloudQuotaExceeded
                        ? const Color(0xFF991B1B)
                        : const Color(0xFF78350F),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: store.isLiveSyncConnected
                          ? const Color(0xFF34D399)
                          : store.isCloudQuotaExceeded
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFFBBF24),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        store.isLiveSyncConnected
                            ? Icons.cloud_done_rounded
                            : store.isCloudQuotaExceeded
                            ? Icons.hourglass_bottom_rounded
                            : Icons.cloud_off_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        store.isLiveSyncConnected
                            ? 'LIVE'
                            : store.isCloudQuotaExceeded
                            ? 'QUOTA'
                            : store.isOfflineMode
                            ? 'OFFLINE'
                            : 'SYNCING',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isCashier &&
                  store.allowsDemoLogin &&
                  !store.isReducedStockCashier)
                IconButton(
                  tooltip: 'Switch to low stock cashier',
                  icon: const Icon(Icons.switch_account),
                  onPressed: store.switchToLowStockCashier,
                ),
              // Live Admin Return Approval Code Pop-up Button (Admin ONLY!)
              if (!isCashier && store.pendingApprovals.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: BrandColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.notifications_active, size: 18),
                    label: Text(
                      'Admin Code (${store.pendingApprovals.length})',
                    ),
                    onPressed: () => _showAdminPopUpCodesDialog(context, store),
                  ),
                ),

              IconButton(
                tooltip: 'Switch Staff (Quick PIN)',
                icon: const Icon(Icons.dialpad_rounded),
                onPressed: () => _showSwitchStaffPinDialog(context, store),
              ),
              IconButton(
                tooltip: 'Logout',
                icon: const Icon(Icons.logout_rounded),
                onPressed: store.logout,
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide && !isCashier)
                _DarkErpSidebar(
                  selectedIndex: activeIndex,
                  extended: constraints.maxWidth >= 1100,
                  lowStockCount: store.lowStockProducts.length,
                  userName: store.currentUserName,
                  isOffline: store.isOfflineMode,
                  isQuotaExceeded: store.isCloudQuotaExceeded,
                  isSyncing: store.isSyncing,
                  pendingCount: store.pendingSyncChanges,
                  syncError: store.lastSyncError,
                  syncMessage: store.syncService.syncStatusMessage,
                  onRetrySync: () => store.syncNow(),
                  onSelect: _selectTab,
                ),
              Expanded(child: pages[activeIndex]),
            ],
          ),
          drawer: (!isWide && !isCashier)
              ? Drawer(
                  backgroundColor: BrandColors.obsidian,
                  width: 260,
                  child: SafeArea(
                    child: _DarkErpSidebar(
                      selectedIndex: activeIndex,
                      extended: true,
                      lowStockCount: store.lowStockProducts.length,
                      userName: store.currentUserName,
                      isOffline: store.isOfflineMode,
                      isQuotaExceeded: store.isCloudQuotaExceeded,
                      isSyncing: store.isSyncing,
                      pendingCount: store.pendingSyncChanges,
                      syncError: store.lastSyncError,
                      syncMessage: store.syncService.syncStatusMessage,
                      onRetrySync: () => store.syncNow(),
                      onSelect: (index) {
                        Navigator.of(context).pop();
                        _selectTab(index);
                      },
                    ),
                  ),
                )
              : null,
          bottomNavigationBar: null,
        );
      },
    );
  }

  Future<void> _showSwitchStaffPinDialog(
    BuildContext context,
    ErpStore store,
  ) async {
    final pinCtrl = TextEditingController();
    final pinFocusNode = FocusNode();
    bool obscure = true;
    bool busy = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> submit() async {
              final pin = pinCtrl.text.trim();
              if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
                setDialogState(() {
                  errorText = 'Enter a 4 to 8 digit staff or admin PIN.';
                });
                return;
              }
              setDialogState(() {
                busy = true;
                errorText = null;
              });
              final err = await store.loginWithPin(pin: pin);
              if (!ctx.mounted) return;
              if (err != null) {
                setDialogState(() {
                  busy = false;
                  errorText = err;
                });
                return;
              }
              Navigator.of(ctx).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Switched to ${store.currentUserName} (${store.currentRole == UserRole.admin ? 'Admin' : 'Cashier POS'}).',
                    ),
                  ),
                );
              }
            }

            return AlertDialog(
              title: const Text('Switch Staff by PIN'),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 340,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current user: ${store.currentUserName.isEmpty ? store.currentRole.name : store.currentUserName}\nTap numbers below or type a staff / admin PIN.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: pinCtrl,
                        focusNode: pinFocusNode,
                        autofocus: true,
                        obscureText: obscure,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(8),
                        ],
                        onChanged: (_) {
                          if (errorText != null) {
                            setDialogState(() => errorText = null);
                          }
                        },
                        onSubmitted: (_) => busy ? null : submit(),
                        decoration: InputDecoration(
                          labelText: 'Staff / Admin PIN',
                          errorText: errorText,
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setDialogState(() => obscure = !obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      PinNumberPad(
                        controller: pinCtrl,
                        inputFocusNode: pinFocusNode,
                        enabled: !busy,
                        buttonHeight: 42,
                        onChanged: () => setDialogState(() => errorText = null),
                        onSubmit: busy ? null : submit,
                      ),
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
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'Switching...' : 'Switch'),
                ),
              ],
            );
          },
        );
      },
    );
    pinCtrl.dispose();
    pinFocusNode.dispose();
  }

  void _showAdminPopUpCodesDialog(BuildContext context, ErpStore store) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final pending = store.pendingApprovals;
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.security, color: Colors.deepOrange),
                  SizedBox(width: 8),
                  Expanded(child: Text('Admin Return / Cancel Pop-up Codes')),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: pending.isEmpty
                    ? const Text('No pending cashier approval requests.')
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: pending.map((req) {
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${req.invoiceNo} (${req.actionType}) — Rs. ${req.billTotal.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              'Cashier: ${req.requestedByCashier} | ${req.reason}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SelectableText(
                                  req.approvalCode,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.deepOrange,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Reject / Dismiss Request',
                                  icon: const Icon(
                                    Icons.cancel_outlined,
                                    color: Colors.red,
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    store.rejectReturnApproval(req.id);
                                    setDialogState(() {});
                                  },
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _SidebarNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;

  const _SidebarNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
  });
}

class _DarkErpSidebar extends StatelessWidget {
  final int selectedIndex;
  final bool extended;
  final int lowStockCount;
  final String userName;
  final bool isOffline;
  final bool isQuotaExceeded;
  final bool isSyncing;
  final int pendingCount;
  final String? syncError;
  final String syncMessage;
  final Future<String> Function() onRetrySync;
  final ValueChanged<int> onSelect;

  const _DarkErpSidebar({
    required this.selectedIndex,
    required this.extended,
    required this.lowStockCount,
    required this.userName,
    required this.isOffline,
    this.isQuotaExceeded = false,
    required this.isSyncing,
    required this.pendingCount,
    required this.syncError,
    required this.syncMessage,
    required this.onRetrySync,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final items = <_SidebarNavItem>[
      const _SidebarNavItem(
        icon: Icons.dashboard_outlined,
        selectedIcon: Icons.dashboard_rounded,
        label: 'Admin Dashboard',
      ),
      const _SidebarNavItem(
        icon: Icons.point_of_sale_outlined,
        selectedIcon: Icons.point_of_sale_rounded,
        label: 'POS & Box Billing',
      ),
      _SidebarNavItem(
        icon: Icons.inventory_2_outlined,
        selectedIcon: Icons.inventory_2_rounded,
        label: 'Tiles, Stock & Labels',
        badgeCount: lowStockCount,
      ),
      const _SidebarNavItem(
        icon: Icons.redeem_outlined,
        selectedIcon: Icons.redeem_rounded,
        label: 'Custom Packages',
      ),
      const _SidebarNavItem(
        icon: Icons.event_note_outlined,
        selectedIcon: Icons.event_note_rounded,
        label: 'Credits & Reminders',
      ),
      const _SidebarNavItem(
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long_rounded,
        label: 'Bills & Invoices',
      ),
      const _SidebarNavItem(
        icon: Icons.people_outline_rounded,
        selectedIcon: Icons.people_rounded,
        label: 'Customers',
      ),
      const _SidebarNavItem(
        icon: Icons.local_shipping_outlined,
        selectedIcon: Icons.local_shipping_rounded,
        label: 'Suppliers',
      ),
      const _SidebarNavItem(
        icon: Icons.manage_accounts_outlined,
        selectedIcon: Icons.manage_accounts_rounded,
        label: 'User Management',
      ),
      const _SidebarNavItem(
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics_rounded,
        label: 'Reports',
      ),
      const _SidebarNavItem(
        icon: Icons.assignment_return_outlined,
        selectedIcon: Icons.assignment_return,
        label: 'Returns & Damage',
      ),
      const _SidebarNavItem(
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        label: 'Settings',
      ),
      const _SidebarNavItem(
        icon: Icons.account_balance_wallet_outlined,
        selectedIcon: Icons.account_balance_wallet_rounded,
        label: 'Daily Expenses',
      ),
    ];

    final displayUser = userName.trim().isNotEmpty
        ? userName.trim()
        : 'Administrator';

    final Color dotColor;
    final String statusLabel;
    if (isSyncing) {
      dotColor = const Color(0xFF38BDF8);
      statusLabel = 'Syncing saved data...';
    } else if (isQuotaExceeded) {
      dotColor = const Color(0xFFF59E0B);
      statusLabel = 'Cloud quota limit · Saved local';
    } else if (isOffline) {
      dotColor = const Color(0xFFF59E0B);
      statusLabel = pendingCount > 0
          ? 'Saved locally ($pendingCount queued)'
          : 'Offline · Local storage';
    } else if (syncError != null) {
      dotColor = const Color(0xFFEF4444);
      statusLabel = 'Local data safe · Sync details';
    } else if (pendingCount > 0) {
      dotColor = const Color(0xFFF59E0B);
      statusLabel = 'Pending ($pendingCount)';
    } else {
      dotColor = const Color(0xFF10B981);
      statusLabel = 'Saved locally · Cloud synced';
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: extended ? 252 : 76,
      height: double.infinity,
      decoration: const BoxDecoration(
        color: BrandColors.obsidian,
        border: Border(
          right: BorderSide(color: BrandColors.charcoalBorder, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (extended)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: BrandColors.charcoal,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: BrandColors.charcoalBorder),
                ),
                child: const Row(
                  children: [
                    StarGlobalLogo(
                      size: 38,
                      borderRadius: 9,
                      padding: EdgeInsets.all(2),
                      showBorder: false,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'STAR GLOBAL',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'CERAMIC ERP',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2.0,
                              color: BrandColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: StarGlobalLogo(
                  size: 38,
                  borderRadius: 9,
                  padding: EdgeInsets.all(2),
                  showBorder: false,
                ),
              ),
            ),

          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.symmetric(
                horizontal: extended ? 12 : 10,
                vertical: 4,
              ),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 5),
              itemBuilder: (context, index) {
                final item = items[index];
                final isSelected = selectedIndex == index;
                return _SidebarTile(
                  item: item,
                  isSelected: isSelected,
                  extended: extended,
                  onTap: () => onSelect(index),
                );
              },
            ),
          ),

          // Bottom User & Auto-Sync Status Footer
          InkWell(
            onTap: () => _showSyncStatusDialog(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: EdgeInsets.fromLTRB(
                extended ? 12 : 10,
                10,
                extended ? 12 : 10,
                extended ? 14 : 10,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: extended ? 12 : 0,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: BrandColors.charcoal,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: syncError != null
                      ? BrandColors.primaryDeep
                      : BrandColors.charcoalBorder,
                ),
              ),
              child: extended
                  ? Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: BrandColors.primary,
                          child: Text(
                            displayUser[0].toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                displayUser,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      statusLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: syncError != null
                                            ? const Color(0xFFFCA5A5)
                                            : BrandColors.textLightOnDark,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Tooltip(
                        message: '$displayUser ($statusLabel)',
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: BrandColors.primary,
                          child: Text(
                            displayUser[0].toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSyncStatusDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cloud & Local Sync Status'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(syncMessage, style: const TextStyle(fontSize: 13.5)),
                if (syncError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: SelectableText(
                      syncError!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF991B1B),
                      ),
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
            child: const Text('Close'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.sync_rounded, size: 17),
            label: const Text('Sync Now'),
            onPressed: () async {
              Navigator.pop(ctx);
              final msg = await onRetrySync();
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(msg)));
              }
            },
          ),
        ],
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final _SidebarNavItem item;
  final bool isSelected;
  final bool extended;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.item,
    required this.isSelected,
    required this.extended,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final iconWidget = Badge(
      isLabelVisible: item.badgeCount > 0,
      backgroundColor: BrandColors.primary,
      label: Text(
        '${item.badgeCount}',
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
      ),
      child: Icon(
        isSelected ? item.selectedIcon : item.icon,
        size: 20,
        color: isSelected ? Colors.white : BrandColors.textLightOnDark,
      ),
    );

    final tile = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: BrandColors.charcoalElevated,
        splashColor: BrandColors.charcoalBorder,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: extended ? 12 : 0,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: isSelected
                ? const LinearGradient(
                    colors: [BrandColors.primary, BrandColors.primaryDark],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  )
                : null,
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: BrandColors.primary.withValues(alpha: 0.32),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: extended
              ? Row(
                  children: [
                    iconWidget,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFFD4D4D8),
                        ),
                      ),
                    ),
                  ],
                )
              : Center(child: iconWidget),
        ),
      ),
    );

    return extended ? tile : Tooltip(message: item.label, child: tile);
  }
}
