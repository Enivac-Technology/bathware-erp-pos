import 'dart:convert';

import 'package:crypto/crypto.dart';

enum UserRole { admin, cashier }

enum ProductCategory { bathware, tile, hardware }

class ProductPartInput {
  final String name;
  final double sellingPrice;
  final double costPrice;
  final int stockQty;
  final int quantityPerProduct;

  const ProductPartInput({
    required this.name,
    required this.sellingPrice,
    required this.costPrice,
    required this.stockQty,
    required this.quantityPerProduct,
  });
}

class StockBatch {
  final String id;
  final DateTime receivedAt;
  final int quantity;
  final int? initialQuantity;
  final double buyingPrice;
  final double sellingPrice;
  final String location;
  final String? supplierName;

  const StockBatch({
    required this.id,
    required this.receivedAt,
    required this.quantity,
    this.initialQuantity,
    required this.buyingPrice,
    required this.sellingPrice,
    required this.location,
    this.supplierName,
  });

  int get receivedQuantity => initialQuantity ?? quantity;

  String get label => id.startsWith('OPEN-')
      ? 'Opening stock'
      : '${receivedAt.year}-${receivedAt.month.toString().padLeft(2, '0')}-${receivedAt.day.toString().padLeft(2, '0')} • ${id.substring(id.length > 6 ? id.length - 6 : 0)}';

  StockBatch withQuantity(int value) => StockBatch(
    id: id,
    receivedAt: receivedAt,
    quantity: value,
    initialQuantity: initialQuantity ?? quantity,
    buyingPrice: buyingPrice,
    sellingPrice: sellingPrice,
    location: location,
    supplierName: supplierName,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'receivedAt': receivedAt.toIso8601String(),
    'quantity': quantity,
    if (initialQuantity != null) 'initialQuantity': initialQuantity,
    'buyingPrice': buyingPrice,
    'sellingPrice': sellingPrice,
    'location': location,
    if (supplierName != null && supplierName!.isNotEmpty)
      'supplierName': supplierName,
  };

  factory StockBatch.fromMap(Map<String, dynamic> map) => StockBatch(
    id: map['id'] as String,
    receivedAt: DateTime.parse(map['receivedAt'] as String),
    quantity: (map['quantity'] as num).toInt(),
    initialQuantity: (map['initialQuantity'] as num?)?.toInt(),
    buyingPrice: (map['buyingPrice'] as num).toDouble(),
    sellingPrice: (map['sellingPrice'] as num).toDouble(),
    location: map['location'] as String? ?? '',
    supplierName: map['supplierName']?.toString(),
  );
}

class StockAllocation {
  final String batchId;
  final int quantity;
  final double unitCost;
  const StockAllocation({
    required this.batchId,
    required this.quantity,
    required this.unitCost,
  });
  Map<String, dynamic> toMap() => {
    'batchId': batchId,
    'quantity': quantity,
    'unitCost': unitCost,
  };
  factory StockAllocation.fromMap(Map<String, dynamic> map) => StockAllocation(
    batchId: map['batchId'] as String,
    quantity: (map['quantity'] as num).toInt(),
    unitCost: (map['unitCost'] as num).toDouble(),
  );
}

class ProductItem {
  final List<StockBatch> stockBatches;
  final String id;
  final String sku;
  final String component;
  final String name;
  final ProductCategory category;
  final double unitPrice;
  final double costPrice;
  final int stockQty; // Total individual pieces in stock
  final int minStockLevel; // Low stock alert threshold
  final String location; // e.g., "Zone A - Rack 02 - Bin 4"
  final int itemsPerBox; // e.g., 3 items/tags per box (1 if single item)
  final String boxBarcode;
  final String? tileSize; // e.g., "60x60 cm" (for tiles)
  final String? shadeBatch; // e.g., "Batch B-12" (for tiles)
  final int lastLabelSequence; // Tracks sequential label printing number
  final String? supplierId;
  final String? supplierName;
  final CustomerDiscountType discountType;
  final double discountValue;

  const ProductItem({
    this.stockBatches = const [],
    required this.id,
    required this.sku,
    this.component = '',
    required this.name,
    required this.category,
    required this.unitPrice,
    required this.costPrice,
    required this.stockQty,
    required this.minStockLevel,
    required this.location,
    this.itemsPerBox = 1,
    required this.boxBarcode,
    this.tileSize,
    this.shadeBatch,
    this.lastLabelSequence = 0,
    this.supplierId,
    this.supplierName,
    this.discountType = CustomerDiscountType.none,
    this.discountValue = 0.0,
  });

  bool get isLowStock => stockQty <= minStockLevel;

  List<StockBatch> get batches => stockBatches.isNotEmpty
      ? stockBatches
      : [
          StockBatch(
            id: 'OPEN-$id',
            receivedAt: DateTime(1970),
            quantity: stockQty,
            initialQuantity: stockQty,
            buyingPrice: costPrice,
            sellingPrice: unitPrice,
            location: location,
            supplierName: supplierName,
          ),
        ];

