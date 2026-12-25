import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import 'invoice_print_service.dart';
import 'local_db_service.dart';

enum StockLabelSize {
  mm25x38(38, 25),
  mm30x50(50, 30),
  mm40x60(60, 40);

  const StockLabelSize(this.widthMm, this.heightMm);
  final int widthMm;
  final int heightMm;
  String get description => '$widthMm x $heightMm mm';
  String get settingLabel => '$widthMm x $heightMm mm (width x height)';
}

class InvoiceLetterheadConfig {
  static const sinhalaConditions =
      'ඉරිදා සහ පෝය දින වසා ඇත.\n'
      '• සෙරමික් සහ පෝසිලේන් ටයිල් සවි කිරීම සඳහා ටයිල් මෝටා නිර්දේශ කෙරේ.\n'
      '• සෙරමික් නිෂ්පාදනයන්හි පලුදු හෝ වර්ණ වෙනස්වීම් තිබිය හැක. ටයිල් සවි කිරීමට පෙර අතුරා වෙනස පරීක්ෂා කර බලන්න.\n'
      '• මුල් ප්‍රමාණයම මාරු කරනු නොලැබේ.\n'
      '• භාණ්ඩ පරීක්ෂා කර රැගෙන යන්න. පසුව කරන පැමිණිලි බාර ගනු නොලැබේ.\n'
      '• ටයිල් මෝටා නැවත බාර ගනු නොලැබේ.\n'
      '• ඉතිරි වූ භාණ්ඩ සඳහා මුදල් ගෙවනුයේ දින 20ක් තුළ පමණි.';
  static const sinhalaCollectionNotice =
      'ඔබ මිලදී ගන්නා භාණ්ඩ දින 20 ක් තුළ රැගෙන යන්න. පසුව කරන පැමිණිලි බාරගනු නොලැබේ.';
  static const defaults = InvoiceLetterhead(
    companyName: 'ENIVAC BATHWARE & CERAMICS',
    tagline: 'Luxury Ceramics · Sanitaryware · Tiles & Bathware',
    address: 'No. 124, Showroom Avenue, Colombo',
    phone: '011-2345678 / 077-1234567',
    email: 'sales@enivac-demo.com',
    footerNote: 'Thank you for choosing Enivac Bathware & Ceramics! Goods sold are subject to standard warranty terms.',
    billConditions: sinhalaConditions,
    returnNotice: sinhalaCollectionNotice,
  );
  static InvoiceLetterhead current = defaults;
  static StockLabelSize labelSize = StockLabelSize.mm30x50;
  static double labelHorizontalOffsetMm = 0.0;
  static bool hideStockFromCashier = false;
  static LocalDbService? _storage;
  static const storageKey = 'invoice_letterhead_v1';
  static String get companyName => current.companyName;
  static String get tagline => current.tagline;
  static String get address => current.address;
  static String get phone => current.phone;
  static String get email => current.email;
  static String get footerNote => current.footerNote;

  static Future<void> load(LocalDbService storage) async {
    _storage = storage;
    await TileSizeCatalog.load(storage);
    final saved = await storage.readSetting(storageKey);
    if (saved == null) {
      current = defaults;
      labelSize = StockLabelSize.mm30x50;
      labelHorizontalOffsetMm = 0.0;
      hideStockFromCashier = false;
      return;
    }
    final data = jsonDecode(saved) as Map<String, dynamic>;
    labelSize = StockLabelSize.values.firstWhere(
      (size) => size.name == data['stockLabelSize'],
      orElse: () => StockLabelSize.mm30x50,
    );
    final rawOffset = (data['labelHorizontalOffsetMm'] as num?)?.toDouble() ?? 0.0;
    labelHorizontalOffsetMm = rawOffset.isFinite
        ? rawOffset.clamp(-4.0, 6.0)
        : 0.0;
    hideStockFromCashier = data['hideStockFromCashier'] == true;
    String value(String key, String fallback) =>
        data[key] as String? ?? fallback;
    final migrateFooter = data['footerTemplateVersion'] != 1;
    String footerValue(String key, String template) {
      final text = value(key, '');
      return migrateFooter && text.trim().isEmpty ? template : text;
    }

    current = InvoiceLetterhead(
      companyName: value('companyName', defaults.companyName),
      tagline: value('tagline', defaults.tagline),
      address: value('address', defaults.address),
      phone: value('phone', defaults.phone),
      email: value('email', defaults.email),
      footerNote: value('footerNote', defaults.footerNote),
      billConditions: footerValue('billConditions', sinhalaConditions),
      returnNotice: footerValue('returnNotice', sinhalaCollectionNotice),
    );
    // Upgrade older saved headers once, preserving existing shop details and
    // custom terms. Later deliberate edits (including clearing text) stay saved.
    if (migrateFooter) await save(current);
  }

