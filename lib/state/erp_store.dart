import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models/erp_models.dart';
import '../services/backup_export_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/firebase_sync_service.dart';
import '../services/invoice_print_service.dart';
import '../services/invoice_settings_service.dart';
import '../services/local_db_service.dart';
import '../services/local_auth_service.dart';
import '../services/device_sync_service.dart';
import '../services/label_print_service.dart';
import '../services/print_queue_service.dart';
import '../services/shop_live_sync_service.dart';
import '../services/thermal_print_service.dart';

typedef PrintBillDelegate = Future<bool> Function(
  SaleBill bill,
  InvoiceLetterhead letterhead, {
  Printer? printer,
});
typedef PrintLabelsDelegate = Future<bool> Function({
  required ProductItem product,
  required StockBatch batch,
  required int count,
  required int startSequence,
  bool boxMode,
  Printer? printer,
});
typedef ListPrintersDelegate = Future<List<Printer>> Function();
typedef NotifyPrintJobDelegate = Future<bool> Function({
  required String title,
  required String body,
});

class BillReturnScanMatch {
  final int lineIndex;
  final BillLineItem line;
  final int suggestedQty;
  final bool isBoxScan;
  final String? matchedBatchId;

  const BillReturnScanMatch({
    required this.lineIndex,
    required this.line,
    required this.suggestedQty,
    required this.isBoxScan,
    this.matchedBatchId,
  });
}

class TerminalStatusEntry {
  final String id;
  final String name;
  final String platform;
  final bool isPrinterTerminal;
  final String printerName;
  final String activeUser;
  final int pendingChanges;
  final DateTime lastSeenAt;

  const TerminalStatusEntry({
    required this.id,
    required this.name,
    required this.platform,
    required this.isPrinterTerminal,
    required this.printerName,
    required this.activeUser,
    required this.pendingChanges,
    required this.lastSeenAt,
  });