  // Manual quantity corrections consume oldest stock first; receipts and sales
  // pass explicit batches so their original prices and quantities are retained.
  List<StockBatch> _adjustBatches(int target) {
    final result = List<StockBatch>.from(batches);
    var difference = target - stockQty;
    if (difference > 0)
      result[0] = result[0].withQuantity(result[0].quantity + difference);
    if (difference < 0) {
      for (var i = 0; i < result.length && difference < 0; i++) {
        final take = (-difference).clamp(0, result[i].quantity);
        result[i] = result[i].withQuantity(result[i].quantity - take);
        difference += take;
      }
    }
    return result;
  }

  String get displayName => component.isEmpty ? name : '$name - $component';

  // Keep a shared model code while giving each component distinct labels.
  String get labelCode => component.isEmpty ? sku : '$sku-$id';

  // Numeric pairs use Code 128 C, keeping bars wide on a 50 mm label.
  // Derive identity from persisted IDs so reprints and app restarts agree.
  String _stockLabelPrefix(StockBatch batch, {required bool box}) {
    final digest = sha256.convert(utf8.encode(jsonEncode([id, batch.id])));
    final number =
        BigInt.parse(digest.toString().substring(0, 16), radix: 16) %
        BigInt.parse('10000000000000000');
    return '${number.toString().padLeft(16, '0')}${box ? '02' : '01'}';
  }

  String stockLabelCode(StockBatch batch, int sequence, {bool box = false}) {
    if (sequence < 1) throw ArgumentError.value(sequence, 'sequence');
    var suffix = sequence.toString().padLeft(6, '0');
    if (suffix.length.isOdd) suffix = '0$suffix';
    return '${_stockLabelPrefix(batch, box: box)}$suffix';
  }

  bool _matchesCompactLabel(
    String code,
    StockBatch batch, {
    required bool box,
  }) =>
      code.length >= 24 &&
      code.substring(16, 18) == (box ? '02' : '01') &&
      RegExp('^${_stockLabelPrefix(batch, box: box)}[0-9]{6,}\$')
          .hasMatch(code) &&
      int.tryParse(code.substring(18)) != null &&
      int.parse(code.substring(18)) > 0;

  String? batchIdForBarcode(String value) {
    final code = value.trim().toLowerCase();
    for (final batch in batches) {
      if (_matchesCompactLabel(code, batch, box: false) ||
          _matchesCompactLabel(code, batch, box: true))
        return batch.id;
      for (final prefix in [labelCode, boxBarcode]) {
        if (RegExp(
          '^${RegExp.escape('$prefix-${batch.id}'.toLowerCase())}-[sb][0-9]+\$',
        ).hasMatch(code))
          return batch.id;
      }
    }
    return null;
  }

  bool matchesBarcode(String value) {
    final code = value.trim().toLowerCase();
    return batchIdForBarcode(value) != null ||
        RegExp('^${RegExp.escape(labelCode.toLowerCase())}-s[0-9]+\$')
            .hasMatch(code) ||
        RegExp('^${RegExp.escape(boxBarcode.toLowerCase())}-b[0-9]+\$')
            .hasMatch(code);
  }

  bool isBoxBarcode(String value) {
    final code = value.trim().toLowerCase();
    if (batches.any((batch) => _matchesCompactLabel(code, batch, box: true))) {
      return true;
    }
    final prefix = boxBarcode.toLowerCase();
    return prefix.isNotEmpty &&
        (code == prefix ||
            (matchesBarcode(code) &&
                code.startsWith('$prefix-') &&
                RegExp(r'-b[0-9]+$').hasMatch(code)));
  }

  int get fullBoxesCount =>
      itemsPerBox > 1 ? (stockQty ~/ itemsPerBox) : stockQty;
  int get loosePiecesCount => itemsPerBox > 1 ? (stockQty % itemsPerBox) : 0;

  bool get hasDiscount =>
      discountType != CustomerDiscountType.none && discountValue > 0;

  double discountPerUnit() {
    if (!hasDiscount || unitPrice <= 0) return 0.0;
    if (discountType == CustomerDiscountType.percentage) {
      return (unitPrice * (discountValue / 100)).clamp(0.0, unitPrice);
    }
    return discountValue.clamp(0.0, unitPrice);
  }

  double get effectiveUnitPrice =>
      (unitPrice - discountPerUnit()).clamp(0.0, unitPrice);

  String get discountSummary {
    if (!hasDiscount) return 'No Discount';
    if (discountType == CustomerDiscountType.percentage) {
      return '${discountValue.toStringAsFixed(discountValue % 1 == 0 ? 0 : 1)}% Off';
    }
    return 'Rs. ${discountValue.toStringAsFixed(0)} Off';
  }