  static Future<void> save(
    InvoiceLetterhead value, {
    StockLabelSize? stockLabelSize,
    double? horizontalOffsetMm,
    bool? hideStockFromCashierValue,
  }) async {
    if (value.companyName.trim().isEmpty) {
      throw ArgumentError('Enter a shop / company name.');
    }
    final storage = _storage;
    if (storage == null) throw StateError('Settings storage is not available.');
    final nextOffset = (horizontalOffsetMm ?? labelHorizontalOffsetMm).clamp(
      -4.0,
      6.0,
    );
    final nextHideStock = hideStockFromCashierValue ?? hideStockFromCashier;
    await storage.writeSetting(
      storageKey,
      jsonEncode({
        'companyName': value.companyName,
        'tagline': value.tagline,
        'address': value.address,
        'phone': value.phone,
        'email': value.email,
        'footerNote': value.footerNote,
        'billConditions': value.billConditions,
        'returnNotice': value.returnNotice,
        'footerTemplateVersion': 1,
        'stockLabelSize': (stockLabelSize ?? labelSize).name,
        'labelHorizontalOffsetMm': nextOffset,
        'hideStockFromCashier': nextHideStock,
      }),
    );
    current = value;
    labelSize = stockLabelSize ?? labelSize;
    labelHorizontalOffsetMm = nextOffset;
    hideStockFromCashier = nextHideStock;
  }

  static Map<String, dynamic> toLetterheadMap([InvoiceLetterhead? value]) {
    final v = value ?? current;
    return {
      'companyName': v.companyName,
      'tagline': v.tagline,
      'address': v.address,
      'phone': v.phone,
      'email': v.email,
      'footerNote': v.footerNote,
      'billConditions': v.billConditions,
      'returnNotice': v.returnNotice,
    };
  }

  static InvoiceLetterhead fromLetterheadMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return current;
    String value(String key, String fallback) =>
        data[key] as String? ?? fallback;
    return InvoiceLetterhead(
      companyName: value('companyName', defaults.companyName),
      tagline: value('tagline', defaults.tagline),
      address: value('address', defaults.address),
      phone: value('phone', defaults.phone),
      email: value('email', defaults.email),
      footerNote: value('footerNote', defaults.footerNote),
      billConditions: value('billConditions', sinhalaConditions),
      returnNotice: value('returnNotice', sinhalaCollectionNotice),
    );
  }
}

/// Persisted local station settings controlling whether this PC is the
/// downstairs printer terminal (with a local printer) or an upstairs Owner
/// terminal that sends print jobs via Firebase.
class StationPrinterConfig {
  static const storageKey = 'station_printer_config_v1';
  static const defaultShopSyncId = 'star_global_main';
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static bool get defaultIsPrinterTerminal =>
      !kIsWeb && !Platform.isAndroid && !Platform.isIOS;

  static String get currentPlatformLabel {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    return Platform.operatingSystem;
  }

  static bool isPrinterTerminal = true;
  static String defaultPrinterName = '';
  static String defaultLabelPrinterName = '';
  static bool autoSilentPrint = true;
  static bool autoSendCheckoutToCashier = false;
  static bool canonDoubleCopy = false;
  static String shopSyncId = defaultShopSyncId;
  static LocalDbService? _storage;

