import 'dart:async';
import 'dart:math';
import '../models/position_fix.dart';
import 'position_fix_provider.dart';

/// Simulates walking forward along a straight plantation row.
class SimulatedPositionFixProvider implements PositionFixProvider {
  final double startLat;
  final double startLon;
  final double heading;
  final double walkingSpeed; // m/s
  final double gpsAccuracy; // m
  final int updateIntervalMs;

  Timer? _timer;
  PositionFix? _lastFix;
  final StreamController<PositionFix> _fixController =
      StreamController<PositionFix>.broadcast();

  double _currentLat = 0.0;
  double _currentLon = 0.0;
  DateTime? _startTime;

  SimulatedPositionFixProvider({
    this.startLat = 3.5852, // Typical plantation lat
    this.startLon = 98.6756, // Typical plantation lon
    this.heading = 45.0, // North-East
    this.walkingSpeed = 1.0,
    this.gpsAccuracy = 3.0,
    this.updateIntervalMs = 1000,
  });

  @override
  Stream<PositionFix> get fixStream => _fixController.stream;

  @override
  PositionFix? get lastFix => _lastFix;

  @override
  Future<void> start() async {
    _currentLat = startLat;
    _currentLon = startLon;
    _startTime = DateTime.now();

    _timer = Timer.periodic(Duration(milliseconds: updateIntervalMs), (_) {
      _generateNextFix();
    });
  }

  void _generateNextFix() {
    if (_startTime == null) return;
    final now = DateTime.now();
    final elapsedSec = now.difference(_startTime!).inMilliseconds / 1000.0;

    // Distance covered
    final distanceMeters = walkingSpeed * elapsedSec;

    // Project point from start
    final projected = _projectPoint(startLat, startLon, heading, distanceMeters);
    _currentLat = projected.lat;
    _currentLon = projected.lon;

    // Add some random noise to accuracy
    final random = Random();
    final accuracyNoise = (random.nextDouble() - 0.5) * 1.5;
    final finalAccuracy = (gpsAccuracy + accuracyNoise).clamp(1.0, 10.0);

    final fix = PositionFix(
      latitude: _currentLat,
      longitude: _currentLon,
      altitude: 100.0,
      accuracy: finalAccuracy,
      heading: heading,
      speed: walkingSpeed,
      timestamp: now,
      source: PositionSource.gnss,
      fixQuality: FixQuality.gps,
    );

    _lastFix = fix;
    _fixController.add(fix);
  }

  ({double lat, double lon}) _projectPoint(
      double lat, double lon, double bearing, double distance) {
    const double earthRadius = 6378137.0;
    final double latRad = lat * pi / 180.0;
    final double lonRad = lon * pi / 180.0;
    final double bearingRad = bearing * pi / 180.0;
    final double angularDist = distance / earthRadius;

    final double newLat = asin(
      sin(latRad) * cos(angularDist) +
          cos(latRad) * sin(angularDist) * cos(bearingRad),
    );
    final double newLon = lonRad +
        atan2(
          sin(bearingRad) * sin(angularDist) * cos(latRad),
          cos(angularDist) - sin(latRad) * sin(newLat),
        );

    return (lat: newLat * 180.0 / pi, lon: newLon * 180.0 / pi);
  }

  @override
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    stop();
    _fixController.close();
  }
}