  ProductItem copyWith({
    List<StockBatch>? stockBatches,
    String? id,
    String? sku,
    String? component,
    String? name,
    ProductCategory? category,
    double? unitPrice,
    double? costPrice,
    int? stockQty,
    int? minStockLevel,
    String? location,
    int? itemsPerBox,
    String? boxBarcode,
    String? tileSize,
    String? shadeBatch,
    int? lastLabelSequence,
    String? supplierId,
    String? supplierName,
    CustomerDiscountType? discountType,
    double? discountValue,
  }) {
    return ProductItem(
      stockBatches:
          stockBatches ??
          (stockQty != null && stockQty != this.stockQty
              ? _adjustBatches(stockQty)
              : this.stockBatches),
      id: id ?? this.id,
      sku: sku ?? this.sku,
      component: component ?? this.component,
      name: name ?? this.name,
      category: category ?? this.category,
      unitPrice: unitPrice ?? this.unitPrice,
      costPrice: costPrice ?? this.costPrice,
      stockQty: stockQty ?? this.stockQty,
      minStockLevel: minStockLevel ?? this.minStockLevel,
      location: location ?? this.location,
      itemsPerBox: itemsPerBox ?? this.itemsPerBox,
      boxBarcode: boxBarcode ?? this.boxBarcode,
      tileSize: tileSize ?? this.tileSize,
      shadeBatch: shadeBatch ?? this.shadeBatch,
      lastLabelSequence: lastLabelSequence ?? this.lastLabelSequence,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'sku': sku,
      'component': component,
      'name': name,
      'category': category.name,
      'unitPrice': unitPrice,
      'costPrice': costPrice,
      'stockQty': stockQty,
      'stockBatches': stockBatches.map((b) => b.toMap()).toList(),
      'minStockLevel': minStockLevel,
      'location': location,
      'itemsPerBox': itemsPerBox,
      'boxBarcode': boxBarcode,
      'tileSize': tileSize,
      'shadeBatch': shadeBatch,
      'lastLabelSequence': lastLabelSequence,
      'supplierId': supplierId,
      'supplierName': supplierName,
      'discountType': discountType.name,
      'discountValue': discountValue,
    };
  }