  static Future<void> load(LocalDbService storage) async {
    _storage = storage;
    final saved = await storage.readSetting(storageKey);
    if (saved == null) {
      isPrinterTerminal = defaultIsPrinterTerminal;
      defaultPrinterName = '';
      defaultLabelPrinterName = '';
      autoSilentPrint = true;
      autoSendCheckoutToCashier = false;
      canonDoubleCopy = false;
      shopSyncId = defaultShopSyncId;
      return;
    }
    final data = jsonDecode(saved) as Map<String, dynamic>;
    isPrinterTerminal =
        data['is_printer_terminal'] as bool? ?? defaultIsPrinterTerminal;
    defaultPrinterName =
        (data['default_printer_name'] as String? ?? '').trim();
    defaultLabelPrinterName =
        (data['default_label_printer_name'] as String? ?? '').trim();
    autoSilentPrint = data['auto_silent_print'] as bool? ?? true;
    // Manual Print button only: never auto-send checkout bills downstairs.
    autoSendCheckoutToCashier = false;
    canonDoubleCopy = data['canon_double_copy'] as bool? ?? false;
    final rawShop = (data['shop_sync_id'] as String? ?? '').trim();
    shopSyncId = rawShop.isEmpty ? defaultShopSyncId : rawShop;
  }

  static Future<void> save({
    required bool printerTerminal,
    required String printerName,
    String? labelPrinterName,
    required bool silentAutoPrint,
    bool? autoSendCheckout,
    bool? doubleCopyOnCanon,
    String? syncId,
    LocalDbService? storageOverride,
  }) async {
    final storage = storageOverride ?? _storage;
    final cleanPrinter = printerName.trim();
    final cleanLabelPrinter =
        (labelPrinterName ?? defaultLabelPrinterName).trim();
    final nextAutoSend = autoSendCheckout ?? autoSendCheckoutToCashier;
    final nextDoubleCopy = doubleCopyOnCanon ?? canonDoubleCopy;
    final rawSync = (syncId ?? shopSyncId).trim();
    final nextShopId = rawSync.isEmpty
        ? defaultShopSyncId
        : rawSync.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (storage != null) {
      await storage.writeSetting(
        storageKey,
        jsonEncode({
          'is_printer_terminal': printerTerminal,
          'default_printer_name': cleanPrinter,
          'default_label_printer_name': cleanLabelPrinter,
          'auto_silent_print': silentAutoPrint,
          'auto_send_checkout_to_cashier': nextAutoSend,
          'canon_double_copy': nextDoubleCopy,
          'shop_sync_id': nextShopId,
        }),
      );
    }
    isPrinterTerminal = printerTerminal;
    defaultPrinterName = cleanPrinter;
    defaultLabelPrinterName = cleanLabelPrinter;
    autoSilentPrint = silentAutoPrint;
    autoSendCheckoutToCashier = nextAutoSend;
    canonDoubleCopy = nextDoubleCopy;
    shopSyncId = nextShopId;
    changes.value++;
  }
}

/// Persisted list of reusable tile sizes so staff can 1-click pick sizes
/// (or save new custom sizes) when adding/editing tile products.
class TileSizeCatalog {
  static const storageKey = 'saved_tile_sizes_v1';
  static const List<String> defaultSizes = [
    '1x1 ft',
    '1x2 ft',
    '2x2 ft',
    '2x4 ft',
    '30x30 cm',
    '30x60 cm',
    '60x60 cm',
    '60x120 cm',
    '80x80 cm',
    '12x24 in',
    '24x24 in',
  ];

  static List<String> sizes = List<String>.from(defaultSizes);
  static LocalDbService? _storage;

  static Future<void> load(LocalDbService storage) async {
    _storage = storage;
    final saved = await storage.readSetting(storageKey);
    if (saved == null || saved.trim().isEmpty) {
      sizes = List<String>.from(defaultSizes);
      return;
    }
    try {
      final decoded = jsonDecode(saved);
      if (decoded is List) {
        final list = decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (list.isNotEmpty) {
          sizes = list;
          return;
        }
      }
    } catch (_) {}
    sizes = List<String>.from(defaultSizes);
  }

  static Future<bool> addSize(String rawSize) async {
    final clean = rawSize.trim();
    if (clean.isEmpty) return false;
    final exists = sizes.any((s) => s.toLowerCase() == clean.toLowerCase());
    if (exists) return false;
    sizes = [...sizes, clean];
    await _persist();
    return true;
  }

  static Future<void> removeSize(String size) async {
    sizes = sizes.where((s) => s != size).toList();
    if (sizes.isEmpty) {
      sizes = List<String>.from(defaultSizes);
    }
    await _persist();
  }

  static Future<void> _persist() async {
    final storage = _storage;
    if (storage == null) return;
    await storage.writeSetting(storageKey, jsonEncode(sizes));
  }
}
