class BadgeModel {
  final int badgeID;
  final String name;
  final String? description;
  final String iconName; // e.g., "sprout_badge"
  final int pointsRequired;
  final DateTime? earnedAt;// Null if not earned yet, but part of all_milestone_badges

  BadgeModel({
    required this.badgeID,
    required this.name,
    this.description,
    required this.iconName,
    required this.pointsRequired,
    this.earnedAt,
  });

  factory BadgeModel.fromJson(Map<String, dynamic> json) {
    return BadgeModel(
      badgeID: int.parse(json['BadgeID'].toString()),
      name: json['Name'],
      description: json['Description'],
      iconName: json['IconName'],
      pointsRequired: int.parse(json['PointsRequired'].toString()),
      earnedAt: json['EarnedAt'] != null ? DateTime.tryParse(json['EarnedAt']) : null,
    );
  }

  String get iconAssetPath => 'images/badges/${iconName}.png'; // Adjust if your structure is different
}