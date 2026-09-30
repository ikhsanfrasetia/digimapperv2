class AppSettings {
  final double minAccuracy;
  final int distanceFilter;
  final double deviation;
  final double maxTreeCountingDistanceMeters;
  final double sameTreeAssociationRadius;

  AppSettings({
    required this.minAccuracy,
    required this.distanceFilter,
    required this.deviation,
    this.maxTreeCountingDistanceMeters = 7.0,
    this.sameTreeAssociationRadius = 2.0,
  });

  AppSettings copyWith({
    double? minAccuracy,
    int? distanceFilter,
    double? deviation,
    double? maxTreeCountingDistanceMeters,
    double? sameTreeAssociationRadius,
  }) {
    return AppSettings(
      minAccuracy: minAccuracy ?? this.minAccuracy,
      distanceFilter: distanceFilter ?? this.distanceFilter,
      deviation: deviation ?? this.deviation,
      maxTreeCountingDistanceMeters: maxTreeCountingDistanceMeters ?? this.maxTreeCountingDistanceMeters,
      sameTreeAssociationRadius: sameTreeAssociationRadius ?? this.sameTreeAssociationRadius,
    );
  }

  factory AppSettings.defaultSettings() {
    return AppSettings(
      minAccuracy: 10.0,
      distanceFilter: 5,
      deviation: 20.0,
      maxTreeCountingDistanceMeters: 7.0,
      sameTreeAssociationRadius: 2.0,
    );
  }
}
