enum ShopFlashKind { drop, deal }

class FlashEventSummary {
  final int id;
  final String name;
  final String? description;
  final String type;
  final DateTime startTime;
  final DateTime endTime;
  final String status;
  final int itemCount;
  final String phase;

  const FlashEventSummary({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.startTime,
    required this.endTime,
    required this.status,
    required this.itemCount,
    required this.phase,
  });

  bool get isActive => status == 'ACTIVE';

  factory FlashEventSummary.fromJson(Map<String, dynamic> json) {
    return FlashEventSummary(
      id: _asInt(json['id']) ?? 0,
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
      type: json['type']?.toString() ?? 'DROP',
      startTime: DateTime.tryParse(json['startTime']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      endTime: DateTime.tryParse(json['endTime']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      status: json['status']?.toString() ?? 'ACTIVE',
      itemCount: _asInt(json['itemCount']) ?? 0,
      phase: json['phase']?.toString() ?? 'UPCOMING',
    );
  }
}

class FlashDish {
  final int menuItemId;
  final String? nameEn;
  final String? nameMm;
  final String? nameTh;
  final String? imageUrl;
  final double originalPrice;
  final String currency;
  final double? discountAmount;
  final double? discountPercentage;

  const FlashDish({
    required this.menuItemId,
    required this.nameEn,
    required this.nameMm,
    required this.nameTh,
    required this.imageUrl,
    required this.originalPrice,
    required this.currency,
    required this.discountAmount,
    required this.discountPercentage,
  });

  String get displayName {
    final en = nameEn?.trim();
    if (en != null && en.isNotEmpty) return en;
    final mm = nameMm?.trim();
    if (mm != null && mm.isNotEmpty) return mm;
    final th = nameTh?.trim();
    if (th != null && th.isNotEmpty) return th;
    return 'Dish #$menuItemId';
  }

  factory FlashDish.fromJson(Map<String, dynamic> json) {
    return FlashDish(
      menuItemId: _asInt(json['menuItemId']) ?? _asInt(json['id']) ?? 0,
      nameEn: json['nameEn']?.toString(),
      nameMm: json['nameMm']?.toString(),
      nameTh: json['nameTh']?.toString(),
      imageUrl: json['imageUrl']?.toString(),
      originalPrice: _asDouble(json['originalPrice']) ?? _asDouble(json['price']) ?? 0,
      currency: json['currency']?.toString() ?? '฿',
      discountAmount: _positive(_asDouble(json['discountAmount'])),
      discountPercentage: _positive(_asDouble(json['discountPercentage'])),
    );
  }
}

class FlashEventDetail extends FlashEventSummary {
  final List<FlashDish> items;

  const FlashEventDetail({
    required super.id,
    required super.name,
    required super.description,
    required super.type,
    required super.startTime,
    required super.endTime,
    required super.status,
    required super.itemCount,
    required super.phase,
    required this.items,
  });

  factory FlashEventDetail.fromJson(Map<String, dynamic> json) {
    final summary = FlashEventSummary.fromJson(json);
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((item) => FlashDish.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <FlashDish>[];
    return FlashEventDetail(
      id: summary.id,
      name: summary.name,
      description: summary.description,
      type: summary.type,
      startTime: summary.startTime,
      endTime: summary.endTime,
      status: summary.status,
      itemCount: summary.itemCount,
      phase: summary.phase,
      items: items,
    );
  }
}

class FlashEventPage {
  final List<FlashEventSummary> items;
  final int page;
  final bool hasMore;

  const FlashEventPage({
    required this.items,
    required this.page,
    required this.hasMore,
  });
}

double? _positive(double? value) {
  if (value == null || value <= 0) return null;
  return value;
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double? _asDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}
