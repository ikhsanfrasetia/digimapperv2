import 'package:latlong2/latlong.dart';
import 'navigation_target.dart';
import '../services/navigation_calculator.dart';
import '../../../gis/domain/services/gis_calculator.dart';

enum NavigationStatus {
  idle,
  navigating,
  arrived,
  cancelled,
  paused;

  String get label {
    switch (this) {
      case NavigationStatus.idle:
        return 'IDLE';
      case NavigationStatus.navigating:
        return 'NAVIGATING';
      case NavigationStatus.arrived:
        return 'ARRIVED';
      case NavigationStatus.cancelled:
        return 'CANCELLED';
      case NavigationStatus.paused:
        return 'PAUSED';
    }
  }
}

class NavigationSession {
  final NavigationStatus status;
  final NavigationTarget? target;
  final LatLng? currentPosition;
  final double distanceMeters;
  final double targetBearingDegrees;
  final String directionCardinal;
  final double relativeArrowAngleDegrees;
  final Duration? eta;
  final double currentSpeedMps;
  final double arrivalRadiusMeters;

  const NavigationSession({
    this.status = NavigationStatus.idle,
    this.target,
    this.currentPosition,
    this.distanceMeters = 0.0,
    this.targetBearingDegrees = 0.0,
    this.directionCardinal = 'N',
    this.relativeArrowAngleDegrees = 0.0,
    this.eta,
    this.currentSpeedMps = 0.0,
    this.arrivalRadiusMeters = 10.0,
  });

  bool get isActive => status == NavigationStatus.navigating || status == NavigationStatus.arrived || status == NavigationStatus.paused;
  bool get isNavigating => status == NavigationStatus.navigating;
  bool get isArrived => status == NavigationStatus.arrived;

  String get formattedDistance => GisCalculator.formatDistance(distanceMeters);
  String get formattedBearing => NavigationCalculator.formatBearing(targetBearingDegrees);
  String get formattedEta => NavigationCalculator.formatEta(eta);
  String get formattedSpeed => '${(currentSpeedMps * 3.6).toStringAsFixed(1)} km/h';

  double get signedRelativeAngleDegrees => NavigationCalculator.normalizeSignedAngle(relativeArrowAngleDegrees);

  String get relativeDirectionLabel {
    final signed = signedRelativeAngleDegrees.round();
    if (signed.abs() <= 5) return 'Ahead';
    if (signed.abs() >= 175) return 'Behind';
    if (signed > 0) return '${signed}° Right';
    return '${signed.abs()}° Left';
  }

  NavigationSession copyWith({
    NavigationStatus? status,
    NavigationTarget? target,
    LatLng? currentPosition,
    double? distanceMeters,
    double? targetBearingDegrees,
    String? directionCardinal,
    double? relativeArrowAngleDegrees,
    Duration? eta,
    double? currentSpeedMps,
    double? arrivalRadiusMeters,
  }) {
    return NavigationSession(
      status: status ?? this.status,
      target: target ?? this.target,
      currentPosition: currentPosition ?? this.currentPosition,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      targetBearingDegrees: targetBearingDegrees ?? this.targetBearingDegrees,
      directionCardinal: directionCardinal ?? this.directionCardinal,
      relativeArrowAngleDegrees: relativeArrowAngleDegrees ?? this.relativeArrowAngleDegrees,
      eta: eta ?? this.eta,
      currentSpeedMps: currentSpeedMps ?? this.currentSpeedMps,
      arrivalRadiusMeters: arrivalRadiusMeters ?? this.arrivalRadiusMeters,
    );
  }

  factory NavigationSession.initial() {
    return const NavigationSession(status: NavigationStatus.idle);
  }

  factory NavigationSession.start({
    required NavigationTarget target,
    LatLng? initialPosition,
    double arrivalRadiusMeters = 10.0,
  }) {
    double dist = 0.0;
    double bearing = 0.0;
    String dir = 'N';

    if (initialPosition != null) {
      dist = NavigationCalculator.calculateDistance(initialPosition, target.latLng);
      bearing = NavigationCalculator.calculateBearing(initialPosition, target.latLng);
      dir = NavigationCalculator.bearingToCardinal8(bearing);
    }

    final isArrived = initialPosition != null && dist <= arrivalRadiusMeters;

    return NavigationSession(
      status: isArrived ? NavigationStatus.arrived : NavigationStatus.navigating,
      target: target,
      currentPosition: initialPosition,
      distanceMeters: dist,
      targetBearingDegrees: bearing,
      directionCardinal: dir,
      relativeArrowAngleDegrees: 0.0,
      arrivalRadiusMeters: arrivalRadiusMeters,
    );
  }

  NavigationSession updateLocation({
    required LatLng newPosition,
    double speedMps = 0.0,
    double headingOrCourse = 0.0,
  }) {
    if (target == null || status == NavigationStatus.idle || status == NavigationStatus.cancelled) {
      return this;
    }

    final targetPoint = target!.latLng;
    final dist = NavigationCalculator.calculateDistance(newPosition, targetPoint);
    final bearing = NavigationCalculator.calculateBearing(newPosition, targetPoint);
    final dir = NavigationCalculator.bearingToCardinal8(bearing);
    final relAngle = NavigationCalculator.calculateRelativeAngle(bearing, headingOrCourse);
    final etaCalc = NavigationCalculator.calculateEta(dist, speedMps);

    final arrived = dist <= arrivalRadiusMeters;
    final newStatus = arrived ? NavigationStatus.arrived : (status == NavigationStatus.paused ? NavigationStatus.paused : NavigationStatus.navigating);

    return copyWith(
      status: newStatus,
      currentPosition: newPosition,
      distanceMeters: dist,
      targetBearingDegrees: bearing,
      directionCardinal: dir,
      relativeArrowAngleDegrees: relAngle,
      eta: etaCalc,
      currentSpeedMps: speedMps,
    );
  }
}
