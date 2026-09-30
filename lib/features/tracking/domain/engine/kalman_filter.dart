import 'dart:math';

class FilteredCoordinate {
  final double latitude;
  final double longitude;
  final double estimatedAccuracy;

  const FilteredCoordinate({
    required this.latitude,
    required this.longitude,
    required this.estimatedAccuracy,
  });
}

class GpsKalmanFilter {
  static const double _degToMeters = 111320.0;

  double? _lat;
  double? _lng;
  double _variance = -1.0;
  DateTime? _lastTimestamp;

  // Process noise parameter (in meters per second)
  final double processNoiseSpeed;

  GpsKalmanFilter({this.processNoiseSpeed = 3.0});

  bool get isInitialized => _lat != null && _lng != null && _variance > 0;

  void reset() {
    _lat = null;
    _lng = null;
    _variance = -1.0;
    _lastTimestamp = null;
  }

  void setState(double lat, double lng, double accuracy, DateTime timestamp) {
    _lat = lat;
    _lng = lng;
    final acc = accuracy > 0 ? accuracy : 5.0;
    final accDeg = acc / _degToMeters;
    _variance = accDeg * accDeg;
    _lastTimestamp = timestamp;
  }

  FilteredCoordinate process({
    required double rawLat,
    required double rawLng,
    required double accuracy,
    required DateTime timestamp,
    double speed = 0.0,
    bool isTurnActive = false,
  }) {
    final acc = accuracy > 0 ? accuracy : 5.0;
    final cosLat = cos(rawLat * (pi / 180.0)).abs().clamp(0.01, 1.0);
    final lonDegToMeters = _degToMeters * cosLat;
    final avgDegToMeters = (_degToMeters + lonDegToMeters) / 2.0;
    final accDeg = acc / avgDegToMeters;
    final measurementVariance = accDeg * accDeg;

    if (!isInitialized || _lastTimestamp == null) {
      setState(rawLat, rawLng, acc, timestamp);
      return FilteredCoordinate(
        latitude: rawLat,
        longitude: rawLng,
        estimatedAccuracy: acc,
      );
    }

    // 1. Compute time delta
    final dtSec = timestamp.difference(_lastTimestamp!).inMilliseconds / 1000.0;
    _lastTimestamp = timestamp;
    final effectiveDt = (dtSec <= 0.05 ? 0.05 : dtSec).clamp(0.05, 30.0);

    // 2. Predict step: Process noise increases variance
    // Calculate implied physical speed if speed argument is zero/omitted
    final impliedSpeed = (_lat != null && _lng != null)
        ? (sqrt(pow((rawLat - _lat!) * _degToMeters, 2) + pow((rawLng - _lng!) * lonDegToMeters, 2)) / effectiveDt)
        : 0.0;
    final effectiveSpeed = speed > 0.1 ? speed : impliedSpeed;

    // Scale process noise dynamically to track physical movement tightly without lag
    double effectiveProcessSpeed;
    if (isTurnActive) {
      effectiveProcessSpeed = max(8.0, effectiveSpeed * 2.5);
    } else if (effectiveSpeed > 0.4) {
      effectiveProcessSpeed = max(processNoiseSpeed, effectiveSpeed * 1.25);
    } else {
      effectiveProcessSpeed = 0.2; // Suppress stationary jitter/drift
    }

    final processNoiseDeg = (effectiveProcessSpeed * effectiveDt) / avgDegToMeters;
    final processNoiseVariance = processNoiseDeg * processNoiseDeg;
    final predictedVariance = _variance + processNoiseVariance;

    // 3. Update step: Kalman Gain calculation
    double kalmanGain = predictedVariance / (predictedVariance + measurementVariance);
    
    // Ensure responsive gain during turns and active movement to prevent lag
    if (isTurnActive) {
      kalmanGain = max(kalmanGain, 0.85);
    } else if (speed > 1.0) {
      kalmanGain = max(kalmanGain, 0.45);
    }

    // Update state estimates
    _lat = _lat! + kalmanGain * (rawLat - _lat!);
    _lng = _lng! + kalmanGain * (rawLng - _lng!);
    _variance = (1.0 - kalmanGain) * predictedVariance;

    final estimatedAccMeters = sqrt(_variance) * avgDegToMeters;

    return FilteredCoordinate(
      latitude: _lat!,
      longitude: _lng!,
      estimatedAccuracy: estimatedAccMeters.clamp(0.5, 50.0),
    );
  }
}