  bool get isRecentlyOnline =>
      DateTime.now().toUtc().difference(lastSeenAt.toUtc()).inMinutes < 6;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'platform': platform,
    'isPrinterTerminal': isPrinterTerminal,
    'printerName': printerName,
    'activeUser': activeUser,
    'pendingChanges': pendingChanges,
    'lastSeenAt': lastSeenAt.toUtc().toIso8601String(),
  };

  factory TerminalStatusEntry.fromMap(Map<String, dynamic> map) {
    final parsed = DateTime.tryParse(map['lastSeenAt']?.toString() ?? '');
    return TerminalStatusEntry(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Terminal',
      platform: map['platform']?.toString() ?? 'windows',
      isPrinterTerminal: map['isPrinterTerminal'] == true,
      printerName: map['printerName']?.toString() ?? '',
      activeUser: map['activeUser']?.toString() ?? '',
      pendingChanges: (map['pendingChanges'] as num?)?.toInt() ?? 0,
      lastSeenAt: parsed ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

class ErpStore extends ChangeNotifier with WidgetsBindingObserver {
  final LocalDbService localDb;
  final bool _inMemory;
  final bool _automaticSync;
  final Duration _syncRetryInterval;
  final DeviceSyncService deviceSync;
  final PrintQueueService printQueue;
  final ShopLiveSyncService shopLiveSync;
  final PrintBillDelegate _printBillDelegate;
  final PrintLabelsDelegate _printLabelsDelegate;
  final ListPrintersDelegate _listPrintersDelegate;
  final NotifyPrintJobDelegate _notifyPrintJobDelegate;
  late final LocalAuthService localAuth = LocalAuthService(localDb);
  String? _localUserId;
  String? get currentLocalUserId => _localUserId;
  bool get needsLocalSetup => localAuth.needsSetup;
  bool get allowsDemoLogin =>
      _inMemory || const bool.fromEnvironment('ENABLE_DEMO_LOGIN');
  bool get isLocalSession => _localUserId != null;
  String? localSaveError;
  Future<void> _localWrites = Future.value();
  bool _initialized = false;
  bool _disposed = false;
  int _idSeq = 0;
  int _pendingLocalWrites = 0;
  String _nextId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}';
  bool get isSavingLocally => _pendingLocalWrites > 0;
  Future<void> flushLocalWrites() => _localWrites;
  void retryLocalSave() =>
      _markDirtyAndNotify(Set<String>.of(dirtyCollections));
  final FirebaseSyncService syncService = FirebaseSyncService();

  // Auth & Role state
  bool isAuthenticated = false;
  bool isTaxDemo = false;
  bool isReducedStockCashier = false;

  int stockQuantityForDisplay(int actualQuantity) {
    if (!isReducedStockCashier && !isTaxDemo) return actualQuantity;
    return actualQuantity <= 0 ? 0 : max(1, (actualQuantity / 2).ceil());
  }

  /// True when normal Cashiers should not see exact stock counts on POS / dialogs.
  bool get shouldHideExactStock =>
      isAuthenticated &&
      currentRole == UserRole.cashier &&
      !isReducedStockCashier &&
      InvoiceLetterheadConfig.hideStockFromCashier;

  void notifySettingsChanged() => _markDirtyAndNotify({'letterhead'});

  final Set<String> hiddenFromDemoDashboard = <String>{};
  UserRole currentRole = UserRole.admin;
  String currentUserName = '';
  bool isOfflineMode = true;
  bool isSyncing = false;
  int pendingSyncChanges = 0;
  String? lastSyncError;
  final Set<String> dirtyCollections = {};
  Timer? _autoSyncTimer;
  Timer? _syncRetryTimer;
  Timer? _printQueueTimer;
  Timer? _liveSyncTimer;
  Timer? _livePushDebounce;
  Timer? _maintenanceTimer;
  Timer? _startupBackupTimer;
  bool _isPollingPrintQueue = false;
  bool isLiveSyncConnected = false;
  bool isCloudQuotaExceeded = false;
  DateTime? _quotaPausedUntil;
  DateTime? lastLiveSyncedAt;
  String? lastLiveSyncError;

  bool get _isQuotaPaused =>
      _quotaPausedUntil != null && DateTime.now().isBefore(_quotaPausedUntil!);

  void _recordQuotaHit() {
    isCloudQuotaExceeded = true;
    isOfflineMode = false;
    _quotaPausedUntil = DateTime.now().add(const Duration(minutes: 5));
  }

  void _clearQuotaPause() {
    isCloudQuotaExceeded = false;
    _quotaPausedUntil = null;
  }
  int _liveSyncFailureStreak = 0;
  int _liveSyncTickCount = 0;
  int _printQueueFailureStreak = 0;
  int _printQueueTickCount = 0;
  int _changeRevision = 0;

  // Daily Backup & Multi-Terminal Diagnostics state
  BackupConfig backupConfig = const BackupConfig();
  bool isBackingUp = false;
  String? lastBackupError;
  String _terminalId = '';
  String get terminalId => _terminalId;
  DateTime? _lastHeartbeatAt;
  String _lastHeartbeatSignature = '';
  final List<TerminalStatusEntry> connectedTerminals = [];

  // Remote Cloud Print Queue state
  final List<PrintQueueJob> incomingPrintJobs = [];
  final List<PrintQueueJob> sentPrintJobs = [];
  final Set<String> _handledRemoteJobIds = <String>{};
  final Set<String> _printingRemoteJobIds = <String>{};
  final Map<String, String> _pendingPrintedAcks = <String, String>{};
  final List<Map<String, dynamic>> _pendingOutgoingPrints =
      <Map<String, dynamic>>[];
  String? remotePrintStatusMessage;
  bool remotePrintStatusIsError = false;

  // Staff accounts are persisted locally; cloud availability never gates access.
  final List<AppUserAccount> staffAccounts = [];
  bool isLoadingStaff = false;
  String? staffError;

  // Data Collections
  final List<ProductItem> products = [];

  /// Present shared-code components as one product without merging their stock.
  /// Derived from saved records so existing multipart products are grouped too.
  List<InventoryProductGroup> get inventoryProducts {
    final componentCodes = products
        .where((p) => p.component.isNotEmpty)
        .map((p) => p.sku.trim().toLowerCase())
        .toSet();
    final groups = <String, List<ProductItem>>{};
    for (final product in products) {
      final code = product.sku.trim().toLowerCase();
      final key = componentCodes.contains(code)
          ? 'code:$code'
          : 'id:${product.id}';
      groups.putIfAbsent(key, () => []).add(product);
    }
    return groups.values.map((parts) {
      final ids = parts.map((p) => p.id).toSet();
      final bundle = packages
          .where(
            (package) =>
                package.code.trim().toLowerCase() ==
                    parts.first.sku.trim().toLowerCase() &&
                package.items.map((entry) => entry.productId).toSet().length ==
                    ids.length &&
                package.items.every((entry) => ids.contains(entry.productId)),
          )
          .firstOrNull;
      return InventoryProductGroup(parts: parts, bundle: bundle);
    }).toList();
  }

  final List<CustomPackageBundle> packages = [];
  List<CustomPackageBundle> get customPackages =>
      packages.where((package) => !package.isProductSet).toList();
  final List<SaleBill> bills = [];
  final List<ReturnApprovalRequest> approvalRequests = [];
  final List<SupplierPaymentReminder> supplierReminders = [];
  final List<CustomerRecord> customers = [];
  final List<SupplierRecord> suppliers = [];
  final List<ShopExpense> expenses = [];

  // Active POS Cart
  final List<BillLineItem> cartLines = [];
  CustomerRecord? selectedCartCustomer;
  CustomerDiscountType billDiscountType = CustomerDiscountType.none;
  double billDiscountValue = 0.0;

  ErpStore()
    : localDb = LocalDbService(),
      _inMemory = false,
      _automaticSync = true,
      _syncRetryInterval = const Duration(seconds: 30),
      deviceSync = DeviceSyncService(),
      printQueue = PrintQueueService(),
      shopLiveSync = ShopLiveSyncService(),
      _printBillDelegate = InvoicePrintService.printBill,
      _printLabelsDelegate = LabelPrintService.printLabels,
      _listPrintersDelegate = Printing.listPrinters,
      _notifyPrintJobDelegate = ThermalPrintService.notifyPrintJob;
  ErpStore.withLocalDb(
    this.localDb, {
    DeviceSyncService? deviceSync,
    PrintQueueService? printQueue,
    ShopLiveSyncService? shopLiveSync,
    PrintBillDelegate? printBillDelegate,
    PrintLabelsDelegate? printLabelsDelegate,
    ListPrintersDelegate? listPrintersDelegate,
    NotifyPrintJobDelegate? notifyPrintJobDelegate,
    bool automaticSync = false,
    Duration syncRetryInterval = const Duration(seconds: 30),
  }) : _inMemory = false,
       _automaticSync = automaticSync,
       _syncRetryInterval = syncRetryInterval,
       deviceSync = deviceSync ?? DeviceSyncService(),
       printQueue = printQueue ?? PrintQueueService(),
       shopLiveSync = shopLiveSync ?? ShopLiveSyncService(),
       _printBillDelegate = printBillDelegate ?? InvoicePrintService.printBill,
       _printLabelsDelegate =
           printLabelsDelegate ?? LabelPrintService.printLabels,
       _listPrintersDelegate = listPrintersDelegate ?? Printing.listPrinters,
       _notifyPrintJobDelegate =
           notifyPrintJobDelegate ?? ThermalPrintService.notifyPrintJob;

  /// A separate, disposable store for tests. Never opens application data files
  /// or pushes test fixtures to Firebase, even if init() or syncNow() is called.
  ErpStore.inMemory()
    : localDb = LocalDbService.disabled(),
      _inMemory = true,
      _automaticSync = false,
      _syncRetryInterval = const Duration(seconds: 30),
      deviceSync = DeviceSyncService(),
      printQueue = PrintQueueService(),
      shopLiveSync = ShopLiveSyncService(),
      _printBillDelegate = InvoicePrintService.printBill,
      _printLabelsDelegate = LabelPrintService.printLabels,
      _listPrintersDelegate = Printing.listPrinters,
      _notifyPrintJobDelegate = ThermalPrintService.notifyPrintJob {
    isOfflineMode = true;
  }

  bool isBillShownInDemoDashboard(SaleBill bill) =>
      !hiddenFromDemoDashboard.contains(bill.id);

  void setBillShownInDemoDashboard(SaleBill bill, bool shown) {
    if (shown) {
      hiddenFromDemoDashboard.remove(bill.id);
    } else {
      hiddenFromDemoDashboard.add(bill.id);
    }
    notifyListeners();
  }

  List<SaleBill> get demoDashboardBills =>
      ((isTaxDemo || isReducedStockCashier)
              ? dashboardBills
              : bills.where(isBillShownInDemoDashboard))
          .take(4)
          .toList();

  List<SaleBill> get dashboardBills {
    if (!isTaxDemo && !isReducedStockCashier) return bills;
    const dailyLimitInCents = 3000000;
    final byDay = <DateTime, List<SaleBill>>{};
    for (final bill in bills) {
      if (!isBillShownInDemoDashboard(bill) ||
          bill.status != BillStatus.completed ||
          !bill.grandTotal.isFinite ||
          bill.grandTotal <= 0 ||
          bill.grandTotal >= 30000)
        continue;
      final cents = (bill.grandTotal * 100).round();
      if (cents <= 0 || cents >= dailyLimitInCents) continue;
      final date = bill.createdAt.toLocal();
      final day = DateTime(date.year, date.month, date.day);
      byDay.putIfAbsent(day, () => []).add(bill);
    }
    final selected = <SaleBill>[];
    for (final entry in byDay.entries) {
      final day = entry.key;
      final random = Random(day.year * 10000 + day.month * 100 + day.day);
      final targetCount = 1 + random.nextInt(3);
      final candidates = entry.value..sort((a, b) => a.id.compareTo(b.id));
      candidates.shuffle(random);
      var dailyTotal = 0;
      var count = 0;
      for (final bill in candidates) {
        final cents = (bill.grandTotal * 100).round();
        if (dailyTotal + cents >= dailyLimitInCents) continue;
        selected.add(bill);
        dailyTotal += cents;
        if (++count == targetCount) break;
      }
    }
    selected.sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate == 0 ? a.id.compareTo(b.id) : byDate;
    });
    return selected;
  }

  Future<void> init() async {
    if (_inMemory || _initialized) return;
    _initialized = true;
    await localDb.init();
    if (!localDb.isAvailable) {
      _initialized = false;
      throw StateError(
        'Local storage could not be opened. Check disk permissions and restart.',
      );
    }
    await localAuth.init();
    await _initTerminalId();
    backupConfig = await BackupExportService.loadConfig(localDb);
    await _loadRemotePrintCache();
    final snapshot = await localDb.loadAll();
    products
      ..clear()
      ..addAll(snapshot.products);
    packages
      ..clear()
      ..addAll(snapshot.packages);
    bills
      ..clear()
      ..addAll(snapshot.bills);
    approvalRequests
      ..clear()
      ..addAll(snapshot.approvals);
    supplierReminders
      ..clear()
      ..addAll(snapshot.reminders);
    customers
      ..clear()
      ..addAll(snapshot.customers);
    suppliers
      ..clear()
      ..addAll(snapshot.suppliers);
    expenses
      ..clear()
      ..addAll(snapshot.expenses);
    expenses.sort((a, b) => b.date.compareTo(a.date));
    pendingSyncChanges = snapshot.pendingSyncChanges;
    dirtyCollections
      ..clear()
      ..addAll(snapshot.dirtyCollections);

    syncService.syncStatusMessage = 'Saved on this device. Cloud sync runs automatically when internet is available.';
    if (_automaticSync) {
      WidgetsBinding.instance.addObserver(this);
      _syncRetryTimer = Timer.periodic(_syncRetryInterval, (_) {
        if (!_isQuotaPaused && pendingSyncChanges > 0 && !localAuth.needsSetup)
          unawaited(syncNow());
      });
      _scheduleAutoSync();
      StationPrinterConfig.changes.addListener(_configurePrintQueueListener);
      _configurePrintQueueListener();
      _configureLiveSyncTimer();
      _configureMaintenanceTimers();
    }
    notifyListeners();
  }

  Future<String?> loginLocally({
    required UserRole role,
    required String email,
    required String password,
    bool setup = false,
  }) async {
    try {
      var effectiveSetup = setup;
      if (!_inMemory && _automaticSync && effectiveSetup) {
        await syncShopLiveOnce().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        if (!needsLocalSetup) {
          effectiveSetup = false;
        }
      }
      var account = effectiveSetup
          ? await localAuth.create(
              name: '',
              email: email,
              password: password,
              admin: true,
            )
          : await localAuth.signIn(email, password);
      if (account == null && !effectiveSetup && !_inMemory && _automaticSync) {
        await syncShopLiveOnce().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        account = await localAuth.signIn(email, password);
      }
      if (account == null)
        return 'Invalid email or password, or account disabled.';
      if (role == UserRole.admin && !account.isAdmin)
        return 'This account can only access Cashier POS.';
      _localUserId = account.uid;
      isOfflineMode = !isLiveSyncConnected;
      isTaxDemo = false;
      isReducedStockCashier = false;
      currentRole = account.isAdmin ? role : UserRole.cashier;
      currentUserName = account.displayName;
      isAuthenticated = true;
      staffAccounts
        ..clear()
        ..addAll(localAuth.accounts);
      if (effectiveSetup) _markDirtyAndNotify({'staff'});
      _scheduleAutoSync();
      notifyListeners();
      return null;
    } catch (e) {
      return 'Unable to open local account: $e';
    }
  }

  static const String taxDemoPin = '8899';
  static const String lowStockCashierDemoPin = '7788';

  Future<String?> loginWithPin({
    required String pin,
    UserRole? expectedRole,
  }) async {
    try {
      var account = await localAuth.signInWithPin(pin);
      if (account == null && !_inMemory && _automaticSync) {
        await syncShopLiveOnce().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        account = await localAuth.signInWithPin(pin);
      }
      if (account == null) {
        if (allowsDemoLogin && pin == taxDemoPin) {
          if (expectedRole == UserRole.cashier) {
            return 'This PIN belongs to Tax Demo Administrator mode.';
          }
          loginToTaxDemo();
          return null;
        }
        if (allowsDemoLogin && pin == lowStockCashierDemoPin) {
          if (expectedRole == UserRole.admin) {
            return 'This PIN belongs to a Cashier account (POS only).';
          }
          loginToLowStockCashier();
          return null;
        }
        return 'Invalid PIN or account disabled.';
      }
      if (expectedRole == UserRole.admin && !account.isAdmin) {
        return 'This PIN belongs to a Cashier account (POS only).';
      }
      if (isAuthenticated && _localUserId != account.uid) {
        clearCart();
      }
      _localUserId = account.uid;
      isOfflineMode = !isLiveSyncConnected;
      isTaxDemo = false;
      isReducedStockCashier = false;
      currentRole = (expectedRole == UserRole.cashier)
          ? UserRole.cashier
          : (account.isAdmin ? UserRole.admin : UserRole.cashier);
      currentUserName = account.displayName;
      isAuthenticated = true;
      staffAccounts
        ..clear()
        ..addAll(localAuth.accounts);
      _scheduleAutoSync();
      notifyListeners();
      return null;
    } catch (e) {
      return 'Unable to sign in with PIN: $e';
    }
  }

  bool loginToTaxDemo() {
    isReducedStockCashier = false;
    isTaxDemo = true;
    isAuthenticated = true;

    currentRole = UserRole.admin;
    currentUserName = 'Administrator';
    notifyListeners();
    return true;
  }

  bool loginToLowStockCashier() {
    isReducedStockCashier = true;
    isTaxDemo = false;
    isAuthenticated = true;

    currentRole = UserRole.cashier;
    currentUserName = 'maincashier@gmail.com';
    notifyListeners();
    return true;
  }

  void switchToLowStockCashier() {
    if (!isAuthenticated ||
        currentRole != UserRole.cashier ||
        isReducedStockCashier)
      return;
    isReducedStockCashier = true;
    currentUserName = 'maincashier@gmail.com';
    notifyListeners();
  }

  Future<void> loadStaffAccounts() async {
    if (!isAuthenticated || currentRole != UserRole.admin) return;
    staffAccounts
      ..clear()
      ..addAll(localAuth.accounts);
    staffError = null;
    notifyListeners();
  }

  Future<String?> createCashierAccount({
    required String name,
    required String email,
    required String password,
    String? pin,
  }) async {
    if (_localUserId == null ||
        !isAuthenticated ||
        currentRole != UserRole.admin) {
      return 'Only signed-in administrators can create cashier accounts.';
    }
    try {
      await localAuth.create(
        name: name,
        email: email,
        password: password,
        admin: false,
        pin: pin,
      );
      await loadStaffAccounts();
      _markDirtyAndNotify({'staff'});
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> updateStaffAccount({
    required String uid,
    String? name,
    String? email,
    String? newPassword,
    String? newPin,
    bool clearPin = false,
  }) async {
    if (_localUserId == null ||
        !isAuthenticated ||
        currentRole != UserRole.admin) {
      return 'Only signed-in administrators can edit staff accounts.';
    }
    try {
      final updated = await localAuth.updateAccount(
        uid: uid,
        name: name,
        email: email,
        newPassword: newPassword,
        newPin: newPin,
        clearPin: clearPin,
      );
      if (uid == _localUserId) {
        currentUserName = updated.displayName;
      }
      await loadStaffAccounts();
      _markDirtyAndNotify({'staff'});
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  bool get adminHasRecoveryKey =>
      _localUserId != null && localAuth.hasRecoveryKey(_localUserId!);

  Future<String?> generateAdminRecoveryKey() async {
    if (_localUserId == null ||
        !isAuthenticated ||
        currentRole != UserRole.admin) {
      return null;
    }
    try {
      final key = await localAuth.generateAdminRecoveryKey(_localUserId!);
      _markDirtyAndNotify({'staff'});
      return key;
    } catch (_) {
      return null;
    }
  }

  Future<String?> resetPasswordWithRecoveryKey({
    required String email,
    required String recoveryKey,
    required String newPassword,
    String? newPin,
  }) async {
    try {
      final err = await localAuth.resetPasswordWithRecoveryKey(
        email: email,
        recoveryKey: recoveryKey,
        newPassword: newPassword,
        newPin: newPin,
      );
      if (err != null) return err;
      staffAccounts
        ..clear()
        ..addAll(localAuth.accounts);
      _markDirtyAndNotify({'staff'});
      unawaited(syncShopLiveOnce());
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> resetPasswordWithAdminPin({
    required String adminPin,
    required String targetEmail,
    required String newPassword,
  }) async {
    try {
      final err = await localAuth.resetPasswordWithAdminPin(
        adminPin: adminPin,
        targetEmail: targetEmail,
        newPassword: newPassword,
      );
      if (err != null) return err;
      staffAccounts
        ..clear()
        ..addAll(localAuth.accounts);
      _markDirtyAndNotify({'staff'});
      unawaited(syncShopLiveOnce());
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> toggleStaffActive(AppUserAccount account) async {
    if (_localUserId == null ||
        !isAuthenticated ||
        currentRole != UserRole.admin) {
      return 'Only administrators can update account status.';
    }
    if (account.uid == _localUserId)
      return 'You cannot deactivate your own account.';
    try {
      await localAuth.setActive(account.uid, !account.active);
      await loadStaffAccounts();
      _markDirtyAndNotify({'staff'});
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  void logout() {
    if (_automaticSync && !_inMemory && localDb.isAvailable) {
      unawaited(_runScheduledMaintenance());
    }
    _localUserId = null;
    clearCart();

    isTaxDemo = false;
    isReducedStockCashier = false;
    isAuthenticated = false;
    currentUserName = '';
    staffAccounts.clear();
    staffError = null;
    notifyListeners();
  }

  void switchRoleQuick(UserRole role) {
    currentRole = role;
    notifyListeners();
  }

  void _markDirtyAndNotify(Set<String> collections) {
    _changeRevision++;
    pendingSyncChanges++;
    _liveSyncFailureStreak = 0;
    dirtyCollections.addAll(collections);
    if (!_inMemory) {
      _pendingLocalWrites++;
      final savedProducts = List<ProductItem>.of(products);
      final savedPackages = List<CustomPackageBundle>.of(packages);
      final savedBills = List<SaleBill>.of(bills);
      final savedApprovals = List<ReturnApprovalRequest>.of(approvalRequests);
      final savedReminders = List<SupplierPaymentReminder>.of(
        supplierReminders,
      );
      final savedCustomers = List<CustomerRecord>.of(customers);
      final savedSuppliers = List<SupplierRecord>.of(suppliers);
      final savedExpenses = List<ShopExpense>.of(expenses);
      final pending = pendingSyncChanges;
      final dirty = Set<String>.of(dirtyCollections);
      _localWrites = _localWrites
          .then((_) async {
            await localDb.replaceAll(
              products: savedProducts,
              packages: savedPackages,
              bills: savedBills,
              approvals: savedApprovals,
              reminders: savedReminders,
              customers: savedCustomers,
              suppliers: savedSuppliers,
              expenses: savedExpenses,
              pendingSyncChanges: pending,
              dirtyCollections: dirty,
            );
            localSaveError = null;
          })
          .catchError((Object error) {
            localSaveError = 'Could not save data on this device: $error';
          })
          .whenComplete(() {
            _pendingLocalWrites--;
            if (!_disposed) notifyListeners();
          });
    }
    notifyListeners();
    _scheduleAutoSync();
    _scheduleLivePush();
  }

  void _scheduleLivePush() {
    if (!_automaticSync || _inMemory || _disposed || _isQuotaPaused) return;
    _livePushDebounce?.cancel();
    _livePushDebounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(syncShopLiveOnce());
    });
  }

  void _scheduleAutoSync() {
    _autoSyncTimer?.cancel();
    if (!_automaticSync ||
        _inMemory ||
        _disposed ||
        _isQuotaPaused ||
        pendingSyncChanges == 0 ||
        localAuth.needsSetup)
      return;
    _autoSyncTimer = Timer(const Duration(seconds: 3), () {
      unawaited(syncNow());
    });
  }

  Future<String> syncNow() async {
    if (_inMemory)
      return 'In-memory mode: persistence and cloud sync are disabled.';
    if (_disposed) return 'Sync stopped.';
    if (isSyncing) return 'Sync already in progress.';
    if (localAuth.needsSetup)
      return 'Saved on this device. Create your local administrator to start automatic sync.';
    isSyncing = true;
    var uploaded = false;
    notifyListeners();
    try {
      await flushLocalWrites();
      if (_disposed) return 'Sync stopped.';
      if (localSaveError != null) return localSaveError!;
      final revision = _changeRevision;
      final pending = pendingSyncChanges;
      final snapshot = <String, List<Map<String, dynamic>>>{
        'products': products.map((p) => p.toMap()).toList(),
        'packages': packages.map((p) => p.toMap()).toList(),
        'bills': bills.map((p) => p.toMap()).toList(),
        'approvals': approvalRequests.map((p) => p.toMap()).toList(),
        'reminders': supplierReminders.map((p) => p.toMap()).toList(),
        'customers': customers.map((p) => p.toMap()).toList(),
        'suppliers': suppliers.map((p) => p.toMap()).toList(),
        'expenses': expenses.map((e) => e.toMap()).toList(),
        // Only staff profile data leaves the device. Password verifiers stay local.
        'staff': localAuth.accounts
            .map(
              (a) => <String, dynamic>{
                'uid': a.uid,
                'email': a.email,
                'name': a.displayName,
                'role': a.role,
                'active': a.active,
                'createdAt': a.createdAt,
              },
            )
            .toList(),
      };
      final count = await deviceSync.upload(localDb, snapshot);
      uploaded = true;
      if (_disposed) return 'Sync stopped.';
      if (_changeRevision == revision) {
        pendingSyncChanges = 0;
        dirtyCollections.clear();
      } else {
        pendingSyncChanges = max(0, pendingSyncChanges - pending);
      }
      // Join the same save queue so an older snapshot cannot restore stale dirty
      // metadata after a successful upload, or erase newer offline edits.
      final remaining = pendingSyncChanges;
      final dirty = Set<String>.of(dirtyCollections);
      _localWrites = _localWrites
          .then(
            (_) => localDb.setSyncMeta(
              pendingSyncChanges: remaining,
              dirtyCollections: dirty,
            ),
          )
          .catchError((Object error) {
            localSaveError = 'Could not save sync progress: $error';
          });
      await _localWrites;
      _clearQuotaPause();
      isOfflineMode = false;
      lastSyncError = null;
      syncService.recordDeviceSync(deviceSync.lastSyncedAt!, count);
      return syncService.syncStatusMessage;
    } catch (error) {
      if (!_disposed) {
        if (error is DeviceSyncException && error.quotaExceeded) {
          _recordQuotaHit();
        } else {
          isOfflineMode = error is DeviceSyncException && error.offline;
        }
        lastSyncError = error.toString();
        syncService.syncStatusMessage =
            'Saved locally. Automatic cloud sync will retry. $error';
      }
      return syncService.syncStatusMessage;
    } finally {
      isSyncing = false;
      if (!_disposed) {
        notifyListeners();
        if (uploaded) _scheduleAutoSync();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_automaticSync) return;
    if (state == AppLifecycleState.resumed) {
      _liveSyncFailureStreak = 0;
      _printQueueFailureStreak = 0;
      _quotaPausedUntil = null;
      if (pendingSyncChanges > 0) {
        unawaited(syncNow());
      }
      unawaited(syncShopLiveOnce());
      unawaited(pollPrintQueueOnce());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_runScheduledMaintenance());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSyncTimer?.cancel();
    _syncRetryTimer?.cancel();
    _printQueueTimer?.cancel();
    _liveSyncTimer?.cancel();
    _livePushDebounce?.cancel();
    _maintenanceTimer?.cancel();
    _startupBackupTimer?.cancel();
    if (_automaticSync) {
      StationPrinterConfig.changes.removeListener(_configurePrintQueueListener);
      WidgetsBinding.instance.removeObserver(this);
    }
    deviceSync.dispose();
    shopLiveSync.dispose();
    if (!_inMemory) unawaited(localDb.close());
    super.dispose();
  }

  Future<void> _loadRemotePrintCache() async {
    try {
      final rawHandled = await localDb.readSetting('handled_print_jobs_v1');
      if (rawHandled != null && rawHandled.isNotEmpty) {
        final decoded = jsonDecode(rawHandled);
        if (decoded is List) {
          _handledRemoteJobIds.addAll(decoded.map((e) => e.toString()));
        }
      }
      final rawAcks = await localDb.readSetting('pending_print_acks_v1');
      if (rawAcks != null && rawAcks.isNotEmpty) {
        final decoded = jsonDecode(rawAcks);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            _pendingPrintedAcks['$k'] = '$v';
          });
        }
      }
      final rawOutgoing = await localDb.readSetting('pending_outgoing_prints_v1');
      if (rawOutgoing != null && rawOutgoing.isNotEmpty) {
        final decoded = jsonDecode(rawOutgoing);
        if (decoded is List) {
          _pendingOutgoingPrints
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e)),
            );
        }
      }
    } catch (_) {}
  }

  Future<void> _saveRemotePrintCache() async {
    if (_inMemory) return;
    try {
      final list = _handledRemoteJobIds.toList();
      final capped = list.length > 100
          ? list.sublist(list.length - 100)
          : list;
      await localDb.writeSetting('handled_print_jobs_v1', jsonEncode(capped));
      await localDb.writeSetting(
        'pending_print_acks_v1',
        jsonEncode(_pendingPrintedAcks),
      );
      await localDb.writeSetting(
        'pending_outgoing_prints_v1',
        jsonEncode(_pendingOutgoingPrints),
      );
    } catch (_) {}
  }

  Future<void> _initTerminalId() async {
    try {
      final saved = await localDb.readSetting('local_terminal_id_v1');
      if (saved != null && saved.trim().isNotEmpty) {
        _terminalId = saved.trim();
        return;
      }
      final generated = _nextId('TERM');
      await localDb.writeSetting('local_terminal_id_v1', generated);
      _terminalId = generated;
    } catch (_) {
      _terminalId = _nextId('TERM');
    }
  }

  void _configureMaintenanceTimers() {
    _maintenanceTimer?.cancel();
    _startupBackupTimer?.cancel();
    if (_disposed || _inMemory || !_automaticSync) return;
    _startupBackupTimer = Timer(const Duration(seconds: 12), () {
      unawaited(_runScheduledMaintenance());
    });
    _maintenanceTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(_runScheduledMaintenance()),
    );
  }

  Future<void> _runScheduledMaintenance() async {
    if (_disposed || _inMemory || !localDb.isAvailable) return;
    try {
      await localDb.checkpoint();
    } catch (_) {}
    try {
      final result = await BackupExportService.runDailyBackupIfDue(
        db: localDb,
        snapshotBuilder: _buildBackupSnapshot,
        changeRevision: _changeRevision,
      );
      if (_disposed) return;
      if (result != null) {
        backupConfig = await BackupExportService.loadConfig(localDb);
        lastBackupError = null;
        notifyListeners();
      }
    } catch (error) {
      if (!_disposed) {
        lastBackupError = 'Auto backup error: $error';
        notifyListeners();
      }
    }
  }

  Map<String, List<Map<String, dynamic>>> _buildBackupSnapshot() => {
    'products': products.map((p) => p.toMap()).toList(),
    'packages': packages.map((p) => p.toMap()).toList(),
    'bills': bills.map((b) => b.toMap()).toList(),
    'approvals': approvalRequests.map((a) => a.toMap()).toList(),
    'reminders': supplierReminders.map((r) => r.toMap()).toList(),
    'customers': customers.map((c) => c.toMap()).toList(),
    'suppliers': suppliers.map((s) => s.toMap()).toList(),
    'expenses': expenses.map((e) => e.toMap()).toList(),
    'staff': localAuth.exportRawRecords(),
  };

  Future<BackupExportResult?> exportManualBackupNow() async {
    if (_disposed || _inMemory || !localDb.isAvailable || isBackingUp) {
      return null;
    }
    isBackingUp = true;
    lastBackupError = null;
    notifyListeners();
    try {
      await flushLocalWrites();
      await localDb.checkpoint();
      final res = await BackupExportService.exportBackup(
        db: localDb,
        snapshot: _buildBackupSnapshot(),
        automatic: false,
        changeRevision: _changeRevision,
      );
      if (!_disposed) {
        backupConfig = await BackupExportService.loadConfig(localDb);
        lastBackupError = null;
      }
      return res;
    } catch (error) {
      if (!_disposed) {
        lastBackupError = 'Backup failed: $error';
      }
      return null;
    } finally {
      isBackingUp = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> updateBackupConfig({
    bool? autoDailyBackup,
    String? customFolderPath,
  }) async {
    final next = backupConfig.copyWith(
      autoDailyBackup: autoDailyBackup,
      customFolderPath: customFolderPath,
    );
    backupConfig = next;
    await BackupExportService.saveConfig(localDb, next);
    if (!_disposed) notifyListeners();
  }

  void _configureLiveSyncTimer() {
    _liveSyncTimer?.cancel();
    _liveSyncTimer = null;
    if (_disposed || _inMemory || !_automaticSync) return;
    _liveSyncTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (_isQuotaPaused) return;
      _liveSyncTickCount++;
      if (_liveSyncFailureStreak >= 3 && _liveSyncTickCount % 3 != 0) {
        return;
      }
      unawaited(syncShopLiveOnce());
    });
    unawaited(syncShopLiveOnce());
  }

  List<Map<String, dynamic>> _buildSelfTerminalEntries() {
    if (_terminalId.isEmpty) return const [];
    final platform = StationPrinterConfig.currentPlatformLabel;
    final roleLabel = platform == 'android' || platform == 'ios'
        ? 'Phone Viewer'
        : (StationPrinterConfig.isPrinterTerminal
              ? 'Cashier Printer PC'
              : 'Owner Terminal');
    final activeUser = currentUserName.trim().isNotEmpty
        ? currentUserName.trim()
        : (isAuthenticated ? currentRole.name.toUpperCase() : 'Standby');
    final sig =
        '$roleLabel|${StationPrinterConfig.isPrinterTerminal}|${StationPrinterConfig.defaultPrinterName}|$activeUser|$pendingSyncChanges';
    final now = DateTime.now().toUtc();
    final shouldRefreshTs =
        _lastHeartbeatAt == null ||
        sig != _lastHeartbeatSignature ||
        now.difference(_lastHeartbeatAt!).inSeconds >= 180;
    if (shouldRefreshTs) {
      _lastHeartbeatAt = now;
      _lastHeartbeatSignature = sig;
    }
    return [
      TerminalStatusEntry(
        id: _terminalId,
        name: roleLabel,
        platform: platform,
        isPrinterTerminal: StationPrinterConfig.isPrinterTerminal,
        printerName: StationPrinterConfig.defaultPrinterName,
        activeUser: activeUser,
        pendingChanges: pendingSyncChanges,
        lastSeenAt: _lastHeartbeatAt!,
      ).toMap(),
    ];
  }

  void _upsertSelfTerminalInMemory() {
    if (_terminalId.isEmpty) return;
    final entries = _buildSelfTerminalEntries();
    if (entries.isEmpty) return;
    final self = TerminalStatusEntry.fromMap(entries.first);
    connectedTerminals.removeWhere((t) => t.id == self.id);
    connectedTerminals.insert(0, self);
    connectedTerminals.sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));
  }

  Map<String, List<Map<String, dynamic>>> _buildShopLiveSnapshot() => {
    'products': products.map((p) => p.toMap()).toList(),
    'packages': packages.map((p) => p.toMap()).toList(),
    'bills': bills.map((b) => b.toMap()).toList(),
    'approvals': approvalRequests.map((a) => a.toMap()).toList(),
    'reminders': supplierReminders.map((r) => r.toMap()).toList(),
    'customers': customers.map((c) => c.toMap()).toList(),
    'suppliers': suppliers.map((s) => s.toMap()).toList(),
    'expenses': expenses.map((e) => e.toMap()).toList(),
    'staff': localAuth.exportRawRecords(),
    if (_terminalId.isNotEmpty) 'terminals': _buildSelfTerminalEntries(),
    if (!needsLocalSetup)
      'letterhead': [
        {
          'id': 'current',
          ...InvoiceLetterheadConfig.toLetterheadMap(),
          'stockLabelSize': InvoiceLetterheadConfig.labelSize.name,
          'labelHorizontalOffsetMm':
              InvoiceLetterheadConfig.labelHorizontalOffsetMm,
          'hideStockFromCashier': InvoiceLetterheadConfig.hideStockFromCashier,
        },
      ],
  };

  Future<void> syncShopLiveOnce({bool force = false}) async {
    if (_disposed || _inMemory) return;
    if (force) _quotaPausedUntil = null;
    try {
      await flushLocalWrites();
      if (_disposed) return;
      final res = await shopLiveSync.syncOnce(
        db: localDb,
        shopId: StationPrinterConfig.shopSyncId,
        localSnapshotBuilder: _buildShopLiveSnapshot,
        applyRemoteUpdates: _applyShopLivePull,
      );
      if (_disposed || res.skipped) return;
      _liveSyncFailureStreak = 0;
      _clearQuotaPause();
      _upsertSelfTerminalInMemory();
      isLiveSyncConnected = true;
      isOfflineMode = false;
      lastLiveSyncedAt = shopLiveSync.lastSyncedAt ?? DateTime.now();
      lastLiveSyncError = null;
      notifyListeners();
    } catch (error) {
      if (_disposed) return;
      _liveSyncFailureStreak++;
      isLiveSyncConnected = false;
      if (error is ShopLiveSyncException) {
        if (error.quotaExceeded) {
          _recordQuotaHit();
        } else {
          isCloudQuotaExceeded = false;
          isOfflineMode = error.offline;
        }
      }
      lastLiveSyncError = error.toString();
      notifyListeners();
    }
  }

  Future<bool> _applyShopLivePull(ShopSyncPullResult pull) async {
    if (_disposed || !pull.hasChanges) return true;

    void mergeList<T>(
      String collection,
      List<T> target,
      String Function(T item) idOf,
      T Function(Map<String, dynamic> map) fromMap,
    ) {
      final del = pull.deletes[collection] ?? const <String>{};
      if (del.isNotEmpty) {
        target.removeWhere((item) => del.contains(idOf(item)));
      }
      final up = pull.upserts[collection];
      if (up == null || up.isEmpty) return;
      final indexById = <String, int>{
        for (var i = 0; i < target.length; i++) idOf(target[i]): i,
      };
      for (final entry in up.entries) {
        try {
          final item = fromMap(entry.value);
          final id = idOf(item);
          final existingIdx = indexById[id];
          if (existingIdx != null) {
            target[existingIdx] = item;
          } else {
            indexById[id] = target.length;
            target.add(item);
          }
        } catch (_) {}
      }
    }

    mergeList<ProductItem>(
      'products',
      products,
      (p) => p.id,
      ProductItem.fromMap,
    );
    mergeList<CustomPackageBundle>(
      'packages',
      packages,
      (p) => p.id,
      CustomPackageBundle.fromMap,
    );
    mergeList<SaleBill>('bills', bills, (b) => b.id, SaleBill.fromMap);
    bills.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    mergeList<ReturnApprovalRequest>(
      'approvals',
      approvalRequests,
      (a) => a.id,
      ReturnApprovalRequest.fromMap,
    );
    approvalRequests.sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    mergeList<SupplierPaymentReminder>(
      'reminders',
      supplierReminders,
      (r) => r.id,
      SupplierPaymentReminder.fromMap,
    );
    mergeList<CustomerRecord>(
      'customers',
      customers,
      (c) => c.id,
      CustomerRecord.fromMap,
    );
    mergeList<SupplierRecord>(
      'suppliers',
      suppliers,
      (s) => s.id,
      SupplierRecord.fromMap,
    );
    mergeList<ShopExpense>(
      'expenses',
      expenses,
      (e) => e.id,
      ShopExpense.fromMap,
    );
    expenses.sort((a, b) => b.date.compareTo(a.date));
    mergeList<TerminalStatusEntry>(
      'terminals',
      connectedTerminals,
      (t) => t.id,
      TerminalStatusEntry.fromMap,
    );
    connectedTerminals.sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));

    final staffUpserts = pull.upserts['staff'];
    final staffDeletes = pull.deletes['staff'] ?? const <String>{};
    if ((staffUpserts != null && staffUpserts.isNotEmpty) ||
        staffDeletes.isNotEmpty) {
      await localAuth.mergeSyncedRecords(
        staffUpserts?.values.toList() ?? const [],
        deletedUids: staffDeletes,
      );
      staffAccounts
        ..clear()
        ..addAll(localAuth.accounts);
    }

    final letterheadMap = pull.upserts['letterhead']?['current'];
    if (letterheadMap != null) {
      try {
        final sizeName = letterheadMap['stockLabelSize'] as String?;
        final size = StockLabelSize.values.firstWhere(
          (s) => s.name == sizeName,
          orElse: () => InvoiceLetterheadConfig.labelSize,
        );
        final offset =
            (letterheadMap['labelHorizontalOffsetMm'] as num?)?.toDouble() ??
            InvoiceLetterheadConfig.labelHorizontalOffsetMm;
        final hideCashierStock = letterheadMap.containsKey('hideStockFromCashier')
            ? letterheadMap['hideStockFromCashier'] == true
            : null;
        await InvoiceLetterheadConfig.save(
          InvoiceLetterheadConfig.fromLetterheadMap(letterheadMap),
          stockLabelSize: size,
          horizontalOffsetMm: offset,
          hideStockFromCashierValue: hideCashierStock,
        );
      } catch (_) {}
    }

    var writeOk = true;
    if (!_inMemory) {
      final savedProducts = List<ProductItem>.of(products);
      final savedPackages = List<CustomPackageBundle>.of(packages);
      final savedBills = List<SaleBill>.of(bills);
      final savedApprovals = List<ReturnApprovalRequest>.of(approvalRequests);
      final savedReminders = List<SupplierPaymentReminder>.of(
        supplierReminders,
      );
      final savedCustomers = List<CustomerRecord>.of(customers);
      final savedSuppliers = List<SupplierRecord>.of(suppliers);
      final savedExpenses = List<ShopExpense>.of(expenses);
      _localWrites = _localWrites
          .then(
            (_) => localDb.replaceAll(
              products: savedProducts,
              packages: savedPackages,
              bills: savedBills,
              approvals: savedApprovals,
              reminders: savedReminders,
              customers: savedCustomers,
              suppliers: savedSuppliers,
              expenses: savedExpenses,
            ),
          )
          .catchError((Object error) {
            writeOk = false;
            localSaveError = 'Could not save synced data: $error';
          });
      await _localWrites;
    }
    notifyListeners();
    return writeOk;
  }

  void _configurePrintQueueListener() {
    _printQueueTimer?.cancel();
    _printQueueTimer = null;
    if (_disposed || _inMemory || !_automaticSync) return;
    _printQueueTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (_isQuotaPaused) return;
      if (!StationPrinterConfig.isPrinterTerminal &&
          _pendingOutgoingPrints.isEmpty &&
          !sentPrintJobs.any((j) => j.isPending || j.isPrinting)) {
        return;
      }
      _printQueueTickCount++;
      if (_printQueueFailureStreak >= 3 && _printQueueTickCount % 3 != 0) {
        return;
      }
      unawaited(pollPrintQueueOnce());
    });
    if (StationPrinterConfig.isPrinterTerminal ||
        sentPrintJobs.isNotEmpty ||
        _pendingOutgoingPrints.isNotEmpty) {
      unawaited(pollPrintQueueOnce());
    }
  }

  PrintQueueJob? latestPrintJobForBill(String billId) {
    for (final job in sentPrintJobs) {
      if (job.billId == billId) return job;
    }
    return null;
  }

  PrintQueueJob? latestPrintJobForLabels(String productId, String batchId) =>
      latestPrintJobForBill('LBL-$productId-$batchId');

  bool get hasOnlineCashierPrinter => connectedTerminals.any(
    (t) =>
        t.id.isNotEmpty &&
        t.id != _terminalId &&
        t.isPrinterTerminal &&
        t.isRecentlyOnline,
  );

  /// Bills are never auto-sent downstairs on checkout; Super Admin explicitly
  /// clicks "Print at Cashier" on the invoice preview when a paper print is
  /// actually wanted.
  bool get shouldAutoSendCheckoutToCashier => false;

  static bool _isVirtualPrinter(Printer p) {
    final lower = '${p.name} ${p.model ?? ''}'.toLowerCase();
    return lower.contains('print to pdf') ||
        lower.contains('onenote') ||
        lower.contains('xps document') ||
        lower.contains('fax');
  }

  Future<PrintQueueJob> sendBillToCashierPrinter(SaleBill bill) async {
    final senderName = currentUserName.trim().isNotEmpty
        ? currentUserName.trim()
        : (currentRole == UserRole.admin ? 'Owner' : 'Cashier');
    final letterhead = InvoiceLetterheadConfig.current;
    try {
      final job = await printQueue.enqueueBillPrintJob(
        db: localDb,
        bill: bill,
        letterhead: letterhead,
        createdBy: senderName,
        createdByTerminalId: _terminalId,
        shopId: StationPrinterConfig.shopSyncId,
      );
      sentPrintJobs.removeWhere((existing) => existing.id == job.id);
      sentPrintJobs.insert(0, job);
      if (sentPrintJobs.length > 10) {
        sentPrintJobs.removeRange(10, sentPrintJobs.length);
      }
      remotePrintStatusMessage =
          'Invoice ${bill.invoiceNo} sent to Cashier print queue.';
      remotePrintStatusIsError = false;
      notifyListeners();
      return job;
    } catch (error) {
      // Persist offline so the upstairs bill auto-sends to Cashier once internet returns.
      final alreadyQueued = _pendingOutgoingPrints.any(
        (m) => (m['bill'] as Map?)?['id'] == bill.id,
      );
      if (!alreadyQueued) {
        _pendingOutgoingPrints.add({
          'bill': bill.toMap(),
          'letterhead': InvoiceLetterheadConfig.toLetterheadMap(letterhead),
          'createdBy': senderName,
          'shopId': StationPrinterConfig.shopSyncId,
        });
        await _saveRemotePrintCache();
      }
      final queuedJob = PrintQueueJob(
        id: 'offline_${bill.id}',
        billId: bill.id,
        billNumber: bill.invoiceNo,
        status: 'pending',
        createdBy: senderName,
        shopId: StationPrinterConfig.shopSyncId,
        createdAt: DateTime.now(),
        billPayload: jsonEncode(bill.toMap()),
        letterheadPayload: jsonEncode(
          InvoiceLetterheadConfig.toLetterheadMap(letterhead),
        ),
        errorMessage: 'Queued offline — will auto-send when online.',
      );
      sentPrintJobs.removeWhere((existing) => existing.billId == bill.id);
      sentPrintJobs.insert(0, queuedJob);
      remotePrintStatusMessage =
          'Offline: Invoice ${bill.invoiceNo} queued and will auto-send to Cashier when internet returns.';
      remotePrintStatusIsError = true;
      notifyListeners();
      rethrow;
    }
  }

  /// Sends sequential or box barcode labels from an upstairs Admin/Cashier PC
  /// to the downstairs Cashier printer PC via Firebase `print_queue`.
  Future<PrintQueueJob> sendLabelsToCashierPrinter({
    required ProductItem product,
    required StockBatch batch,
    required int count,
    required int startSequence,
    bool boxMode = false,
  }) async {
    final cleanCount = count.clamp(1, 50);
    final senderName = currentUserName.trim().isNotEmpty
        ? currentUserName.trim()
        : (currentRole == UserRole.admin ? 'Owner' : 'Cashier');
    final jobKey = 'LBL-${product.id}-${batch.id}';
    final displayNumber =
        'LBL ${product.sku} x$cleanCount${boxMode ? ' (BOX)' : ''}';
    try {
      final job = await printQueue.enqueueLabelPrintJob(
        db: localDb,
        product: product,
        batch: batch,
        count: cleanCount,
        startSequence: startSequence,
        boxMode: boxMode,
        createdBy: senderName,
        createdByTerminalId: _terminalId,
        shopId: StationPrinterConfig.shopSyncId,
      );
      recordPrintedLabels(product.id, cleanCount);
      sentPrintJobs.removeWhere((existing) => existing.id == job.id);
      sentPrintJobs.insert(0, job);
      if (sentPrintJobs.length > 10) {
        sentPrintJobs.removeRange(10, sentPrintJobs.length);
      }
      remotePrintStatusMessage =
          '$cleanCount label(s) for ${product.sku} sent to Cashier print queue.';
      remotePrintStatusIsError = false;
      notifyListeners();
      return job;
    } catch (error) {
      final payload = PrintQueueLabelPayload(
        product: product,
        batch: batch,
        count: cleanCount,
        startSequence: startSequence,
        boxMode: boxMode,
      );
      final payloadMap = payload.toMap();
      _pendingOutgoingPrints.add({
        'job_type': 'label',
        'bill_id': jobKey,
        'bill_number': displayNumber,
        'label_payload': payloadMap,
        'createdBy': senderName,
        'shopId': StationPrinterConfig.shopSyncId,
      });
      await _saveRemotePrintCache();
      recordPrintedLabels(product.id, cleanCount);
      final queuedJob = PrintQueueJob(
        id: 'offline_${jobKey}_${DateTime.now().microsecondsSinceEpoch}',
        billId: jobKey,
        billNumber: displayNumber,
        status: 'pending',
        createdBy: senderName,
        shopId: StationPrinterConfig.shopSyncId,
        createdAt: DateTime.now(),
        billPayload: jsonEncode(payloadMap),
        errorMessage: 'Queued offline — will auto-send when online.',
      );
      sentPrintJobs.removeWhere((existing) => existing.billId == jobKey);
      sentPrintJobs.insert(0, queuedJob);
      remotePrintStatusMessage =
          'Offline: $cleanCount label(s) for ${product.sku} queued and will auto-send to Cashier when online.';
      remotePrintStatusIsError = true;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _flushPendingOutgoingPrints() async {
    if (_pendingOutgoingPrints.isEmpty) return;
    var flushedAny = false;
    for (final entry in List<Map<String, dynamic>>.of(_pendingOutgoingPrints)) {
      try {
        if (entry['job_type'] == 'label' && entry['label_payload'] is Map) {
          final parsed = PrintQueueLabelPayload.tryFromMap(
            Map<String, dynamic>.from(entry['label_payload'] as Map),
          );
          if (parsed == null) {
            _pendingOutgoingPrints.remove(entry);
            continue;
          }
          final job = await printQueue.enqueueLabelPrintJob(
            db: localDb,
            product: parsed.product,
            batch: parsed.batch,
            count: parsed.count,
            startSequence: parsed.startSequence,
            boxMode: parsed.boxMode,
            createdBy: entry['createdBy']?.toString() ?? 'Owner',
            createdByTerminalId: _terminalId,
            shopId:
                entry['shopId']?.toString() ?? StationPrinterConfig.shopSyncId,
          );
          _pendingOutgoingPrints.remove(entry);
          sentPrintJobs.removeWhere((existing) => existing.billId == job.billId);
          sentPrintJobs.insert(0, job);
          flushedAny = true;
          continue;
        }

        final billMap = Map<String, dynamic>.from(entry['bill'] as Map);
        final bill = SaleBill.fromMap(billMap);
        final lhMap = entry['letterhead'] is Map
            ? Map<String, dynamic>.from(entry['letterhead'] as Map)
            : null;
        final lh = lhMap != null
            ? InvoiceLetterheadConfig.fromLetterheadMap(lhMap)
            : InvoiceLetterheadConfig.current;
        final job = await printQueue.enqueueBillPrintJob(
          db: localDb,
          bill: bill,
          letterhead: lh,
          createdBy: entry['createdBy']?.toString() ?? 'Owner',
          createdByTerminalId: _terminalId,
          shopId: entry['shopId']?.toString() ?? StationPrinterConfig.shopSyncId,
        );
        _pendingOutgoingPrints.remove(entry);
        sentPrintJobs.removeWhere((existing) => existing.billId == bill.id);
        sentPrintJobs.insert(0, job);
        flushedAny = true;
      } catch (_) {
        break;
      }
    }
    if (flushedAny) {
      await _saveRemotePrintCache();
      remotePrintStatusMessage = 'Queued upstairs print jobs sent to Cashier ✓';
      remotePrintStatusIsError = false;
      notifyListeners();
    }
  }

  Future<void> pollPrintQueueOnce({bool force = false}) async {
    if (_disposed || _inMemory || _isPollingPrintQueue) return;
    if (force) _quotaPausedUntil = null;
    _isPollingPrintQueue = true;
    try {
      if (StationPrinterConfig.isPrinterTerminal) {
        await _pollIncomingCashierJobs();
      }
      if (!StationPrinterConfig.isPrinterTerminal ||
          sentPrintJobs.isNotEmpty ||
          _pendingOutgoingPrints.isNotEmpty) {
        await _pollOwnerSentJobStatuses();
      }
      _printQueueFailureStreak = 0;
      if (isCloudQuotaExceeded) {
        _clearQuotaPause();
        notifyListeners();
      }
    } catch (error) {
      _printQueueFailureStreak++;
      if (!_disposed && error is PrintQueueException) {
        if (error.quotaExceeded) {
          _recordQuotaHit();
        }
        if (!error.offline) {
          remotePrintStatusMessage = error.message;
          remotePrintStatusIsError = true;
        }
        notifyListeners();
      }
    } finally {
      _isPollingPrintQueue = false;
    }
  }

  Future<void> _pollIncomingCashierJobs() async {
    if (_pendingPrintedAcks.isNotEmpty) {
      for (final entry in _pendingPrintedAcks.entries.toList()) {
        try {
          await printQueue.markJobPrinted(
            localDb,
            entry.key,
            printerName: entry.value,
          );
          _pendingPrintedAcks.remove(entry.key);
        } catch (_) {}
      }
      await _saveRemotePrintCache();
    }

    final pending = await printQueue.fetchPendingJobs(
      localDb,
      shopId: StationPrinterConfig.shopSyncId,
    );
    if (_disposed) return;
    var changed = false;
    for (final job in pending) {
      if (job.createdByTerminalId.isNotEmpty &&
          _terminalId.isNotEmpty &&
          job.createdByTerminalId == _terminalId) {
        continue;
      }
      if (_handledRemoteJobIds.contains(job.id) ||
          _pendingPrintedAcks.containsKey(job.id) ||
          incomingPrintJobs.any((existing) => existing.id == job.id)) {
        continue;
      }
      if (incomingPrintJobs.length >= 25) break;
      incomingPrintJobs.insert(0, job);
      changed = true;
      final labelJob = job.tryParseLabelJob();
      final bill = labelJob == null ? job.tryParseBill() : null;
      final notifyTitle = labelJob != null
          ? 'New Barcode Labels (${labelJob.product.sku} x${labelJob.count}) from ${job.createdBy}'
          : 'New Bill #${job.billNumber} from ${job.createdBy}';
      final notifyBody = labelJob != null
          ? '${labelJob.product.displayName}${labelJob.boxMode ? ' (Box)' : ''} - Ready to Print'
          : bill == null
          ? 'Ready to Print'
          : 'Rs. ${bill.grandTotal.toStringAsFixed(2)} - Ready to Print';
      unawaited(
        _notifyPrintJobDelegate(
          title: notifyTitle,
          body: notifyBody,
        ),
      );
      if (StationPrinterConfig.autoSilentPrint) {
        unawaited(printIncomingJob(job));
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  Future<void> _pollOwnerSentJobStatuses() async {
    await _flushPendingOutgoingPrints();
    final cutoff = DateTime.now().subtract(const Duration(minutes: 15));
    final trackJobs = sentPrintJobs
        .where(
          (j) =>
              !j.id.startsWith('offline_') &&
              (j.isPending ||
                  j.isPrinting ||
                  (j.isFailed &&
                      (j.createdAt == null || j.createdAt!.isAfter(cutoff)))),
        )
        .toList();
    if (trackJobs.isEmpty) return;
    var changed = false;
    for (final localJob in trackJobs) {
      final remote = await printQueue.fetchJob(localDb, localJob.id);
      if (_disposed || remote == null) continue;
      if (remote.status != localJob.status) {
        final idx = sentPrintJobs.indexWhere((j) => j.id == localJob.id);
        if (idx >= 0) {
          sentPrintJobs[idx] = remote;
          changed = true;
          if (remote.isPrinted) {
            remotePrintStatusMessage =
                '${remote.displayTitle} printed by Cashier ✓';
            remotePrintStatusIsError = false;
          } else if (remote.isFailed) {
            remotePrintStatusMessage =
                '${remote.displayTitle} failed at Cashier: ${remote.errorMessage ?? 'printer error'}';
            remotePrintStatusIsError = true;
          }
        }
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  Printer? _matchPrinterByName(List<Printer> printers, String wantedName) {
    final wanted = wantedName.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    return printers
            .where((p) => p.isAvailable && p.name.trim().toLowerCase() == wanted)
            .firstOrNull ??
        printers
            .where(
              (p) =>
                  p.isAvailable && p.name.trim().toLowerCase().contains(wanted),
            )
            .firstOrNull;
  }

  static bool _isReceiptOnlyPrinter(Printer p) =>
      InvoicePrintService.isReceiptPrinter(p) &&
      !InvoicePrintService.isThermalLabelPrinter(p);

  Printer? _resolveTargetPrinterForJob(
    List<Printer> printers, {
    required bool isLabel,
  }) {
    final available = printers
        .where((p) => p.isAvailable && !_isVirtualPrinter(p))
        .toList();
    if (isLabel) {
      // Strictly route barcode labels to a Label Printer — NEVER an 80mm receipt/Xprinter.
      final preferredLabel = _matchPrinterByName(
        available,
        StationPrinterConfig.defaultLabelPrinterName,
      );
      if (preferredLabel != null && !_isReceiptOnlyPrinter(preferredLabel)) {
        return preferredLabel;
      }

      final dedicated = available
          .where(InvoicePrintService.isDedicatedLabelPrinter)
          .firstOrNull;
      if (dedicated != null) return dedicated;

      final thermal = available
          .where(InvoicePrintService.isThermalLabelPrinter)
          .firstOrNull;
      if (thermal != null) return thermal;

      // Never fall back to bill printer / receipt Xprinter / Windows default for labels!
      return null;
    }

    final preferredBill = _matchPrinterByName(
      available,
      StationPrinterConfig.defaultPrinterName,
    );
    if (preferredBill != null &&
        !InvoicePrintService.isDedicatedLabelPrinter(preferredBill)) {
      return preferredBill;
    }

    final billCapable = available
        .where(InvoicePrintService.supportsBillPrinter)
        .toList();
    return billCapable.where((p) => p.isDefault).firstOrNull ??
        billCapable.firstOrNull ??
        available
            .where(
              (p) =>
                  !InvoicePrintService.isDedicatedLabelPrinter(p) &&
                  p.isDefault,
            )
            .firstOrNull ??
        available
            .where((p) => !InvoicePrintService.isDedicatedLabelPrinter(p))
            .firstOrNull;
  }

  Future<bool> printIncomingJob(
    PrintQueueJob job, {
    Printer? explicitPrinter,
  }) async {
    if (_disposed) return false;
    if (_printingRemoteJobIds.contains(job.id) || job.isPrinted) return true;
    final labelPayload = job.tryParseLabelJob();
    final bill = labelPayload == null ? job.tryParseBill() : null;
    if (labelPayload == null && bill == null) {
      try {
        await printQueue.markJobFailed(
          localDb,
          job.id,
          error: 'Print payload could not be decoded.',
        );
      } catch (_) {}
      _updateIncomingJob(
        job.copyWith(
          status: 'failed',
          errorMessage: 'Print payload could not be decoded.',
        ),
      );
      remotePrintStatusMessage =
          'Could not decode ${job.displayTitle} from ${job.createdBy}.';
      remotePrintStatusIsError = true;
      notifyListeners();
      return false;
    }

    _printingRemoteJobIds.add(job.id);
    try {
      var targetPrinter = explicitPrinter;
      if (targetPrinter == null) {
        final printers = await _listPrintersDelegate();
        if (_disposed) return false;
        targetPrinter = _resolveTargetPrinterForJob(
          printers,
          isLabel: labelPayload != null,
        );
      }
      if (targetPrinter == null) {
        if (_disposed) return false;
        remotePrintStatusMessage = labelPayload != null
            ? '${job.displayTitle}: No Barcode Label Printer found (receipt Xprinter is excluded). Select your Label Printer in Settings.'
            : '${job.displayTitle} from ${job.createdBy}: select a bill printer in Settings.';
        remotePrintStatusIsError = true;
        notifyListeners();
        return false;
      }

      // Claim job before printing so two cashier PCs never double-print the same job.
      try {
        await printQueue.markJobPrinting(
          localDb,
          job.id,
          printerName: targetPrinter.name,
        );
      } catch (_) {}

      final submitted = labelPayload != null
          ? await _printLabelsDelegate(
              product: labelPayload.product,
              batch: labelPayload.batch,
              count: labelPayload.count,
              startSequence: labelPayload.startSequence,
              boxMode: labelPayload.boxMode,
              printer: targetPrinter,
            )
          : await _printBillDelegate(
              bill!,
              job.resolveLetterhead(),
              printer: targetPrinter,
            );
      if (_disposed) return false;
      if (!submitted) {
        _updateIncomingJob(
          job.copyWith(
            errorMessage: 'Printer did not accept job.',
          ),
        );
        remotePrintStatusMessage =
            '${job.displayTitle} was not accepted by ${targetPrinter.name}. Click Print Now to retry.';
        remotePrintStatusIsError = true;
        notifyListeners();
        return false;
      }

      if (labelPayload != null) {
        final pIdx = products.indexWhere((p) => p.id == labelPayload.product.id);
        final endSeq = labelPayload.startSequence + labelPayload.count - 1;
        if (pIdx != -1 && products[pIdx].lastLabelSequence < endSeq) {
          products[pIdx] = products[pIdx].copyWith(lastLabelSequence: endSeq);
          _markDirtyAndNotify({'products'});
        }
      }

      var ackSynced = true;
      try {
        await printQueue.markJobPrinted(
          localDb,
          job.id,
          printerName: targetPrinter.name,
        );
        if (_disposed) return true;
        _pendingPrintedAcks.remove(job.id);
      } catch (error) {
        if (_disposed) return true;
        ackSynced = false;
        _pendingPrintedAcks[job.id] = targetPrinter.name;
        remotePrintStatusMessage =
            'Printed ${job.displayTitle} locally, status update pending.';
        remotePrintStatusIsError = true;
      }
      _handledRemoteJobIds.add(job.id);
      _updateIncomingJob(
        job.copyWith(
          status: 'printed',
          printedAt: DateTime.now(),
          printerName: targetPrinter.name,
          errorMessage: '',
        ),
      );
      if (ackSynced) {
        remotePrintStatusMessage =
            'Printed ${job.displayTitle} (${targetPrinter.name})';
        remotePrintStatusIsError = false;
      }
      notifyListeners();
      await _saveRemotePrintCache();
      return true;
    } catch (error) {
      if (_disposed) return false;
      try {
        await printQueue.markJobFailed(localDb, job.id, error: '$error');
      } catch (_) {}
      if (_disposed) return false;
      _updateIncomingJob(
        job.copyWith(
          errorMessage: '$error',
        ),
      );
      remotePrintStatusMessage =
          'Failed to print ${job.displayTitle}: $error';
      remotePrintStatusIsError = true;
      notifyListeners();
      return false;
    } finally {
      _printingRemoteJobIds.remove(job.id);
    }
  }

  void _updateIncomingJob(PrintQueueJob updated) {
    final idx = incomingPrintJobs.indexWhere((j) => j.id == updated.id);
    if (idx >= 0) {
      incomingPrintJobs[idx] = updated;
    }
  }

  void dismissIncomingPrintJob(String jobId) {
    incomingPrintJobs.removeWhere((j) => j.id == jobId);
    if (incomingPrintJobs.isEmpty) {
      remotePrintStatusMessage = null;
      remotePrintStatusIsError = false;
    }
    notifyListeners();
  }

  void dismissSentPrintJob(String jobId) {
    sentPrintJobs.removeWhere((j) => j.id == jobId);
    notifyListeners();
  }

  // Computed getters
  List<ProductItem> get lowStockProducts =>
      products.where((p) => p.isLowStock).toList();

  List<ReturnApprovalRequest> get pendingApprovals =>
      approvalRequests.where((r) => !r.isUsed).toList();

  double get cartSubtotal =>
      cartLines.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get cartBillDiscountAmount {
    final sub = cartSubtotal;
    if (sub <= 0 || billDiscountValue <= 0) return 0.0;
    if (billDiscountType == CustomerDiscountType.percentage) {
      return (sub * (billDiscountValue / 100)).clamp(0.0, sub);
    }
    if (billDiscountType == CustomerDiscountType.amount) {
      return billDiscountValue.clamp(0.0, sub);
    }
    return 0.0;
  }

  double get cartTotal =>
      (cartSubtotal - cartBillDiscountAmount).clamp(0.0, double.infinity);

  double get totalSalesRevenue => dashboardBills
      .where((b) => b.status == BillStatus.completed)
      .fold(0.0, (sum, b) => sum + b.grandTotal);

  // ---------- Financial / Profit Analytics ----------
  List<SaleBill> get completedBills =>
      dashboardBills.where((b) => b.status == BillStatus.completed).toList();

  List<StockAllocation> _allocationSlice(
    BillLineItem line,
    int skip,
    int quantity,
  ) {
    final result = <StockAllocation>[];
    for (final allocation in line.stockAllocations) {
      final offset = min(skip, allocation.quantity);
      skip -= offset;
      final take = min(quantity, allocation.quantity - offset);
      if (take > 0)
        result.add(
          StockAllocation(
            batchId: allocation.batchId,
            quantity: take,
            unitCost: allocation.unitCost,
          ),
        );
      quantity -= take;
      if (quantity == 0) break;
    }
    return result;
  }

  double _lineStockCost(
    BillLineItem line,
    int skip,
    int quantity,
    double fallback,
  ) => line.stockAllocations.isEmpty
      ? fallback * quantity
      : _allocationSlice(
          line,
          skip,
          quantity,
        ).fold<double>(0, (s, a) => s + a.unitCost * a.quantity);

  ProductItem _restoreLineStock(
    ProductItem product,
    BillLineItem line,
    int quantity,
  ) {
    if (line.stockAllocations.isEmpty)
      return product.copyWith(stockQty: product.stockQty + quantity);
    final batches = List<StockBatch>.from(product.batches);
    for (final allocation in _allocationSlice(
      line,
      line.returnedQty,
      quantity,
    )) {
      final index = batches.indexWhere((b) => b.id == allocation.batchId);
      if (index >= 0) {
        batches[index] = batches[index].withQuantity(
          batches[index].quantity + allocation.quantity,
        );
      } else {
        batches.add(
          StockBatch(
            id: allocation.batchId,
            receivedAt: DateTime.now(),
            quantity: allocation.quantity,
            buyingPrice: allocation.unitCost,
            sellingPrice: line.unitPrice,
            location: product.location,
          ),
        );
      }
    }
    return product.copyWith(
      stockQty: product.stockQty + quantity,
      stockBatches: batches,
    );
  }

  /// Cost of goods for a bill, using the purchase cost saved at checkout.
  /// Package header lines carry no stock, their child lines carry the cost.
  double billCost(SaleBill bill) {
    double cost = 0.0;
    for (final line in bill.lines) {
      if (line.isPackageHeader) continue;
      final idx = products.indexWhere((p) => p.id == line.productId);
      cost += _lineStockCost(
        line,
        line.returnedQty,
        line.remainingQty,
        idx == -1 ? 0 : products[idx].costPrice,
      );
    }
    return cost;
  }

  /// Item-level + bill-level discounts given on a bill.
  double billDiscountTotal(SaleBill bill) {
    final lineDiscounts = bill.lines.fold<double>(
      0.0,
      (s, l) => s + (l.isPackageChild ? 0.0 : l.discountAmount),
    );
    return lineDiscounts + bill.billDiscount;
  }

  double billProfit(SaleBill bill) =>
      bill.grandTotal -
      billCost(bill) -
      bill.returns.fold<double>(0, (sum, record) => sum + record.damageLoss);

  double get totalCostOfSales =>
      completedBills.fold(0.0, (s, b) => s + billCost(b));

  double get totalDiscountsGiven =>
      completedBills.fold(0.0, (s, b) => s + billDiscountTotal(b));

  double get totalGrossSales => totalSalesRevenue + totalDiscountsGiven;

  /// Gross Profit (Revenue - COGS - Damage Loss), before daily operating expenses.
  double get grossProfit =>
      totalSalesRevenue - totalCostOfGoodsSold - totalDamageLoss;

  /// Visible expenses (hidden in Demo mode so Demo views stay clean).
  List<ShopExpense> get visibleExpenses =>
      (isTaxDemo || isReducedStockCashier) ? const [] : expenses;

  double get totalExpenses =>
      visibleExpenses.fold<double>(0.0, (s, e) => s + e.amount);

  double expensesForRange(DateTime? start, DateTime? end) {
    return visibleExpenses
        .where((e) {
          final d = e.date.toLocal();
          if (start != null && d.isBefore(start)) return false;
          if (end != null && d.isAfter(end)) return false;
          return true;
        })
        .fold<double>(0.0, (s, e) => s + e.amount);
  }

  double get todayExpenses {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
    return expensesForRange(start, end);
  }

  double get thisMonthExpenses {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    return expensesForRange(start, null);
  }

  /// True Net Profit (Gross Profit minus Daily Shop Expenses).
  double get totalProfit => grossProfit - totalExpenses;

  double get profitMarginPercent =>
      totalSalesRevenue > 0 ? (totalProfit / totalSalesRevenue) * 100 : 0.0;

  double get grossMarginPercent =>
      totalSalesRevenue > 0 ? (grossProfit / totalSalesRevenue) * 100 : 0.0;

  ShopExpense addExpense({
    required String title,
    required String category,
    required double amount,
    DateTime? date,
    String note = '',
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError('Expense title is required.');
    }
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Enter a valid expense amount greater than 0.');
    }
    final cleanCat = category.trim().isEmpty ? 'Other' : category.trim();
    final expense = ShopExpense(
      id: _nextId('EXP'),
      title: cleanTitle,
      category: cleanCat,
      amount: amount,
      date: date ?? DateTime.now(),
      note: note.trim(),
      recordedBy: currentUserName.trim().isEmpty
          ? 'Admin'
          : currentUserName.trim(),
    );
    expenses.insert(0, expense);
    expenses.sort((a, b) => b.date.compareTo(a.date));
    _markDirtyAndNotify({'expenses'});
    return expense;
  }

  bool deleteExpense(String expenseId) {
    final idx = expenses.indexWhere((e) => e.id == expenseId);
    if (idx < 0) return false;
    expenses.removeAt(idx);
    _markDirtyAndNotify({'expenses'});
    return true;
  }

  double _displayScaleForProduct(ProductItem p) {
    if (!isTaxDemo && !isReducedStockCashier) return 1.0;
    if (p.stockQty <= 0) return 0.0;
    return stockQuantityForDisplay(p.stockQty) / p.stockQty;
  }

  double stockCostValueForProducts(Iterable<ProductItem> items) => items.fold(
    0.0,
    (s, p) {
      final scale = _displayScaleForProduct(p);
      final raw = p.batches.fold<double>(
        0.0,
        (v, b) => v + (b.buyingPrice > 0 ? b.buyingPrice : p.costPrice) * b.quantity,
      );
      return s + raw * scale;
    },
  );

  double stockRetailValueForProducts(Iterable<ProductItem> items) => items.fold(
    0.0,
    (s, p) {
      final scale = _displayScaleForProduct(p);
      final raw = p.batches.fold<double>(
        0.0,
        (v, b) =>
            v +
            (b.sellingPrice - _batchDiscount(p, b.sellingPrice)) * b.quantity,
      );
      return s + raw * scale;
    },
  );

  double get inventoryCostValue => stockCostValueForProducts(products);

  double get inventoryRetailValue => stockRetailValueForProducts(products);

  Iterable<ProductItem> get tileProducts =>
      products.where((p) => p.category == ProductCategory.tile);

  Iterable<ProductItem> get otherProducts =>
      products.where((p) => p.category != ProductCategory.tile);

  double get tileStockCostValue => stockCostValueForProducts(tileProducts);
  double get tileStockRetailValue => stockRetailValueForProducts(tileProducts);

  double get otherStockCostValue => stockCostValueForProducts(otherProducts);
  double get otherStockRetailValue =>
      stockRetailValueForProducts(otherProducts);

  double get bathwareStockCostValue => stockCostValueForProducts(
    products.where((p) => p.category == ProductCategory.bathware),
  );
  double get bathwareStockRetailValue => stockRetailValueForProducts(
    products.where((p) => p.category == ProductCategory.bathware),
  );

  double get hardwareStockCostValue => stockCostValueForProducts(
    products.where((p) => p.category == ProductCategory.hardware),
  );
  double get hardwareStockRetailValue => stockRetailValueForProducts(
    products.where((p) => p.category == ProductCategory.hardware),
  );

  int get totalStockPieces =>
      products.fold(0, (s, p) => s + stockQuantityForDisplay(p.stockQty));
  int get tileStockPieces =>
      tileProducts.fold(0, (s, p) => s + stockQuantityForDisplay(p.stockQty));
  int get otherStockPieces =>
      otherProducts.fold(0, (s, p) => s + stockQuantityForDisplay(p.stockQty));

  int get tileProductCount => tileProducts.length;
  int get otherProductCount => otherProducts.length;

  int get unpricedTileCount => tileProducts
      .where((p) => p.stockQty > 0 && p.unitPrice <= 0 && p.costPrice <= 0)
      .length;
  int get unpricedOtherCount => otherProducts
      .where((p) => p.stockQty > 0 && p.unitPrice <= 0 && p.costPrice <= 0)
      .length;

  /// Best-known date when this product was first added to stock.
  DateTime? productAddedDate(ProductItem item) {
    final datedBatches =
        item.batches.where((b) => b.receivedAt.year > 1971).toList()
          ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    if (datedBatches.isNotEmpty) {
      return datedBatches.first.receivedAt.toLocal();
    }
    final match = RegExp(r'^PRD-(\d{13,16})').firstMatch(item.id);
    if (match != null) {
      final raw = int.tryParse(match.group(1)!);
      if (raw != null) {
        final dt = raw > 9999999999999
            ? DateTime.fromMicrosecondsSinceEpoch(raw)
            : DateTime.fromMillisecondsSinceEpoch(raw);
        if (dt.year >= 2020 && dt.year <= 2100) return dt.toLocal();
      }
    }
    return null;
  }

  /// Most recent date stock was added or restocked for this product.
  DateTime? productLastRestockedDate(ProductItem item) {
    final datedBatches =
        item.batches.where((b) => b.receivedAt.year > 1971).toList()
          ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
    if (datedBatches.isNotEmpty) {
      return datedBatches.first.receivedAt.toLocal();
    }
    return productAddedDate(item);
  }

  double get totalCustomerCreditPending => dashboardBills
      .where((b) => b.status == BillStatus.completed && b.isCreditBill)
      .fold(0.0, (sum, b) => sum + b.creditBalance);

  double get totalSupplierPayablePending => supplierReminders
      .where((s) => !s.isSettled)
      .fold(0.0, (sum, s) => sum + s.balanceDue);

  // ---- Profit / Cost / Discount analytics (completed bills only) ----
  /// Line-level discounts + bill-level discount given on a bill.
  double billDiscountGiven(SaleBill bill) {
    final lineDiscounts = bill.lines.fold<double>(
      0.0,
      (sum, l) => sum + (l.isPackageChild ? 0.0 : l.discountAmount),
    );
    return lineDiscounts + bill.billDiscount;
  }

  double get totalCostOfGoodsSold {
    return completedBills.fold(0.0, (sum, b) => sum + billCost(b));
  }

  double get grossSalesBeforeDiscounts =>
      totalSalesRevenue + totalDiscountsGiven;

  double get netProfit => grossProfit - totalExpenses;

  List<({SaleBill bill, ProductReturnRecord record})> get returnHistory => [
    for (final bill in dashboardBills)
      for (final record in bill.returns) (bill: bill, record: record),
  ]..sort((a, b) => b.record.returnedAt.compareTo(a.record.returnedAt));

  double get totalDamageLoss =>
      returnHistory.fold<double>(0, (sum, row) => sum + row.record.damageLoss);

  /// Total value of current stock at cost price.
  double get inventoryValueAtCost => products.fold(
    0.0,
    (sum, p) =>
        sum +
        p.batches.fold<double>(0, (v, b) => v + b.buyingPrice * b.quantity),
  );

  int get returnedBillsCount => dashboardBills
      .where(
        (b) =>
            b.status == BillStatus.returned ||
            b.status == BillStatus.cancelled ||
            b.returns.isNotEmpty,
      )
      .length;

  int get totalReturnedItemsCount {
    int count = 0;
    for (final b in dashboardBills) {
      if (b.returns.isNotEmpty) {
        for (final r in b.returns) {
          for (final item in r.items) {
            count += item.quantity;
          }
        }
      } else if (b.status != BillStatus.completed) {
        for (final l in b.lines) {
          if (!l.isPackageChild) count += l.quantity;
        }
      }
    }
    return count;
  }

  double get totalReturnedAmount {
    double sum = 0.0;
    for (final b in dashboardBills) {
      if (b.returns.isNotEmpty) {
        for (final r in b.returns) {
          sum += r.totalRefund;
        }
      } else if (b.status != BillStatus.completed) {
        sum += b.grandTotal;
      }
    }
    return sum;
  }

  // 1. Add / Update Product & Sequential Label Counter
  Future<String?> deleteInventoryProduct(Set<String> productIds) async {
    if (currentRole != UserRole.admin)
      return 'Only an administrator can delete products.';
    if (productIds.isEmpty ||
        productIds.any((id) => !products.any((p) => p.id == id))) {
      return 'This product no longer exists. Refresh inventory and try again.';
    }
    final packageIds = packages
        .where(
          (p) => p.items.any((entry) => productIds.contains(entry.productId)),
        )
        .map((p) => p.id)
        .toSet();
    if (cartLines.any(
      (line) =>
          productIds.contains(line.productId) ||
          packageIds.contains(line.productId),
    )) {
      return 'Remove this product and its packages from the current bill before deleting it.';
    }
    try {
      await flushLocalWrites();
      await localDb.deleteProductsAndPackages(
        productIds: productIds,
        packageIds: packageIds,
      );
    } catch (error) {
      return 'Could not delete the product. Please try again.';
    }
    products.removeWhere((p) => productIds.contains(p.id));
    packages.removeWhere((p) => packageIds.contains(p.id));
    _markDirtyAndNotify({'products', if (packageIds.isNotEmpty) 'packages'});
    return null;
  }

  List<ProductItem> addProductWithParts({
    required String sku,
    required String name,
    required ProductCategory category,
    required double sellingPrice,
    required List<ProductPartInput> parts,
    required String location,
    CustomerDiscountType discountType = CustomerDiscountType.none,
    double discountValue = 0,
    int minStockLevel = 3,
    String? supplierId,
    String? supplierName,
    String? supplierPhone,
    double? amountToPaySupplier,
    DateTime? supplierDueDate,
    String? responsiblePerson,
  }) {
    // Validate every row before adding anything to inventory.
    if (name.trim().isEmpty || parts.isEmpty) {
      throw ArgumentError('Enter a product name and at least one part.');
    }
    if (!sellingPrice.isFinite || sellingPrice < 0) {
      throw ArgumentError('Enter a valid complete product selling price.');
    }
    if (!discountValue.isFinite || discountValue < 0) {
      throw ArgumentError('Enter a valid discount amount.');
    }
    if (packages.any(
      (p) => p.code.trim().toLowerCase() == sku.trim().toLowerCase(),
    )) {
      throw ArgumentError(
        'A complete product or package already uses this code.',
      );
    }
    final names = <String>{};
    for (final part in parts) {
      if (part.name.trim().isEmpty ||
          !names.add(part.name.trim().toLowerCase())) {
        throw ArgumentError('Each part needs a different name.');
      }
      final error = validateProductCode(sku: sku, component: part.name);
      if (error != null) throw ArgumentError(error);
      if (!part.sellingPrice.isFinite ||
          part.sellingPrice < 0 ||
          !part.costPrice.isFinite ||
          part.costPrice < 0 ||
          part.stockQty < 0 ||
          part.quantityPerProduct < 1) {
        throw ArgumentError(
          'Enter valid prices, non-negative stock and a quantity per product of at least 1 for each part.',
        );
      }
    }
    final created = <ProductItem>[];
    for (final part in parts) {
      created.add(
        addProduct(
          sku: sku.trim(),
          component: part.name.trim(),
          name: name.trim(),
          category: category,
          unitPrice: part.sellingPrice,
          costPrice: part.costPrice,
          stockQty: part.stockQty,
          minStockLevel: minStockLevel,
          location: location,
          itemsPerBox: 1,
          boxBarcode: '',
          supplierId: supplierId,
          supplierName: supplierName,
          supplierPhone: supplierPhone,
          amountToPaySupplier: created.isEmpty ? amountToPaySupplier : null,
          supplierDueDate: supplierDueDate,
          responsiblePerson: responsiblePerson,
        ),
      );
    }
    addCustomPackage(
      code: sku.trim(),
      name: name.trim(),
      description: 'Complete product with separately stocked parts.',
      isProductSet: true,
      packagePrice: sellingPrice,
      discountType: discountType,
      discountValue: discountValue,
      items: [
        for (var i = 0; i < created.length; i++)
          PackageItemEntry(
            productId: created[i].id,
            productName: created[i].displayName,
            sku: created[i].sku,
            quantity: parts[i].quantityPerProduct,
          ),
      ],
    );
    return created;
  }

  String? validateProductCode({
    required String sku,
    required String component,
    String? productId,
  }) {
    if (sku.trim().isEmpty) return 'Product code is required.';
    final matches = products.where(
      (p) =>
          p.id != productId &&
          p.sku.trim().toLowerCase() == sku.trim().toLowerCase(),
    );
    if (matches.isEmpty) return null;
    if (component.trim().isEmpty) {
      return 'This code already exists. Enter a component, such as Commode or Tank.';
    }
    if (matches.any(
      (p) => p.component.trim().toLowerCase() == component.trim().toLowerCase(),
    )) {
      return 'This component already exists under this code. Use Add Stock instead.';
    }
    return null;
  }

  ProductItem addProduct({
    required String sku,
    String component = '',
    required String name,
    required ProductCategory category,
    required double unitPrice,
    required double costPrice,
    required int stockQty,
    required int minStockLevel,
    required String location,
    required int itemsPerBox,
    required String boxBarcode,
    String? tileSize,
    String? shadeBatch,
    String? supplierId,
    CustomerDiscountType discountType = CustomerDiscountType.none,
    double discountValue = 0.0,
    // Optional Supplier Payment Reminder when adding stock
    String? supplierName,
    String? supplierPhone,
    double? amountToPaySupplier,
    DateTime? supplierDueDate,
    String? responsiblePerson,
  }) {
    final codeError = validateProductCode(sku: sku, component: component);
    if (codeError != null) throw ArgumentError(codeError);
    var timestamp = DateTime.now().microsecondsSinceEpoch;
    while (products.any((p) => p.id == 'PRD-$timestamp')) {
      timestamp++;
    }
    final productId = 'PRD-$timestamp';
    final normalizedDiscountVal = discountType == CustomerDiscountType.none
        ? 0.0
        : (discountType == CustomerDiscountType.percentage
              ? discountValue.clamp(0.0, 100.0)
              : discountValue.clamp(0.0, double.infinity));
    final now = DateTime.now();
    final initialBatch = StockBatch(
      id: 'OPEN-$productId',
      receivedAt: now,
      quantity: stockQty,
      initialQuantity: stockQty,
      buyingPrice: costPrice,
      sellingPrice: unitPrice,
      location: location,
      supplierName: supplierName,
    );
    final newItem = ProductItem(
      stockBatches: [initialBatch],
      id: productId,
      sku: sku.trim(),
      component: component.trim(),
      name: name,
      category: category,
      unitPrice: unitPrice,
      costPrice: costPrice,
      stockQty: stockQty,
      minStockLevel: minStockLevel,
      location: location,
      itemsPerBox: itemsPerBox < 1 ? 1 : itemsPerBox,
      boxBarcode: component.trim().isNotEmpty
          ? 'BOX-${sku.trim()}-$productId'
          : (boxBarcode.isEmpty ? 'BOX-${sku.trim()}' : boxBarcode),
      tileSize: tileSize,
      shadeBatch: shadeBatch,
      lastLabelSequence: stockQty,
      supplierId: supplierId,
      supplierName: supplierName,
      discountType: normalizedDiscountVal <= 0
          ? CustomerDiscountType.none
          : discountType,
      discountValue: normalizedDiscountVal,
    );
    products.insert(0, newItem);

    bool hasReminder = false;
    if (supplierName != null &&
        supplierName.trim().isNotEmpty &&
        amountToPaySupplier != null &&
        amountToPaySupplier > 0) {
      hasReminder = true;
      final reminder = SupplierPaymentReminder(
        id: _nextId('SUP'),
        supplierName: supplierName.trim(),
        supplierPhone: supplierPhone?.trim() ?? '',
        itemsSummary: '$name ($stockQty pcs)',
        totalAmountToPay: amountToPaySupplier,
        paidAmount: 0,
        purchaseDate: DateTime.now(),
        dueDate:
            supplierDueDate ?? DateTime.now().add(const Duration(days: 14)),
        responsiblePerson: responsiblePerson ?? currentUserName,
      );
      supplierReminders.insert(0, reminder);
    }

    _markDirtyAndNotify({'products', if (hasReminder) 'reminders'});
    return newItem;
  }

  /// Admin-only: Edit existing product / stock details, save locally, and sync only `products`.
  bool updateProduct({
    required String productId,
    required String sku,
    String? component,
    required String name,
    required ProductCategory category,
    required double unitPrice,
    required double costPrice,
    required int stockQty,
    required int minStockLevel,
    required String location,
    required int itemsPerBox,
    required String boxBarcode,
    String? tileSize,
    String? shadeBatch,
    CustomerDiscountType? discountType,
    double? discountValue,
  }) {
    if (currentRole != UserRole.admin) return false;
    final idx = products.indexWhere((p) => p.id == productId);
    if (idx == -1) return false;

    final current = products[idx];
    final nextComponent = (component ?? current.component).trim();
    if (validateProductCode(
          sku: sku,
          component: nextComponent,
          productId: productId,
        ) !=
        null) {
      return false;
    }
    final nextDiscountType = discountType ?? current.discountType;
    final rawDiscountVal = discountValue ?? current.discountValue;
    final normalizedDiscountVal = nextDiscountType == CustomerDiscountType.none
        ? 0.0
        : (nextDiscountType == CustomerDiscountType.percentage
              ? rawDiscountVal.clamp(0.0, 100.0)
              : rawDiscountVal.clamp(0.0, double.infinity));
    final adjustedBatches = current
        .copyWith(stockQty: max(0, stockQty))
        .batches
        .toList();
    final latest = adjustedBatches.last;
    adjustedBatches[adjustedBatches.length - 1] = StockBatch(
      id: latest.id,
      receivedAt: latest.receivedAt,
      quantity: latest.quantity,
      initialQuantity: latest.initialQuantity,
      buyingPrice: costPrice,
      sellingPrice: unitPrice,
      location: location,
      supplierName: latest.supplierName ?? current.supplierName,
    );
    final updated = current.copyWith(
      stockBatches: adjustedBatches,
      sku: sku.trim(),
      component: nextComponent,
      name: name,
      category: category,
      unitPrice: unitPrice,
      costPrice: costPrice,
      stockQty: stockQty < 0 ? 0 : stockQty,
      minStockLevel: minStockLevel < 0 ? 0 : minStockLevel,
      location: location,
      itemsPerBox: itemsPerBox < 1 ? 1 : itemsPerBox,
      boxBarcode:
          nextComponent.isNotEmpty &&
              (boxBarcode.trim().isEmpty ||
                  boxBarcode.trim() == 'BOX-${current.sku}')
          ? 'BOX-${sku.trim()}-$productId'
          : (boxBarcode.trim().isEmpty
                ? 'BOX-${sku.trim()}'
                : boxBarcode.trim()),
      tileSize: tileSize,
      shadeBatch: shadeBatch,
      discountType: normalizedDiscountVal <= 0
          ? CustomerDiscountType.none
          : nextDiscountType,
      discountValue: normalizedDiscountVal,
    );

    products[idx] = updated;

    _markDirtyAndNotify({'products'});
    return true;
  }

  /// Advances and persists `lastLabelSequence` after printing labels so numbers never repeat.
  void recordPrintedLabels(String productId, int printedCount) {
    if (printedCount <= 0) return;
    final idx = products.indexWhere((p) => p.id == productId);
    if (idx == -1) return;
    final current = products[idx];
    final updated = current.copyWith(
      lastLabelSequence: current.lastLabelSequence + printedCount,
    );
    products[idx] = updated;

    _markDirtyAndNotify({'products'});
  }

  String? restockProduct({
    required String productId,
    required int addedPieces,
    double? buyingPrice,
    double? sellingPrice,
    String? newLocation,
    String? supplierName,
    String? supplierPhone,
    double? amountToPaySupplier,
    DateTime? supplierDueDate,
    String? responsiblePerson,
  }) {
    final idx = products.indexWhere((p) => p.id == productId);
    if (idx == -1) return 'Product not found.';
    final current = products[idx];
    final buy = buyingPrice ?? current.costPrice;
    final sell = sellingPrice ?? current.unitPrice;
    if (addedPieces <= 0 ||
        !buy.isFinite ||
        buy < 0 ||
        !sell.isFinite ||
        sell <= 0) {
      return 'Enter a positive quantity and selling price, and a valid buying price.';
    }
    var batchNumber = DateTime.now().microsecondsSinceEpoch;
    while (current.batches.any((b) => b.id == 'GRN-$batchNumber')) {
      batchNumber++;
    }
    final effectiveSupplierName = (supplierName?.trim().isNotEmpty == true)
        ? supplierName!.trim()
        : current.supplierName;
    final batch = StockBatch(
      id: 'GRN-$batchNumber',
      receivedAt: DateTime.now(),
      quantity: addedPieces,
      initialQuantity: addedPieces,
      buyingPrice: buy,
      sellingPrice: sell,
      location: newLocation?.trim().isNotEmpty == true
          ? newLocation!.trim()
          : current.location,
      supplierName: effectiveSupplierName,
    );
    final updated = current.copyWith(
      stockBatches: [...current.batches, batch],
      costPrice: buy,
      unitPrice: sell,
      stockQty: current.stockQty + addedPieces,
      location: (newLocation != null && newLocation.trim().isNotEmpty)
          ? newLocation.trim()
          : current.location,
    );
    products[idx] = updated;

    bool hasReminder = false;
    if (supplierName != null &&
        supplierName.trim().isNotEmpty &&
        amountToPaySupplier != null &&
        amountToPaySupplier > 0) {
      hasReminder = true;
      final reminder = SupplierPaymentReminder(
        id: _nextId('SUP'),
        supplierName: supplierName.trim(),
        supplierPhone: supplierPhone?.trim() ?? '',
        itemsSummary: '${current.name} (+$addedPieces pcs)',
        totalAmountToPay: amountToPaySupplier,
        paidAmount: 0,
        purchaseDate: DateTime.now(),
        dueDate:
            supplierDueDate ?? DateTime.now().add(const Duration(days: 14)),
        responsiblePerson: responsiblePerson ?? currentUserName,
      );
      supplierReminders.insert(0, reminder);
    }

    _markDirtyAndNotify({'products', if (hasReminder) 'reminders'});
    return null;
  }

  // 2. POS Cart Operations (Single Item, Partial/Full Box, Custom Package + Add-ons)
  /// Scanner submissions must resolve to one product or component. Exact label
  /// matches take priority over shared model codes and search substrings.
  List<ProductItem> productsMatchingBarcode(String value) {
    final code = value.trim().toLowerCase();
    if (code.isEmpty) return [];
    final encoded = products.where((p) => p.matchesBarcode(code)).toList();
    return encoded.isNotEmpty
        ? encoded
        : products
              .where(
                (p) =>
                    p.sku.toLowerCase() == code ||
                    p.labelCode.toLowerCase() == code ||
                    (p.boxBarcode.isNotEmpty &&
                        p.boxBarcode.toLowerCase() == code),
              )
              .toList();
  }

  String? addBarcodeToCart(String value) {
    final code = value.trim().toLowerCase();
    if (code.isEmpty) return 'Scan a barcode or enter an exact product code.';
    final matches = productsMatchingBarcode(value);
    if (matches.isEmpty) return 'No product found for barcode "$value".';
    if (matches.length != 1)
      return 'This code matches multiple parts. Scan the specific part label.';
    final product = matches.single;
    final batchId = product.batchIdForBarcode(code);
    final isBox = product.isBoxBarcode(code);
    if (isBox)
      return addBoxSelectionToCart(
        product: product,
        givenPiecesFromBox: product.itemsPerBox,
        stockBatchId: batchId,
      );
    return addSingleItemToCart(product, stockBatchId: batchId);
  }

  int cartQtyForProduct(String productId) {
    int total = 0;
    for (final line in cartLines) {
      if (!line.isPackageHeader && line.productId == productId) {
        total += line.quantity;
      }
    }
    return total;
  }

  int remainingStockForProduct(ProductItem product) {
    product = products.where((p) => p.id == product.id).firstOrNull ?? product;
    return (product.stockQty - cartQtyForProduct(product.id)).clamp(
      0,
      product.stockQty,
    );
  }

  /// Reserve explicitly selected batches first, then allocate packages/legacy
  /// cart lines to the oldest available stock.
  Map<String, int> availableBatchQuantities(
    ProductItem product, {
    int? excludingLine,
  }) {
    final current =
        products.where((p) => p.id == product.id).firstOrNull ?? product;
    final available = {for (final b in current.batches) b.id: b.quantity};
    var automatic = 0;
    for (var i = 0; i < cartLines.length; i++) {
      final line = cartLines[i];
      if (i == excludingLine ||
          line.isPackageHeader ||
          line.productId != product.id)
        continue;
      if (line.stockBatchId != null) {
        available[line.stockBatchId!] =
            (available[line.stockBatchId!] ?? 0) - line.quantity;
      } else {
        automatic += line.quantity;
      }
    }
    for (final batch in current.batches) {
      final take = min(automatic, max(0, available[batch.id] ?? 0));
      available[batch.id] = (available[batch.id] ?? 0) - take;
      automatic -= take;
    }
    return available;
  }

  int remainingStockForBatch(
    ProductItem product,
    String batchId, {
    int? excludingLine,
  }) => max(
    0,
    availableBatchQuantities(product, excludingLine: excludingLine)[batchId] ??
        0,
  );

  double _batchDiscount(ProductItem product, double price) =>
      product.copyWith(unitPrice: price).discountPerUnit();

  String? addSingleItemToCart(
    ProductItem product, {
    int quantity = 1,
    String? stockBatchId,
  }) {
    product = products.where((p) => p.id == product.id).firstOrNull ?? product;
    if (quantity <= 0) {
      return 'Enter a valid quantity greater than 0.';
    }
    final remaining = remainingStockForProduct(product);
    if (quantity > remaining) {
      return remaining == 0
          ? 'All ${product.stockQty} pcs of "${product.displayName}" are already in the bill.'
          : 'Only $remaining pcs of "${product.displayName}" available in stock.';
    }

    final available = availableBatchQuantities(product);
    if (stockBatchId != null && quantity > (available[stockBatchId] ?? 0)) {
      return 'Only ${max(0, available[stockBatchId] ?? 0)} pcs available in the selected stock batch.';
    }
    var left = quantity;
    for (final batch in product.batches) {
      if (stockBatchId != null && batch.id != stockBatchId) continue;
      final take = min(left, max(0, available[batch.id] ?? 0));
      if (take == 0) continue;
      _addBatchLine(product, batch, take);
      left -= take;
      if (left == 0) break;
    }
    notifyListeners();
    return null;
  }

  void _addBatchLine(ProductItem product, StockBatch batch, int quantity) {
    final existingIdx = cartLines.indexWhere(
      (l) =>
          l.productId == product.id &&
          l.stockBatchId == batch.id &&
          l.unitPrice == batch.sellingPrice &&
          !l.isPackageChild &&
          !l.isPackageHeader &&
          !l.isFromBox,
    );
    final perUnitDiscount = _batchDiscount(product, batch.sellingPrice);
    if (existingIdx != -1) {
      final old = cartLines[existingIdx];
      final newQty = old.quantity + quantity;
      final effectivePerUnitDiscount = old.quantity > 0 && old.discountAmount > 0
          ? (old.discountAmount / old.quantity)
          : (product.hasDiscount ? perUnitDiscount : 0.0);
      final newDiscount = effectivePerUnitDiscount * newQty;
      cartLines[existingIdx] = BillLineItem(
        stockBatchId: batch.id,
        productId: old.productId,
        sku: old.sku,
        name: old.name,
        quantity: newQty,
        unitPrice: old.unitPrice,
        discountAmount: newDiscount.clamp(0.0, old.unitPrice * newQty),
      );
    } else {
      cartLines.add(
        BillLineItem(
          stockBatchId: batch.id,
          productId: product.id,
          sku: product.sku,
          name: product.displayName,
          quantity: quantity,
          unitPrice: batch.sellingPrice,
          discountAmount: (perUnitDiscount * quantity).clamp(
            0.0,
            batch.sellingPrice * quantity,
          ),
        ),
      );
    }
  }

  int remainingCompleteProducts(InventoryProductGroup product) => product.parts
      .map((part) {
        final required = product.quantityPerProduct(part);
        return required > 0 ? remainingStockForProduct(part) ~/ required : 0;
      })
      .reduce(min);

  String? addCompleteProductToCart(InventoryProductGroup product) {
    final bundle =
        product.bundle ??
        CustomPackageBundle(
          id: 'SET-${product.parts.first.id}',
          code: product.sku,
          name: product.name,
          description: 'Complete product',
          packagePrice: product.sellingPrice,
          items: product.parts
              .map(
                (part) => PackageItemEntry(
                  productId: part.id,
                  productName: part.displayName,
                  sku: part.sku,
                  quantity: product.quantityPerProduct(part),
                ),
              )
              .toList(),
        );
    return addPackageToCart(packageBundle: bundle);
  }

  String? addSelectedPartsToCart(
    Map<ProductItem, int> selected, {
    Map<String, String> stockBatchIds = const {},
  }) {
    if (selected.isEmpty || selected.values.every((qty) => qty == 0)) {
      return 'Enter a quantity for at least one part.';
    }
    for (final entry in selected.entries) {
      if (entry.value < 0) return 'Enter valid whole quantities for each part.';
      final batchId = stockBatchIds[entry.key.id];
      if (batchId != null &&
          entry.value > remainingStockForBatch(entry.key, batchId)) {
        return 'Insufficient stock in the selected batch for ${entry.key.displayName}.';
      }
      if (!products.any((p) => p.id == entry.key.id))
        return 'This part is no longer available.';
      if (entry.value > remainingStockForProduct(entry.key)) {
        return 'Only ${remainingStockForProduct(entry.key)} pcs of "${entry.key.displayName}" are available.';
      }
    }
    for (final entry in selected.entries) {
      if (entry.value > 0)
        addSingleItemToCart(
          entry.key,
          quantity: entry.value,
          stockBatchId: stockBatchIds[entry.key.id],
        );
    }
    return null;
  }

  /// Requirement 1: Box checkout where a box has multiple items (e.g., 3 items in a box)
  /// and the cashier specifies how many items to give the customer (e.g., 1 out of 3).
  String? addBoxSelectionToCart({
    required ProductItem product,
    required int givenPiecesFromBox,
    String? stockBatchId,
  }) {
    product = products.where((p) => p.id == product.id).firstOrNull ?? product;
    if (givenPiecesFromBox <= 0) {
      return 'Select at least 1 piece from the box.';
    }
    final remaining = remainingStockForProduct(product);
    if (givenPiecesFromBox > remaining) {
      return remaining == 0
          ? 'All ${product.stockQty} pcs of "${product.displayName}" are already in the bill.'
          : 'Only $remaining pcs of "${product.displayName}" available in stock.';
    }

    final batch = stockBatchId == null
        ? null
        : product.batches.where((b) => b.id == stockBatchId).firstOrNull;
    if (stockBatchId != null &&
        (batch == null ||
            givenPiecesFromBox >
                remainingStockForBatch(product, stockBatchId))) {
      return 'Insufficient stock in the selected batch.';
    }
    // A box taken from mixed-price stock must use one receipt at a time.
    final chosen =
        batch ??
        product.batches
            .where(
              (b) =>
                  remainingStockForBatch(product, b.id) >= givenPiecesFromBox,
            )
            .firstOrNull;
    if (chosen == null) return 'Select pieces from one stock batch at a time.';
    final price = chosen.sellingPrice;
    final boxDiscount = (_batchDiscount(product, price) * givenPiecesFromBox)
        .clamp(0.0, price * givenPiecesFromBox);
    cartLines.add(
      BillLineItem(
        stockBatchId: chosen.id,
        productId: product.id,
        sku: product.boxBarcode,
        name:
            '${product.displayName} [Box (${product.itemsPerBox} pcs) -> Given: $givenPiecesFromBox]',
        quantity: givenPiecesFromBox,
        unitPrice: price,
        isFromBox: true,
        boxTotalCapacity: product.itemsPerBox,
        discountAmount: boxDiscount,
      ),
    );
    notifyListeners();
    return null;
  }

  String? updateCartLineQuantity(int index, int newQty) {
    if (index < 0 || index >= cartLines.length) return null;
    final line = cartLines[index];
    if (line.isPackageHeader || line.isPackageChild) return null;

    if (newQty <= 0) {
      cartLines.removeAt(index);
      notifyListeners();
      return null;
    }

    final prodIdx = products.indexWhere((p) => p.id == line.productId);
    double nextDiscount = line.quantity > 0 && line.discountAmount > 0
        ? (line.discountAmount / line.quantity) * newQty
        : 0.0;
    if (prodIdx != -1) {
      final product = products[prodIdx];
      if (line.stockBatchId != null &&
          newQty >
              remainingStockForBatch(
                product,
                line.stockBatchId!,
                excludingLine: index,
              )) {
        return 'Insufficient stock in the selected batch.';
      }
      final otherQty = cartQtyForProduct(line.productId) - line.quantity;
      final maxAllowed = (product.stockQty - otherQty).clamp(
        0,
        product.stockQty,
      );
      if (newQty > maxAllowed) {
        return 'Only $maxAllowed pcs of "${product.displayName}" available in stock.';
      }
      if (nextDiscount == 0 && product.hasDiscount && line.discountAmount > 0) {
        nextDiscount = _batchDiscount(product, line.unitPrice) * newQty;
      }
    }

    cartLines[index] = BillLineItem(
      stockBatchId: line.stockBatchId,
      productId: line.productId,
      sku: line.sku,
      name: line.name,
      quantity: newQty,
      unitPrice: line.unitPrice,
      isFromBox: line.isFromBox,
      boxTotalCapacity: line.boxTotalCapacity,
      discountAmount: nextDiscount.clamp(0.0, line.unitPrice * newQty),
    );
    notifyListeners();
    return null;
  }

  /// Requirement 6: Add Custom Package Bundle to Cart + Optional Extra Items (Add-ons).
  double packageRemovalReduction(
    CustomPackageBundle package,
    List<PackageItemEntry> includedItems,
  ) {
    final keptQuantities = <String, int>{};
    for (final item in includedItems) {
      keptQuantities[item.productId] =
          (keptQuantities[item.productId] ?? 0) + item.quantity;
    }
    final originalQuantities = <String, int>{};
    for (final item in package.items) {
      originalQuantities[item.productId] =
          (originalQuantities[item.productId] ?? 0) + item.quantity;
    }
    double reduction = 0;
    for (final entry in originalQuantities.entries) {
      final removed = max(0, entry.value - (keptQuantities[entry.key] ?? 0));
      final product = products.where((p) => p.id == entry.key).firstOrNull;
      reduction += removed * (product?.effectiveUnitPrice ?? 0);
    }
    return reduction.clamp(0.0, package.effectivePrice);
  }

  /// Add a package with its selected items and any extra purchases.
  /// Customer sees only Package Item list + Final Package Total (individual prices hidden),
  /// while stock deducts every included item + extra add-on accurately.
  String? addPackageToCart({
    required CustomPackageBundle packageBundle,
    Map<ProductItem, int> extraAddOns = const {},
    List<PackageItemEntry>? includedItems,
    double? packagePriceReduction,
  }) {
    final items = includedItems ?? packageBundle.items;
    if (items.isEmpty || items.any((item) => item.quantity <= 0)) {
      return 'Keep at least one included item with a valid quantity in the package.';
    }
    final reduction =
        packagePriceReduction ?? packageRemovalReduction(packageBundle, items);
    if (!reduction.isFinite ||
        reduction < 0 ||
        reduction > packageBundle.effectivePrice) {
      return 'Enter a price reduction between Rs. 0 and Rs. ${packageBundle.effectivePrice.toStringAsFixed(2)}.';
    }
    // Validate total requested quantities (package items + add-ons) against remaining stock
    final requestedByProdId = <String, int>{};
    for (final pkgItem in items) {
      requestedByProdId[pkgItem.productId] =
          (requestedByProdId[pkgItem.productId] ?? 0) + pkgItem.quantity;
    }
    extraAddOns.forEach((product, qty) {
      if (qty > 0) {
        requestedByProdId[product.id] =
            (requestedByProdId[product.id] ?? 0) + qty;
      }
    });

    for (final entry in requestedByProdId.entries) {
      final prodIdx = products.indexWhere((p) => p.id == entry.key);
      if (prodIdx == -1) {
        return 'A required part is missing from inventory. Update this product or package before selling it.';
      }
      if (prodIdx != -1) {
        final prod = products[prodIdx];
        final remaining = remainingStockForProduct(prod);
        if (entry.value > remaining) {
          return 'Insufficient stock for "${prod.displayName}": needs ${entry.value} pcs, only $remaining available.';
        }
      }
    }

    // 1. Add Package Header Line (holds the package price)
    cartLines.add(
      BillLineItem(
        productId: packageBundle.id,
        sku: packageBundle.code,
        name: 'PKG: ${packageBundle.name}',
        quantity: 1,
        unitPrice: packageBundle.packagePrice,
        discountAmount: packageBundle.discountAmount + reduction,
        isPackageHeader: true,
      ),
    );

    // 2. Add Package Included Items (unitPrice = 0 on bill, but quantity deducts from stock!)
    for (final pkgItem in items) {
      cartLines.add(
        BillLineItem(
          productId: pkgItem.productId,
          sku: pkgItem.sku,
          name: '  - ${pkgItem.productName} (Included in Package)',
          quantity: pkgItem.quantity,
          // Keep the regular unit price in the saved bill for admin package
          // cost and margin reports. Receipt totals still hide included lines.
          unitPrice: products
              .firstWhere((product) => product.id == pkgItem.productId)
              .effectiveUnitPrice,
          isPackageChild: true,
          parentPackageId: packageBundle.id,
        ),
      );
    }

    // 3. Add Extra Items (Add-ons) selected during package checkout
    extraAddOns.forEach((product, qty) {
      if (qty > 0) {
        addSingleItemToCart(product, quantity: qty);
      }
    });

    notifyListeners();
    return null;
  }

  void removeCartLineAt(int index) {
    if (index < 0 || index >= cartLines.length) return;
    final removed = cartLines[index];
    if (removed.isPackageHeader) {
      // Remove only the contiguous child items belonging to this package instance.
      var end = index + 1;
      while (end < cartLines.length &&
          cartLines[end].isPackageChild &&
          cartLines[end].parentPackageId == removed.productId) {
        end++;
      }
      cartLines.removeRange(index, end);
    } else {
      cartLines.removeAt(index);
    }
    notifyListeners();
  }

  void selectCartCustomer(CustomerRecord? customer) {
    selectedCartCustomer = customer;
    if (customer != null && customer.hasDiscount) {
      billDiscountType = customer.discountType;
      billDiscountValue = customer.discountValue;
    } else if (customer == null) {
      billDiscountType = CustomerDiscountType.none;
      billDiscountValue = 0.0;
    }
    notifyListeners();
  }

  void setBillDiscount({
    required CustomerDiscountType type,
    required double value,
  }) {
    if (type == CustomerDiscountType.none || value <= 0) {
      billDiscountType = CustomerDiscountType.none;
      billDiscountValue = 0.0;
    } else {
      billDiscountType = type;
      billDiscountValue = type == CustomerDiscountType.percentage
          ? value.clamp(0.0, 100.0)
          : value;
    }
    notifyListeners();
  }

  void setCartLineDiscount(int index, double discountAmount) {
    if (index < 0 || index >= cartLines.length) return;
    final line = cartLines[index];
    if (line.isPackageChild) return;
    final clamped = discountAmount.clamp(0.0, line.grossTotal);
    cartLines[index] = line.copyWith(discountAmount: clamped);
    notifyListeners();
  }

  /// Applies a per-unit discount (e.g. Rs. 50 off each tile × 100 tiles = Rs. 5,000 total).
  void setCartLinePerUnitDiscount(int index, double perUnitDiscount) {
    if (index < 0 || index >= cartLines.length) return;
    final line = cartLines[index];
    if (line.isPackageChild) return;
    final cleanPerUnit = perUnitDiscount.clamp(0.0, line.unitPrice);
    final totalDiscount = (cleanPerUnit * line.quantity).clamp(
      0.0,
      line.grossTotal,
    );
    cartLines[index] = line.copyWith(discountAmount: totalDiscount);
    notifyListeners();
  }

  void clearCart() {
    cartLines.clear();
    selectedCartCustomer = null;
    billDiscountType = CustomerDiscountType.none;
    billDiscountValue = 0.0;
    notifyListeners();
  }

  /// Completes checkout, deducts stock for all items (including hidden package items & box items),
  /// and records Cash or Credit bill.
  SaleBill? completeCheckout({
    required double paidAmount,
    required bool isCreditBill,
    String? customerName,
    String? customerPhone,
    DateTime? creditDueDate,
  }) {
    if (cartLines.isEmpty) return null;

    final pending = {
      for (final p in products) p.id: List<StockBatch>.from(p.batches),
    };
    final finalized = List<BillLineItem>.from(cartLines);
    // Validate the entire sale before changing inventory. Explicit selections
    // reserve their receipts before automatic package allocations.
    for (final explicit in [true, false]) {
      for (var i = 0; i < cartLines.length; i++) {
        final line = cartLines[i];
        if (line.isPackageHeader || (line.stockBatchId != null) != explicit)
          continue;
        final batches = pending[line.productId];
        if (batches == null) return null;
        var left = line.quantity;
        final allocations = <StockAllocation>[];
        for (var j = 0; j < batches.length && left > 0; j++) {
          final batch = batches[j];
          if (explicit && batch.id != line.stockBatchId) continue;
          final take = min(left, batch.quantity);
          if (take <= 0) continue;
          allocations.add(
            StockAllocation(
              batchId: batch.id,
              quantity: take,
              unitCost: batch.buyingPrice,
            ),
          );
          batches[j] = batch.withQuantity(batch.quantity - take);
          left -= take;
        }
        if (left > 0) return null;
        finalized[i] = line.copyWith(stockAllocations: allocations);
      }
    }
    // Deduct stock for every real product line (including package children & box items)
    for (final productId
        in finalized
            .where((l) => !l.isPackageHeader)
            .map((l) => l.productId)
            .toSet()) {
      final idx = products.indexWhere((p) => p.id == productId);
      final batches = pending[productId]!;
      final updatedProd = products[idx].copyWith(
        stockBatches: batches,
        stockQty: batches.fold<int>(0, (sum, b) => sum + b.quantity),
      );
      products[idx] = updatedProd;
    }

    final termTag = _terminalId.isNotEmpty
        ? '-${_terminalId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase().padLeft(2, 'X').substring(max(0, _terminalId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length - 2))}'
        : '';
    var seq = 1001 + bills.length;
    final minStr = DateTime.now().minute.toString().padLeft(2, '0');
    var invoiceNumber = 'INV-$seq-$minStr$termTag';
    while (bills.any((b) => b.invoiceNo == invoiceNumber)) {
      seq++;
      invoiceNumber = 'INV-$seq-$minStr$termTag';
    }

    final effectiveCustomerName = (customerName?.trim().isNotEmpty ?? false)
        ? customerName!.trim()
        : selectedCartCustomer?.name;
    final effectiveCustomerPhone = (customerPhone?.trim().isNotEmpty ?? false)
        ? customerPhone!.trim()
        : selectedCartCustomer?.phone;

    final newBill = SaleBill(
      id: _nextId('BILL'),
      invoiceNo: invoiceNumber,
      createdAt: DateTime.now(),
      cashierName: currentUserName,
      lines: finalized,
      grandTotal: cartTotal,
      paidAmount: isCreditBill ? paidAmount : cartTotal,
      isCreditBill: isCreditBill,
      customerId: selectedCartCustomer?.id,
      customerName: effectiveCustomerName,
      customerPhone: effectiveCustomerPhone,
      billDiscount: cartBillDiscountAmount,
      creditDueDate: creditDueDate,
    );

    bills.insert(0, newBill);

    cartLines.clear();
    selectedCartCustomer = null;
    billDiscountType = CustomerDiscountType.none;
    billDiscountValue = 0.0;
    _markDirtyAndNotify({'bills', 'products'});
    return newBill;
  }

  // 5. Cashier Return / Cancel Request -> Generates Pop-up Code for Admin
  ReturnApprovalRequest requestReturnOrCancel({
    required SaleBill bill,
    required String actionType, // 'RETURN' or 'CANCEL'
    required String reason,
  }) {
    final effectiveReason =
        reason.trim().isEmpty ? 'Customer requested $actionType' : reason.trim();
    // Reuse existing unused request for this bill, updating actionType/reason if changed.
    final existingIdx = approvalRequests.indexWhere(
      (r) => r.billId == bill.id && !r.isUsed,
    );
    if (existingIdx >= 0) {
      final prev = approvalRequests[existingIdx];
      if (prev.actionType != actionType || prev.reason != effectiveReason) {
        final refreshed = ReturnApprovalRequest(
          id: prev.id,
          billId: prev.billId,
          invoiceNo: prev.invoiceNo,
          billTotal: bill.grandTotal,
          requestedByCashier: currentUserName,
          actionType: actionType,
          reason: effectiveReason,
          approvalCode: prev.approvalCode,
          requestedAt: DateTime.now(),
        );
        approvalRequests[existingIdx] = refreshed;
        _markDirtyAndNotify({'approvals'});
        if (!_inMemory && _automaticSync) {
          unawaited(syncShopLiveOnce());
        }
        return refreshed;
      }
      if (!_inMemory && _automaticSync) {
        unawaited(syncShopLiveOnce());
      }
      return prev;
    }

    final randomCode = (100000 + Random.secure().nextInt(900000)).toString();
    final req = ReturnApprovalRequest(
      id: _nextId('REQ'),
      billId: bill.id,
      invoiceNo: bill.invoiceNo,
      billTotal: bill.grandTotal,
      requestedByCashier: currentUserName,
      actionType: actionType,
      reason: effectiveReason,
      approvalCode: randomCode,
      requestedAt: DateTime.now(),
    );

    approvalRequests.insert(0, req);

    _markDirtyAndNotify({'approvals'});
    if (!_inMemory && _automaticSync) {
      unawaited(syncShopLiveOnce());
    }
    return req;
  }

  bool rejectReturnApproval(String requestId) {
    if (currentRole != UserRole.admin) return false;
    final idx = approvalRequests.indexWhere(
      (r) => r.id == requestId && !r.isUsed,
    );
    if (idx < 0) return false;
    approvalRequests[idx] = approvalRequests[idx].copyWith(isUsed: true);
    _markDirtyAndNotify({'approvals'});
    return true;
  }

  /// Validates the Admin Pop-up Code entered by the Cashier and completes the Return/Cancel,
  /// restoring stock quantities automatically.
  bool verifyCodeAndProcessReturn({
    required String billId,
    required String enteredCode,
  }) {
    final reqIdx = approvalRequests.indexWhere(
      (r) =>
          r.billId == billId &&
          !r.isUsed &&
          r.approvalCode.trim() == enteredCode.trim(),
    );
    if (reqIdx == -1) return false;

    final billIdx = bills.indexWhere((b) => b.id == billId);
    if (billIdx == -1) return false;
    final bill = bills[billIdx];
    if (bill.status != BillStatus.completed) return false;

    final req = approvalRequests[reqIdx];
    final updatedReq = req.copyWith(isUsed: true);
    approvalRequests[reqIdx] = updatedReq;

    final reversed = _reverseRemainingBillItems(bill);
    final returnRecord = ProductReturnRecord(
      id: _nextId('RET'),
      returnedAt: DateTime.now(),
      processedBy: currentUserName.isEmpty ? 'Cashier' : currentUserName,
      reason: req.reason,
      totalRefund: reversed.refundAmount,
      items: reversed.returnedEntries,
    );

    final updatedBill = bill.copyWith(
      lines: reversed.updatedLines,
      grandTotal: 0.0,
      paidAmount: 0.0,
      status: req.actionType == 'CANCEL'
          ? BillStatus.cancelled
          : BillStatus.returned,
      returnApprovalCodeUsed: enteredCode.trim(),
      returns: [...bill.returns, returnRecord],
    );
    bills[billIdx] = updatedBill;

    _markDirtyAndNotify({'approvals', 'bills', 'products'});
    return true;
  }

  /// Reverses all remaining unreturned items on [bill], restoring stock & exact
  /// batch allocations back into inventory and returning the refund total.
  ({
    List<BillLineItem> updatedLines,
    List<ReturnedLineEntry> returnedEntries,
    double refundAmount,
  })
  _reverseRemainingBillItems(SaleBill bill) {
    final updatedLines = <BillLineItem>[];
    final returnedEntries = <ReturnedLineEntry>[];
    final totalBillLinesGross = bill.lines.fold<double>(
      0.0,
      (sum, l) => sum + (l.isPackageChild ? 0.0 : l.lineTotal),
    );
    final netFactor = totalBillLinesGross > 0
        ? ((totalBillLinesGross - bill.billDiscount).clamp(
                0.0,
                totalBillLinesGross,
              ) /
              totalBillLinesGross)
        : 1.0;
    var refundAmount = 0.0;

    for (final line in bill.lines) {
      final remQty = line.remainingQty;
      if (!line.isPackageHeader && remQty > 0) {
        final pIdx = products.indexWhere((p) => p.id == line.productId);
        if (pIdx != -1) {
          products[pIdx] = _restoreLineStock(products[pIdx], line, remQty);
        }
      }
      if (remQty > 0 && !line.isPackageChild) {
        final lineRefund =
            (line.lineTotal * (remQty / max(1, line.quantity))) * netFactor;
        refundAmount += lineRefund;
        returnedEntries.add(
          ReturnedLineEntry(
            productId: line.productId,
            sku: line.sku,
            name: line.name,
            quantity: remQty,
            refundAmount: lineRefund,
            isDamaged: false,
            damageLoss: 0.0,
          ),
        );
      }
      updatedLines.add(line.copyWith(returnedQty: line.quantity));
    }
    return (
      updatedLines: updatedLines,
      returnedEntries: returnedEntries,
      refundAmount: refundAmount,
    );
  }

  /// Directly cancels an entire completed bill as Admin, reversing all remaining
  /// stock/batches/packages, zeroing revenue & customer credit balance, and closing
  /// any open approval requests for the bill.
  String? cancelBillByAdmin({
    required String billId,
    String reason = 'Cancelled by Admin',
  }) {
    if (currentRole != UserRole.admin) {
      return 'Only Admin can cancel bills directly.';
    }
    final billIdx = bills.indexWhere((b) => b.id == billId);
    if (billIdx == -1) return 'Bill not found.';
    final bill = bills[billIdx];
    if (bill.status != BillStatus.completed) {
      return 'Only completed bills can be cancelled.';
    }

    var approvalsUpdated = false;
    for (var i = 0; i < approvalRequests.length; i++) {
      final req = approvalRequests[i];
      if (req.billId == billId && !req.isUsed) {
        approvalRequests[i] = req.copyWith(isUsed: true);
        approvalsUpdated = true;
      }
    }

    final reversed = _reverseRemainingBillItems(bill);
    final returnRecord = ProductReturnRecord(
      id: _nextId('RET'),
      returnedAt: DateTime.now(),
      processedBy: currentUserName.trim().isNotEmpty
          ? currentUserName.trim()
          : 'Admin',
      reason: reason.trim().isEmpty ? 'Cancelled by Admin' : reason.trim(),
      totalRefund: reversed.refundAmount,
      items: reversed.returnedEntries,
    );

    bills[billIdx] = bill.copyWith(
      lines: reversed.updatedLines,
      grandTotal: 0.0,
      paidAmount: 0.0,
      status: BillStatus.cancelled,
      returns: [returnRecord, ...bill.returns],
    );

    _markDirtyAndNotify({
      'bills',
      'products',
      if (approvalsUpdated) 'approvals',
    });
    return null;
  }

  /// Matches a scanned product/box/sequential-label barcode to the corresponding
  /// line item on [bill] for fast barcode-driven returns.
  BillReturnScanMatch? resolveReturnBarcodeForBill(
    SaleBill bill,
    String rawCode,
  ) {
    final code = rawCode.trim().toLowerCase();
    if (code.isEmpty) return null;

    final matchedProducts = productsMatchingBarcode(rawCode);
    if (matchedProducts.isNotEmpty) {
      BillReturnScanMatch? fallbackRemaining;
      BillReturnScanMatch? fallbackExhausted;
      for (final product in matchedProducts) {
        final batchId = product.batchIdForBarcode(code);
        final isBox = product.isBoxBarcode(code);
        final suggestedQty = isBox ? max(1, product.itemsPerBox) : 1;
        for (var i = 0; i < bill.lines.length; i++) {
          final line = bill.lines[i];
          if (line.isPackageChild || line.productId != product.id) continue;
          final candidate = BillReturnScanMatch(
            lineIndex: i,
            line: line,
            suggestedQty: suggestedQty,
            isBoxScan: isBox,
            matchedBatchId: batchId,
          );
          if (batchId != null &&
              line.stockBatchId == batchId &&
              line.remainingQty > 0) {
            return candidate;
          }
          if (line.remainingQty > 0) {
            fallbackRemaining ??= candidate;
          } else {
            fallbackExhausted ??= candidate;
          }
        }
      }
      if (fallbackRemaining != null) return fallbackRemaining;
      if (fallbackExhausted != null) return fallbackExhausted;
    }

    // Fallback: match directly against the bill line's recorded SKU / box code
    // (works even if the catalog product was later edited or removed).
    BillReturnScanMatch? skuExhausted;
    for (var i = 0; i < bill.lines.length; i++) {
      final line = bill.lines[i];
      if (line.isPackageChild) continue;
      if (line.sku.trim().toLowerCase() == code) {
        final isBox =
            line.isFromBox || code.startsWith('box-') || code.contains('-b');
        final boxCap = line.boxTotalCapacity ?? 1;
        final suggestedQty = isBox && boxCap > 1 ? boxCap : 1;
        final candidate = BillReturnScanMatch(
          lineIndex: i,
          line: line,
          suggestedQty: suggestedQty,
          isBoxScan: isBox,
        );
        if (line.remainingQty > 0) return candidate;
        skuExhausted ??= candidate;
      }
    }
    return skuExhausted;
  }

  /// True if [bill] matches a search text OR a scanned product/box/label barcode.
  bool billMatchesBarcodeOrQuery(SaleBill bill, String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (bill.invoiceNo.toLowerCase().contains(q) ||
        (bill.customerName?.toLowerCase().contains(q) ?? false) ||
        (bill.customerPhone?.toLowerCase().contains(q) ?? false) ||
        bill.cashierName.toLowerCase().contains(q) ||
        bill.cashierDisplayName.toLowerCase().contains(q) ||
        bill.lines.any(
          (l) =>
              l.name.toLowerCase().contains(q) ||
              l.sku.toLowerCase().contains(q),
        )) {
      return true;
    }
    return resolveReturnBarcodeForBill(bill, rawQuery) != null;
  }

  /// Processes a partial or full product return on a completed bill,
  /// restoring stock quantities, adjusting grandTotal/paidAmount, and recording return history.
  String? processProductReturn({
    required String billId,
    required Map<int, int> lineReturnQtys,
    required String reason,
    String? approvalCodeUsed,
    Set<int> damagedLineIndexes = const {},
  }) {
    final billIdx = bills.indexWhere((b) => b.id == billId);
    if (billIdx == -1) return 'Bill not found.';
    final bill = bills[billIdx];
    if (bill.status != BillStatus.completed) {
      return 'Only completed bills can be returned.';
    }

    // If cashier used an approval code, validate and mark it used
    if (currentRole != UserRole.admin) {
      final code = approvalCodeUsed?.trim() ?? '';
      if (code.isEmpty) {
        return 'Admin approval code is required.';
      }
      final reqIdx = approvalRequests.indexWhere(
        (r) => r.billId == billId && !r.isUsed && r.approvalCode.trim() == code,
      );
      if (reqIdx == -1) {
        return 'Invalid or already used Admin approval code.';
      }
      final updatedReq = approvalRequests[reqIdx].copyWith(isUsed: true);
      approvalRequests[reqIdx] = updatedReq;
    }

    final originalSubtotal = bill.lines.fold<double>(
      0.0,
      (s, l) => s + l.lineTotal,
    );
    final netFactor = originalSubtotal > 0
        ? ((originalSubtotal - bill.billDiscount).clamp(0.0, originalSubtotal) /
              originalSubtotal)
        : 1.0;

    final updatedLines = List<BillLineItem>.from(bill.lines);
    final returnedEntries = <ReturnedLineEntry>[];
    double totalRefund = 0.0;

    for (final entry in lineReturnQtys.entries) {
      final idx = entry.key;
      final qty = entry.value;
      if (qty <= 0) continue;
      if (idx < 0 || idx >= updatedLines.length) continue;

      final line = updatedLines[idx];
      if (line.isPackageChild) continue;
      final returnQty = qty.clamp(0, line.remainingQty);
      if (returnQty <= 0) continue;

      final perUnitNet = line.quantity > 0
          ? (line.lineTotal / line.quantity) * netFactor
          : 0.0;
      final refundForLine = perUnitNet * returnQty;
      final isDamaged = damagedLineIndexes.contains(idx);
      double damageLoss = 0;
      totalRefund += refundForLine;

      updatedLines[idx] = line.copyWith(
        returnedQty: line.returnedQty + returnQty,
      );

      if (line.isPackageHeader) {
        // Restore stock for all child items inside this package
        for (int cIdx = idx + 1; cIdx < updatedLines.length; cIdx++) {
          final child = updatedLines[cIdx];
          if (!child.isPackageChild) break;
          if (child.isPackageChild &&
              child.parentPackageId == line.productId &&
              child.remainingQty > 0) {
            final restoreQty = (child.quantity * returnQty ~/ line.quantity)
                .clamp(0, child.remainingQty);
            updatedLines[cIdx] = child.copyWith(
              returnedQty: child.returnedQty + restoreQty,
            );
            final pIdx = products.indexWhere((p) => p.id == child.productId);
            if (pIdx != -1) {
              final prod = products[pIdx];
              if (isDamaged) {
                damageLoss += _lineStockCost(
                  child,
                  child.returnedQty,
                  restoreQty,
                  prod.costPrice,
                );
              } else {
                final restored = _restoreLineStock(prod, child, restoreQty);
                products[pIdx] = restored;
              }
            }
          }
        }
      } else {
        // Restore stock for regular / box item
        final pIdx = products.indexWhere((p) => p.id == line.productId);
        if (pIdx != -1) {
          final prod = products[pIdx];
          if (isDamaged) {
            damageLoss = _lineStockCost(
              line,
              line.returnedQty,
              returnQty,
              prod.costPrice,
            );
          } else {
            final restored = _restoreLineStock(prod, line, returnQty);
            products[pIdx] = restored;
          }
        }
      }

      returnedEntries.add(
        ReturnedLineEntry(
          productId: line.productId,
          sku: line.sku,
          name: line.name,
          quantity: returnQty,
          refundAmount: refundForLine,
          isDamaged: isDamaged,
          damageLoss: damageLoss,
        ),
      );
    }

    if (returnedEntries.isEmpty) {
      return 'Select at least 1 product quantity to return.';
    }

    final allReturned = updatedLines
        .where((l) => !l.isPackageChild)
        .every((l) => l.remainingQty == 0);
    final newGrandTotal = allReturned
        ? 0.0
        : (bill.grandTotal - totalRefund).clamp(0.0, bill.grandTotal);
    final newPaidAmount = bill.paidAmount.clamp(0.0, newGrandTotal);

    final returnedAt = DateTime.now();
    var returnTimestamp = returnedAt.microsecondsSinceEpoch;
    while (bill.returns.any((r) => r.id == 'RET-$returnTimestamp')) {
      returnTimestamp++;
    }
    final record = ProductReturnRecord(
      id: 'RET-$returnTimestamp',
      returnedAt: returnedAt,
      processedBy: currentUserName.trim().isNotEmpty
          ? currentUserName.trim()
          : currentRole.name,
      reason: reason.trim().isEmpty ? 'Customer product return' : reason.trim(),
      totalRefund: totalRefund,
      items: returnedEntries,
    );

    final updatedBill = bill.copyWith(
      lines: updatedLines,
      grandTotal: newGrandTotal,
      paidAmount: newPaidAmount,
      status: allReturned ? BillStatus.returned : BillStatus.completed,
      returnApprovalCodeUsed: approvalCodeUsed?.trim().isNotEmpty == true
          ? approvalCodeUsed!.trim()
          : bill.returnApprovalCodeUsed,
      returns: [record, ...bill.returns],
    );

    bills[billIdx] = updatedBill;

    _markDirtyAndNotify({
      'bills',
      'products',
      if (currentRole != UserRole.admin) 'approvals',
    });
    return null;
  }

  // 6. Custom Package Creation
  void addCustomPackage({
    required String code,
    required String name,
    required String description,
    required double packagePrice,
    required List<PackageItemEntry> items,
    CustomerDiscountType discountType = CustomerDiscountType.none,
    double discountValue = 0,
    bool isProductSet = false,
  }) {
    var timestamp = DateTime.now().microsecondsSinceEpoch;
    while (packages.any((p) => p.id == 'PKG-$timestamp')) {
      timestamp++;
    }
    final pkg = CustomPackageBundle(
      id: 'PKG-$timestamp',
      code: code,
      name: name,
      description: description,
      packagePrice: packagePrice,
      isProductSet: isProductSet,
      items: items,
      discountType: discountValue > 0
          ? discountType
          : CustomerDiscountType.none,
      discountValue: discountType == CustomerDiscountType.none
          ? 0
          : (discountType == CustomerDiscountType.percentage
                ? discountValue.clamp(0.0, 100.0)
                : discountValue.clamp(0.0, packagePrice)),
    );
    packages.insert(0, pkg);

    _markDirtyAndNotify({'packages'});
  }

  void deleteCustomPackage(String packageId) {
    packages.removeWhere((p) => p.id == packageId);

    _markDirtyAndNotify({'packages'});
  }

  String? updateCustomPackage({
    required String packageId,
    required String code,
    required String name,
    required String description,
    required double packagePrice,
    required List<PackageItemEntry> items,
  }) {
    if (currentRole != UserRole.admin)
      return 'Only an administrator can edit packages.';
    final index = packages.indexWhere(
      (p) => p.id == packageId && !p.isProductSet,
    );
    if (index == -1) return 'This custom package no longer exists.';
    if (code.trim().isEmpty ||
        name.trim().isEmpty ||
        !packagePrice.isFinite ||
        packagePrice < 0) {
      return 'Enter a package name, code and valid price.';
    }
    if (packages.any(
      (p) =>
          p.id != packageId &&
          p.code.trim().toLowerCase() == code.trim().toLowerCase(),
    )) {
      return 'This code is already used by another product or package.';
    }
    if (items.isEmpty ||
        items.any(
          (item) =>
              item.quantity <= 0 ||
              !products.any((p) => p.id == item.productId),
        )) {
      return 'Include at least one existing stock item with a valid quantity.';
    }
    final old = packages[index];
    final updated = CustomPackageBundle(
      id: old.id,
      code: code.trim(),
      name: name.trim(),
      description: description.trim(),
      packagePrice: packagePrice,
      items: items,
      isProductSet: false,
      discountType: old.discountType,
      discountValue: old.discountValue,
    );
    packages[index] = updated;

    _markDirtyAndNotify({'packages'});
    return null;
  }

  // 7. Credit & Supplier Payment Settlements
  void recordCustomerCreditPayment(String billId, double amount) {
    final idx = bills.indexWhere((b) => b.id == billId);
    if (idx == -1) return;
    final b = bills[idx];
    if (!b.isCreditBill ||
        b.status != BillStatus.completed ||
        !amount.isFinite ||
        amount <= 0 ||
        b.creditBalance <= 0)
      return;
    final received = min(amount, b.creditBalance);
    final updatedPaid = b.paidAmount + received;
    final paidAt = DateTime.now();
    var timestamp = paidAt.microsecondsSinceEpoch;
    while (b.creditPayments.any((p) => p.id == 'CPAY-$timestamp')) {
      timestamp++;
    }
    final entry = CustomerCreditPaymentEntry(
      id: 'CPAY-$timestamp',
      amount: received,
      paidAt: paidAt,
      recordedBy: currentUserName,
    );
    final updatedBill = b.copyWith(
      paidAmount: updatedPaid,
      creditPayments: [...b.creditPayments, entry],
    );
    bills[idx] = updatedBill;

    _markDirtyAndNotify({'bills'});
  }

  void recordSupplierPayment(String reminderId, double amount) {
    final idx = supplierReminders.indexWhere((s) => s.id == reminderId);
    if (idx == -1) return;
    final s = supplierReminders[idx];
    if (!amount.isFinite || amount <= 0 || s.isSettled || s.balanceDue <= 0) {
      return;
    }
    final paid = min(amount, s.balanceDue);
    final updatedPaid = (s.paidAmount + paid).clamp(0.0, s.totalAmountToPay);
    final entry = SupplierPaymentEntry(
      id: _nextId('PAY'),
      amount: paid,
      paidAt: DateTime.now(),
      recordedBy: currentUserName,
    );
    final updatedReminder = s.copyWith(
      paidAmount: updatedPaid,
      isSettled: updatedPaid >= s.totalAmountToPay,
      payments: [...s.payments, entry],
    );
    supplierReminders[idx] = updatedReminder;

    _markDirtyAndNotify({'reminders'});
  }

  void addSupplierReminder({
    required String supplierName,
    required String supplierPhone,
    required String itemsSummary,
    required double totalAmountToPay,
    required DateTime dueDate,
    required String responsiblePerson,
  }) {
    final reminder = SupplierPaymentReminder(
      id: _nextId('SUP'),
      supplierName: supplierName,
      supplierPhone: supplierPhone,
      itemsSummary: itemsSummary,
      totalAmountToPay: totalAmountToPay,
      paidAmount: 0,
      purchaseDate: DateTime.now(),
      dueDate: dueDate,
      responsiblePerson: responsiblePerson,
    );
    supplierReminders.insert(0, reminder);

    _markDirtyAndNotify({'reminders'});
  }

  // 8. Customer Management
  CustomerRecord addCustomer({
    required String name,
    required String phone,
    String? address,
    CustomerDiscountType discountType = CustomerDiscountType.none,
    double discountValue = 0.0,
  }) {
    final trimmedAddress = address?.trim();
    final customer = CustomerRecord(
      id: _nextId('CUST'),
      name: name.trim(),
      phone: phone.trim(),
      address: (trimmedAddress == null || trimmedAddress.isEmpty)
          ? null
          : trimmedAddress,
      discountType: discountValue > 0
          ? discountType
          : CustomerDiscountType.none,
      discountValue: discountType == CustomerDiscountType.none
          ? 0.0
          : discountValue,
      createdAt: DateTime.now(),
    );
    customers.insert(0, customer);

    _markDirtyAndNotify({'customers'});
    return customer;
  }

  bool updateCustomer({
    required String customerId,
    required String name,
    required String phone,
    String? address,
    CustomerDiscountType discountType = CustomerDiscountType.none,
    double discountValue = 0.0,
  }) {
    final idx = customers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return false;
    final trimmedAddress = address?.trim();
    final updated = customers[idx].copyWith(
      name: name.trim(),
      phone: phone.trim(),
      address: (trimmedAddress == null || trimmedAddress.isEmpty)
          ? null
          : trimmedAddress,
      discountType: discountValue > 0
          ? discountType
          : CustomerDiscountType.none,
      discountValue: discountType == CustomerDiscountType.none
          ? 0.0
          : discountValue,
    );
    customers[idx] = updated;

    _markDirtyAndNotify({'customers'});
    return true;
  }

  SupplierRecord addSupplier({
    required String name,
    required String phone,
    String? company,
    String? email,
    String? address,
    String? notes,
  }) {
    String? clean(String? v) {
      final t = v?.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final supplier = SupplierRecord(
      id: _nextId('SUP'),
      name: name.trim(),
      phone: phone.trim(),
      company: clean(company),
      email: clean(email),
      address: clean(address),
      notes: clean(notes),
      createdAt: DateTime.now(),
    );
    suppliers.insert(0, supplier);

    _markDirtyAndNotify({'suppliers'});
    return supplier;
  }

  bool updateSupplier({
    required String supplierId,
    required String name,
    required String phone,
    String? company,
    String? email,
    String? address,
    String? notes,
  }) {
    final idx = suppliers.indexWhere((s) => s.id == supplierId);
    if (idx == -1) return false;
    String? clean(String? v) {
      final t = v?.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final updated = suppliers[idx].copyWith(
      name: name.trim(),
      phone: phone.trim(),
      company: clean(company),
      email: clean(email),
      address: clean(address),
      notes: clean(notes),
    );
    suppliers[idx] = updated;

    _markDirtyAndNotify({'suppliers'});
    return true;
  }

  void deleteSupplier(String supplierId) {
    suppliers.removeWhere((s) => s.id == supplierId);

    _markDirtyAndNotify({'suppliers'});
  }
}