  factory ProductItem.fromMap(Map<String, dynamic> map) {
    return ProductItem(
      stockBatches: (map['stockBatches'] as List? ?? [])
          .map((b) => StockBatch.fromMap(Map<String, dynamic>.from(b as Map)))
          .toList(),
      id: map['id']?.toString() ?? '',
      sku: map['sku']?.toString() ?? '',
      component: map['component']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      category: ProductCategory.values.firstWhere(
        (e) => e.name == map['category'],
        orElse: () => ProductCategory.bathware,
      ),
      unitPrice: (map['unitPrice'] as num?)?.toDouble() ?? 0.0,
      costPrice: (map['costPrice'] as num?)?.toDouble() ?? 0.0,
      stockQty: (map['stockQty'] as num?)?.toInt() ?? 0,
      minStockLevel: (map['minStockLevel'] as num?)?.toInt() ?? 5,
      location: map['location']?.toString() ?? 'Main Store',
      itemsPerBox: (map['itemsPerBox'] as num?)?.toInt() ?? 1,
      boxBarcode: map['boxBarcode']?.toString() ?? '',
      tileSize: map['tileSize']?.toString(),
      shadeBatch: map['shadeBatch']?.toString(),
      lastLabelSequence: (map['lastLabelSequence'] as num?)?.toInt() ?? 0,
      supplierId: map['supplierId']?.toString(),
      supplierName: map['supplierName']?.toString(),
      discountType: CustomerDiscountType.values.firstWhere(
        (e) => e.name == map['discountType'],
        orElse: () => CustomerDiscountType.none,
      ),
      discountValue: (map['discountValue'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class InventoryProductGroup {
  final List<ProductItem> parts;
  final CustomPackageBundle? bundle;

  const InventoryProductGroup({required this.parts, this.bundle});

  bool get hasParts => parts.any((p) => p.component.isNotEmpty);
  String get name => bundle?.name ?? parts.first.name;
  String get sku => parts.first.sku;
  bool get isLowStock => parts.any((p) => p.isLowStock);

  int quantityPerProduct(ProductItem part) =>
      bundle?.items
          .where((entry) => entry.productId == part.id)
          .fold<int>(0, (sum, entry) => sum + entry.quantity) ??
      1;

  double get sellingPrice =>
      bundle?.packagePrice ??
      parts.fold<double>(
        0,
        (sum, part) => sum + part.effectiveUnitPrice * quantityPerProduct(part),
      );

  bool get hasDiscount => bundle?.hasDiscount ?? false;
  String get discountSummary => bundle?.discountSummary ?? 'No Discount';
  double get effectiveSellingPrice => bundle?.effectivePrice ?? sellingPrice;

  int get availableProducts => parts
      .map((part) {
        final required = quantityPerProduct(part);
        return required > 0 ? part.stockQty ~/ required : 0;
      })
      .reduce((a, b) => a < b ? a : b);
}

class PackageItemEntry {
  final String productId;
  final String productName;
  final String sku;
  final int quantity;

  const PackageItemEntry({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.quantity,
  });

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'sku': sku,
    'quantity': quantity,
  };

  factory PackageItemEntry.fromMap(Map<String, dynamic> map) {
    return PackageItemEntry(
      productId: map['productId']?.toString() ?? '',
      productName: map['productName']?.toString() ?? '',
      sku: map['sku']?.toString() ?? '',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
    );
  }
}

class CustomPackageBundle {
  final String id;
  final String code;
  final String name; // e.g., "Rs. 100,000 Luxury Bathroom Package"
  final String description;
  final double packagePrice; // Only final total is shown to the customer
  final List<PackageItemEntry> items;
  final bool? _isProductSet;

  // Recognize complete products saved before an explicit type was stored too.
  bool get isProductSet =>
      _isProductSet ??
      description == 'Complete product with separately stocked parts.';
  // Nullable storage also handles instances created before these fields existed
  // during hot reload. Keep the public discount values non-null.
  final CustomerDiscountType? _discountType;
  final double? _discountValue;

  CustomerDiscountType get discountType =>
      _discountType ?? CustomerDiscountType.none;
  double get discountValue => _discountValue ?? 0;

  const CustomPackageBundle({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.packagePrice,
    required this.items,
    CustomerDiscountType? discountType = CustomerDiscountType.none,
    double? discountValue = 0,
    bool? isProductSet,
  }) : _isProductSet = isProductSet,
       _discountType = discountType,
       _discountValue = discountValue;

  bool get hasDiscount =>
      discountType != CustomerDiscountType.none && discountValue > 0;

  double get discountAmount {
    if (!hasDiscount || packagePrice <= 0) return 0;
    return (discountType == CustomerDiscountType.percentage
            ? packagePrice * discountValue / 100
            : discountValue)
        .clamp(0.0, packagePrice);
  }

  double get effectivePrice =>
      (packagePrice - discountAmount).clamp(0.0, packagePrice);

  String get discountSummary {
    if (!hasDiscount) return 'No Discount';
    if (discountType == CustomerDiscountType.percentage) {
      return '${discountValue.toStringAsFixed(discountValue % 1 == 0 ? 0 : 1)}% Off';
    }
    return 'Rs. ${discountValue.toStringAsFixed(0)} Off';
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'code': code,
    'name': name,
    'description': description,
    'packagePrice': packagePrice,
    'isProductSet': isProductSet,
    'discountType': discountType.name,
    'discountValue': discountValue,
    'items': items.map((e) => e.toMap()).toList(),
  };

  factory CustomPackageBundle.fromMap(Map<String, dynamic> map) {
    final rawItems = (map['items'] as List<dynamic>?) ?? [];
    return CustomPackageBundle(
      id: map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      description: map['description']?.toString() ?? '',
      packagePrice: (map['packagePrice'] as num?)?.toDouble() ?? 0.0,
      isProductSet: map['isProductSet'] as bool?,
      discountType: CustomerDiscountType.values.firstWhere(
        (type) => type.name == map['discountType'],
        orElse: () => CustomerDiscountType.none,
      ),
      discountValue: (map['discountValue'] as num?)?.toDouble() ?? 0.0,
      items: rawItems
          .map(
            (e) =>
                PackageItemEntry.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
    );
  }
}

class BillLineItem {
  final String? stockBatchId;
  final List<StockAllocation> stockAllocations;
  final String productId;
  final String sku;
  final String name;
  final int quantity; // Actual pieces deducted from stock
  final double unitPrice; // 0 if hidden inside a package
  final bool isFromBox;
  final int? boxTotalCapacity; // e.g. took 1 out of 3 in box
  final bool isPackageChild; // True if part of a custom package (hide unit price on receipt)
  final String? parentPackageId;
  final bool isPackageHeader; // Header line for a package
  final double discountAmount;
  final int returnedQty;

  const BillLineItem({
    this.stockBatchId,
    this.stockAllocations = const [],
    required this.productId,
    required this.sku,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.isFromBox = false,
    this.boxTotalCapacity,
    this.isPackageChild = false,
    this.parentPackageId,
    this.isPackageHeader = false,
    this.discountAmount = 0.0,
    this.returnedQty = 0,
  });

  int get remainingQty => (quantity - returnedQty).clamp(0, quantity);

  double get grossTotal => isPackageChild ? 0.0 : (unitPrice * quantity);

  double get lineTotal => isPackageChild
      ? 0.0
      : ((unitPrice * quantity) - discountAmount).clamp(0.0, double.infinity);

  BillLineItem copyWith({
    List<StockAllocation>? stockAllocations,
    int? quantity,
    double? discountAmount,
    int? returnedQty,
  }) {
    return BillLineItem(
      stockBatchId: stockBatchId,
      stockAllocations: stockAllocations ?? this.stockAllocations,
      productId: productId,
      sku: sku,
      name: name,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice,
      isFromBox: isFromBox,
      boxTotalCapacity: boxTotalCapacity,
      isPackageChild: isPackageChild,
      parentPackageId: parentPackageId,
      isPackageHeader: isPackageHeader,
      discountAmount: discountAmount ?? this.discountAmount,
      returnedQty: returnedQty ?? this.returnedQty,
    );
  }

  Map<String, dynamic> toMap() => {
    'stockBatchId': stockBatchId,
    'stockAllocations': stockAllocations.map((a) => a.toMap()).toList(),
    'productId': productId,
    'sku': sku,
    'name': name,
    'quantity': quantity,
    'unitPrice': unitPrice,
    'isFromBox': isFromBox,
    'boxTotalCapacity': boxTotalCapacity,
    'isPackageChild': isPackageChild,
    'parentPackageId': parentPackageId,
    'isPackageHeader': isPackageHeader,
    'discountAmount': discountAmount,
    'returnedQty': returnedQty,
  };

  factory BillLineItem.fromMap(Map<String, dynamic> map) {
    return BillLineItem(
      stockBatchId: map['stockBatchId'] as String?,
      stockAllocations: (map['stockAllocations'] as List? ?? [])
          .map(
            (a) => StockAllocation.fromMap(Map<String, dynamic>.from(a as Map)),
          )
          .toList(),
      productId: map['productId']?.toString() ?? '',
      sku: map['sku']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (map['unitPrice'] as num?)?.toDouble() ?? 0.0,
      isFromBox: map['isFromBox'] == true,
      boxTotalCapacity: (map['boxTotalCapacity'] as num?)?.toInt(),
      isPackageChild: map['isPackageChild'] == true,
      parentPackageId: map['parentPackageId']?.toString(),
      isPackageHeader: map['isPackageHeader'] == true,
      discountAmount: (map['discountAmount'] as num?)?.toDouble() ?? 0.0,
      returnedQty: (map['returnedQty'] as num?)?.toInt() ?? 0,
    );
  }
}

enum BillStatus { completed, returned, cancelled }

class CustomerCreditPaymentEntry {
  final String id;
  final double amount;
  final DateTime paidAt;
  final String recordedBy;

  String get recordedByDisplayName => recordedBy.replaceFirst(
    RegExp(r'@gmail\.com$', caseSensitive: false),
    '',
  );

  const CustomerCreditPaymentEntry({
    required this.id,
    required this.amount,
    required this.paidAt,
    required this.recordedBy,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'amount': amount,
    'paidAt': paidAt.toIso8601String(),
    'recordedBy': recordedBy,
  };

  factory CustomerCreditPaymentEntry.fromMap(Map<String, dynamic> map) {
    return CustomerCreditPaymentEntry(
      id: map['id']?.toString() ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paidAt:
          DateTime.tryParse(map['paidAt']?.toString() ?? '') ?? DateTime.now(),
      recordedBy: map['recordedBy']?.toString() ?? '-',
    );
  }
}

class ReturnedLineEntry {
  final String productId;
  final String sku;
  final String name;
  final int quantity;
  final double refundAmount;
  final bool? _isDamaged;
  final double? _damageLoss;
  bool get isDamaged => _isDamaged ?? false;
  double get damageLoss => _damageLoss ?? 0;

  const ReturnedLineEntry({
    required this.productId,
    required this.sku,
    required this.name,
    required this.quantity,
    required this.refundAmount,
    bool isDamaged = false,
    double damageLoss = 0,
  }) : _isDamaged = isDamaged,
       _damageLoss = damageLoss;

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'sku': sku,
    'name': name,
    'quantity': quantity,
    'refundAmount': refundAmount,
    'isDamaged': isDamaged,
    'damageLoss': damageLoss,
  };

  factory ReturnedLineEntry.fromMap(Map<String, dynamic> map) {
    return ReturnedLineEntry(
      productId: map['productId']?.toString() ?? '',
      sku: map['sku']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
      refundAmount: (map['refundAmount'] as num?)?.toDouble() ?? 0.0,
      isDamaged: map['isDamaged'] == true,
      damageLoss: (map['damageLoss'] as num?)?.toDouble() ?? 0,
    );
  }
}

class ProductReturnRecord {
  final String id;
  final DateTime returnedAt;
  final String processedBy;
  final String reason;
  final double totalRefund;
  final List<ReturnedLineEntry> items;
  double get damageLoss =>
      items.fold<double>(0, (sum, item) => sum + item.damageLoss);

  const ProductReturnRecord({
    required this.id,
    required this.returnedAt,
    required this.processedBy,
    required this.reason,
    required this.totalRefund,
    required this.items,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'returnedAt': returnedAt.toIso8601String(),
    'processedBy': processedBy,
    'reason': reason,
    'totalRefund': totalRefund,
    'items': items.map((e) => e.toMap()).toList(),
  };

  factory ProductReturnRecord.fromMap(Map<String, dynamic> map) {
    final rawItems = (map['items'] as List<dynamic>?) ?? const [];
    return ProductReturnRecord(
      id: map['id']?.toString() ?? '',
      returnedAt:
          DateTime.tryParse(map['returnedAt']?.toString() ?? '') ??
          DateTime.now(),
      processedBy: map['processedBy']?.toString() ?? '-',
      reason: map['reason']?.toString() ?? '',
      totalRefund: (map['totalRefund'] as num?)?.toDouble() ?? 0.0,
      items: rawItems
          .whereType<Map>()
          .map((e) => ReturnedLineEntry.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class SaleBill {
  final String id;
  final String invoiceNo;
  final DateTime createdAt;
  final String cashierName;

  String get cashierDisplayName => cashierName.replaceFirst(
    RegExp(r'@gmail\.com$', caseSensitive: false),
    '',
  );
  final List<BillLineItem> lines;
  final double grandTotal;
  final double paidAmount;
  final bool isCreditBill;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final double billDiscount;
  final DateTime? creditDueDate;
  final BillStatus status;
  final String? returnApprovalCodeUsed;
  final List<CustomerCreditPaymentEntry> creditPayments;
  final List<ProductReturnRecord> returns;
  final double? _initialPaymentAmount;

  const SaleBill({
    required this.id,
    required this.invoiceNo,
    required this.createdAt,
    required this.cashierName,
    required this.lines,
    required this.grandTotal,
    required this.paidAmount,
    this.isCreditBill = false,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.billDiscount = 0.0,
    this.creditDueDate,
    this.status = BillStatus.completed,
    this.returnApprovalCodeUsed,
    this.creditPayments = const [],
    this.returns = const [],
    double? initialPaymentAmount,
  }) : _initialPaymentAmount = initialPaymentAmount;

  double get creditBalance =>
      (grandTotal - paidAmount).clamp(0.0, double.infinity);

  double get initialPaymentAmount =>
      _initialPaymentAmount ??
      (paidAmount -
              creditPayments.fold<double>(
                0,
                (sum, payment) => sum + payment.amount,
              ))
          .clamp(0.0, double.infinity);

  List<CustomerCreditPaymentEntry> get paymentHistory {
    final history = <CustomerCreditPaymentEntry>[
      if (initialPaymentAmount > 0)
        CustomerCreditPaymentEntry(
          id: 'INITIAL-$id',
          amount: initialPaymentAmount,
          paidAt: createdAt,
          recordedBy: cashierName,
        ),
      ...creditPayments,
    ];
    history.sort((a, b) => a.paidAt.compareTo(b.paidAt));
    return history;
  }

  SaleBill copyWith({
    List<BillLineItem>? lines,
    double? grandTotal,
    BillStatus? status,
    double? paidAmount,
    String? returnApprovalCodeUsed,
    List<CustomerCreditPaymentEntry>? creditPayments,
    List<ProductReturnRecord>? returns,
  }) {
    return SaleBill(
      id: id,
      invoiceNo: invoiceNo,
      createdAt: createdAt,
      cashierName: cashierName,
      lines: lines ?? this.lines,
      grandTotal: grandTotal ?? this.grandTotal,
      paidAmount: paidAmount ?? this.paidAmount,
      isCreditBill: isCreditBill,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      billDiscount: billDiscount,
      creditDueDate: creditDueDate,
      status: status ?? this.status,
      returnApprovalCodeUsed:
          returnApprovalCodeUsed ?? this.returnApprovalCodeUsed,
      creditPayments: creditPayments ?? this.creditPayments,
      returns: returns ?? this.returns,
      initialPaymentAmount: initialPaymentAmount,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'invoiceNo': invoiceNo,
    'createdAt': createdAt.toIso8601String(),
    'cashierName': cashierName,
    'lines': lines.map((e) => e.toMap()).toList(),
    'grandTotal': grandTotal,
    'paidAmount': paidAmount,
    'isCreditBill': isCreditBill,
    'customerId': customerId,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'billDiscount': billDiscount,
    'creditDueDate': creditDueDate?.toIso8601String(),
    'status': status.name,
    'returnApprovalCodeUsed': returnApprovalCodeUsed,
    'creditPayments': creditPayments.map((e) => e.toMap()).toList(),
    'returns': returns.map((e) => e.toMap()).toList(),
    'initialPaymentAmount': initialPaymentAmount,
  };

  factory SaleBill.fromMap(Map<String, dynamic> map) {
    final rawLines = (map['lines'] as List<dynamic>?) ?? [];
    final rawPayments = (map['creditPayments'] as List<dynamic>?) ?? [];
    final rawReturns = (map['returns'] as List<dynamic>?) ?? [];
    return SaleBill(
      id: map['id']?.toString() ?? '',
      invoiceNo: map['invoiceNo']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      cashierName: map['cashierName']?.toString() ?? 'Cashier',
      lines: rawLines
          .map((e) => BillLineItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      grandTotal: (map['grandTotal'] as num?)?.toDouble() ?? 0.0,
      paidAmount: (map['paidAmount'] as num?)?.toDouble() ?? 0.0,
      initialPaymentAmount: (map['initialPaymentAmount'] as num?)?.toDouble(),
      isCreditBill: map['isCreditBill'] == true,
      customerId: map['customerId']?.toString(),
      customerName: map['customerName']?.toString(),
      customerPhone: map['customerPhone']?.toString(),
      billDiscount: (map['billDiscount'] as num?)?.toDouble() ?? 0.0,
      creditDueDate: map['creditDueDate'] != null
          ? DateTime.tryParse(map['creditDueDate'].toString())
          : null,
      status: BillStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => BillStatus.completed,
      ),
      returnApprovalCodeUsed: map['returnApprovalCodeUsed']?.toString(),
      creditPayments: rawPayments
          .whereType<Map>()
          .map(
            (e) => CustomerCreditPaymentEntry.fromMap(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(),
      returns: rawReturns
          .whereType<Map>()
          .map((e) => ProductReturnRecord.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class ReturnApprovalRequest {
  final String id;
  final String billId;
  final String invoiceNo;
  final double billTotal;
  final String requestedByCashier;
  final String actionType; // 'RETURN' or 'CANCEL'
  final String reason;
  final String approvalCode; // 6-digit code shown on Admin pop-up
  final bool isUsed;
  final DateTime requestedAt;

  const ReturnApprovalRequest({
    required this.id,
    required this.billId,
    required this.invoiceNo,
    required this.billTotal,
    required this.requestedByCashier,
    required this.actionType,
    required this.reason,
    required this.approvalCode,
    this.isUsed = false,
    required this.requestedAt,
  });

  ReturnApprovalRequest copyWith({bool? isUsed}) {
    return ReturnApprovalRequest(
      id: id,
      billId: billId,
      invoiceNo: invoiceNo,
      billTotal: billTotal,
      requestedByCashier: requestedByCashier,
      actionType: actionType,
      reason: reason,
      approvalCode: approvalCode,
      isUsed: isUsed ?? this.isUsed,
      requestedAt: requestedAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'billId': billId,
    'invoiceNo': invoiceNo,
    'billTotal': billTotal,
    'requestedByCashier': requestedByCashier,
    'actionType': actionType,
    'reason': reason,
    'approvalCode': approvalCode,
    'isUsed': isUsed,
    'requestedAt': requestedAt.toIso8601String(),
  };

  factory ReturnApprovalRequest.fromMap(Map<String, dynamic> map) {
    return ReturnApprovalRequest(
      id: map['id']?.toString() ?? '',
      billId: map['billId']?.toString() ?? '',
      invoiceNo: map['invoiceNo']?.toString() ?? '',
      billTotal: (map['billTotal'] as num?)?.toDouble() ?? 0.0,
      requestedByCashier: map['requestedByCashier']?.toString() ?? 'Cashier',
      actionType: map['actionType']?.toString() ?? 'RETURN',
      reason: map['reason']?.toString() ?? '',
      approvalCode: map['approvalCode']?.toString() ?? '',
      isUsed: map['isUsed'] == true,
      requestedAt:
          DateTime.tryParse(map['requestedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class SupplierPaymentEntry {
  final String id;
  final double amount;
  final DateTime paidAt;
  final String recordedBy;

  const SupplierPaymentEntry({
    required this.id,
    required this.amount,
    required this.paidAt,
    required this.recordedBy,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'amount': amount,
    'paidAt': paidAt.toIso8601String(),
    'recordedBy': recordedBy,
  };

  factory SupplierPaymentEntry.fromMap(Map<String, dynamic> map) {
    return SupplierPaymentEntry(
      id: map['id']?.toString() ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paidAt:
          DateTime.tryParse(map['paidAt']?.toString() ?? '') ?? DateTime.now(),
      recordedBy: map['recordedBy']?.toString() ?? '-',
    );
  }
}

class SupplierPaymentReminder {
  final String id;
  final String supplierName;
  final String supplierPhone;
  final String itemsSummary;
  final double totalAmountToPay;
  final double paidAmount;
  final DateTime purchaseDate;
  final DateTime dueDate;
  final String? responsiblePerson;
  final bool isSettled;
  final List<SupplierPaymentEntry> payments;

  const SupplierPaymentReminder({
    required this.id,
    required this.supplierName,
    required this.supplierPhone,
    required this.itemsSummary,
    required this.totalAmountToPay,
    this.paidAmount = 0.0,
    required this.purchaseDate,
    required this.dueDate,
    this.responsiblePerson,
    this.isSettled = false,
    this.payments = const [],
  });

  double get balanceDue =>
      (totalAmountToPay - paidAmount).clamp(0.0, double.infinity);

  bool get isOverdue => !isSettled && dueDate.isBefore(DateTime.now());

  SupplierPaymentReminder copyWith({
    double? paidAmount,
    bool? isSettled,
    List<SupplierPaymentEntry>? payments,
  }) {
    return SupplierPaymentReminder(
      id: id,
      supplierName: supplierName,
      supplierPhone: supplierPhone,
      itemsSummary: itemsSummary,
      totalAmountToPay: totalAmountToPay,
      paidAmount: paidAmount ?? this.paidAmount,
      purchaseDate: purchaseDate,
      dueDate: dueDate,
      responsiblePerson: responsiblePerson,
      isSettled: isSettled ?? this.isSettled,
      payments: payments ?? this.payments,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'supplierName': supplierName,
    'supplierPhone': supplierPhone,
    'itemsSummary': itemsSummary,
    'totalAmountToPay': totalAmountToPay,
    'paidAmount': paidAmount,
    'purchaseDate': purchaseDate.toIso8601String(),
    'dueDate': dueDate.toIso8601String(),
    'responsiblePerson': responsiblePerson,
    'isSettled': isSettled,
    'payments': payments.map((p) => p.toMap()).toList(),
  };

  factory SupplierPaymentReminder.fromMap(Map<String, dynamic> map) {
    final rawPayments = map['payments'] as List<dynamic>? ?? const [];
    return SupplierPaymentReminder(
      id: map['id']?.toString() ?? '',
      supplierName: map['supplierName']?.toString() ?? '',
      supplierPhone: map['supplierPhone']?.toString() ?? '',
      itemsSummary: map['itemsSummary']?.toString() ?? '',
      totalAmountToPay: (map['totalAmountToPay'] as num?)?.toDouble() ?? 0.0,
      paidAmount: (map['paidAmount'] as num?)?.toDouble() ?? 0.0,
      purchaseDate:
          DateTime.tryParse(map['purchaseDate']?.toString() ?? '') ??
          DateTime.now(),
      dueDate:
          DateTime.tryParse(map['dueDate']?.toString() ?? '') ?? DateTime.now(),
      responsiblePerson: map['responsiblePerson']?.toString(),
      isSettled: map['isSettled'] == true,
      payments: rawPayments
          .whereType<Map>()
          .map(
            (e) => SupplierPaymentEntry.fromMap(Map<String, dynamic>.from(e)),
          )
          .toList(),
    );
  }
}

enum CustomerDiscountType { none, percentage, amount }

class CustomerRecord {
  final String id;
  final String name;
  final String phone;
  final String? address;
  final CustomerDiscountType discountType;
  final double discountValue;
  final DateTime createdAt;

  const CustomerRecord({
    required this.id,
    required this.name,
    required this.phone,
    this.address,
    this.discountType = CustomerDiscountType.none,
    this.discountValue = 0.0,
    required this.createdAt,
  });

  bool get hasDiscount =>
      discountType != CustomerDiscountType.none && discountValue > 0;

  String get discountSummary {
    if (!hasDiscount) return 'No Discount';
    if (discountType == CustomerDiscountType.percentage) {
      return '${discountValue.toStringAsFixed(discountValue % 1 == 0 ? 0 : 1)}% Off';
    }
    return 'Rs. ${discountValue.toStringAsFixed(0)} Off';
  }

  CustomerRecord copyWith({
    String? id,
    String? name,
    String? phone,
    String? address,
    CustomerDiscountType? discountType,
    double? discountValue,
    DateTime? createdAt,
  }) {
    return CustomerRecord(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'phone': phone,
    'address': address,
    'discountType': discountType.name,
    'discountValue': discountValue,
    'createdAt': createdAt.toIso8601String(),
  };

  factory CustomerRecord.fromMap(Map<String, dynamic> map) {
    return CustomerRecord(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      address: map['address']?.toString(),
      discountType: CustomerDiscountType.values.firstWhere(
        (e) => e.name == map['discountType'],
        orElse: () => CustomerDiscountType.none,
      ),
      discountValue: (map['discountValue'] as num?)?.toDouble() ?? 0.0,
      createdAt:
          DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class SupplierRecord {
  final String id;
  final String name;
  final String phone;
  final String? company;
  final String? email;
  final String? address;
  final String? notes;
  final DateTime createdAt;

  const SupplierRecord({
    required this.id,
    required this.name,
    required this.phone,
    this.company,
    this.email,
    this.address,
    this.notes,
    required this.createdAt,
  });

  SupplierRecord copyWith({
    String? id,
    String? name,
    String? phone,
    String? company,
    String? email,
    String? address,
    String? notes,
    DateTime? createdAt,
  }) {
    return SupplierRecord(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      company: company ?? this.company,
      email: email ?? this.email,
      address: address ?? this.address,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'phone': phone,
    'company': company,
    'email': email,
    'address': address,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory SupplierRecord.fromMap(Map<String, dynamic> map) {
    return SupplierRecord(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      company: map['company']?.toString(),
      email: map['email']?.toString(),
      address: map['address']?.toString(),
      notes: map['notes']?.toString(),
      createdAt:
          DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class ShopExpense {
  static const List<String> defaultCategories = [
    'Transport / Delivery',
    'Tea / Meals / Staff',
    'Electricity / Water',
    'Shop Rent',
    'Staff Salary / Advance',
    'Maintenance / Repairs',
    'Packing / Misc',
    'Other',
  ];

  final String id;
  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final String note;
  final String recordedBy;

  const ShopExpense({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    this.note = '',
    this.recordedBy = 'Admin',
  });

  ShopExpense copyWith({
    String? id,
    String? title,
    String? category,
    double? amount,
    DateTime? date,
    String? note,
    String? recordedBy,
  }) {
    return ShopExpense(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
      recordedBy: recordedBy ?? this.recordedBy,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'category': category,
    'amount': amount,
    'date': date.toIso8601String(),
    'note': note,
    'recordedBy': recordedBy,
  };

  factory ShopExpense.fromMap(Map<String, dynamic> map) {
    return ShopExpense(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      category: map['category']?.toString() ?? 'Other',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      date: DateTime.tryParse(map['date']?.toString() ?? '') ?? DateTime.now(),
      note: map['note']?.toString() ?? '',
      recordedBy: map['recordedBy']?.toString() ?? 'Admin',
    );
  }
}
