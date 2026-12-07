class VisibilityBoost {
  final bool active;
  final double score;
  final DateTime? endsAt;
  final int durationHours;
  final double shopScore;

  const VisibilityBoost({
    required this.active,
    required this.score,
    required this.endsAt,
    required this.durationHours,
    required this.shopScore,
  });

  factory VisibilityBoost.fromJson(Map<String, dynamic> json) {
    return VisibilityBoost(
      active: json['active'] == true,
      score: _asDouble(json['score']) ?? 0,
      endsAt: _asDate(json['endsAt']),
      durationHours: _asInt(json['durationHours']) ?? 24,
      shopScore: _asDouble(json['shopScore']) ?? 10,
    );
  }
}

double? _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _asDate(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString())?.toLocal();
}
