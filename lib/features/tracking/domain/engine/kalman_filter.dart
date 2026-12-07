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

/// One axis (east or north) of a constant-velocity Kalman filter:
/// state [position (m), velocity (m/s)] with a 2x2 covariance.
class _Axis {
  double pos;
  double vel;
  double p00, p01, p11;

  _Axis(this.pos, double posVar)
      : vel = 0,
        p00 = posVar,
        p01 = 0,
        p11 = 25; // unknown start velocity (±5 m/s)

  /// x = x + v·dt, P = F P Fᵀ + Q (white-noise acceleration, density [q]).
  void predict(double dt, double q) {
    pos += vel * dt;
    final dt2 = dt * dt;
    final n00 = p00 + 2 * dt * p01 + dt2 * p11 + q * dt2 * dt / 3;
    final n01 = p01 + dt * p11 + q * dt2 / 2;
    final n11 = p11 + q * dt;
    p00 = n00;
    p01 = n01;
    p11 = n11;
  }

  /// Position measurement [z] with variance [r].
  void updatePosition(double z, double r) {
    final s = p00 + r;
    final k0 = p00 / s;
    final k1 = p01 / s;
    final y = z - pos;
    pos += k0 * y;
    vel += k1 * y;
    final n00 = (1 - k0) * p00;
    final n01 = (1 - k0) * p01;
    final n11 = p11 - k1 * p01;
    p00 = n00;
    p01 = n01;
    p11 = n11;
  }

  /// Velocity measurement [z] (Doppler speed + heading) with variance [r].
  void updateVelocity(double z, double r) {
    final s = p11 + r;
    final k0 = p01 / s;
    final k1 = p11 / s;
    final y = z - vel;
    pos += k0 * y;
    vel += k1 * y;
    final n00 = p00 - k0 * p01;
    final n01 = (1 - k1) * p01;
    final n11 = (1 - k1) * p11;
    p00 = n00;
    p01 = n01;
    p11 = n11;
  }
}

/// GPS smoother with a constant-velocity model.
///
/// The previous filter only modelled position, so at speed it pulled every
/// fix back towards the previous one: the line lagged behind the vehicle and
/// cut corners. Modelling velocity (and feeding the GPS Doppler speed and
/// heading when available) predicts where the device is going, so the
/// smoothed line stays on the road at 80–100 km/h and through bends, while
/// still suppressing jitter when standing still.
class GpsKalmanFilter {
  static const double _mPerDegLat = 111320.0;

  /// A pause in fixes longer than this restarts the filter at the new fix
  /// instead of extrapolating across the gap.
  static const double _maxPredictSeconds = 30.0;

  /// Kept for API compatibility; base acceleration noise (m/s²).
  final double processNoiseSpeed;

  double? _refLat;
  double? _refLng;
  double _mPerDegLng = _mPerDegLat;
  _Axis? _east;
  _Axis? _north;
  DateTime? _lastTimestamp;

  GpsKalmanFilter({this.processNoiseSpeed = 3.0});

  bool get isInitialized => _east != null && _north != null;

  void reset() {
    _refLat = null;
    _refLng = null;
    _east = null;
    _north = null;
    _lastTimestamp = null;
  }

  /// Zeroes velocity on both axes without discarding the current position state.
  void resetVelocity() {
    _east?.vel = 0.0;
    _north?.vel = 0.0;
  }

  void setState(double lat, double lng, double accuracy, DateTime timestamp) {
    final acc = accuracy > 0 ? accuracy : 5.0;
    _refLat = lat;
    _refLng = lng;
    _mPerDegLng = _mPerDegLat * cos(lat * pi / 180).abs().clamp(0.01, 1.0);
    _east = _Axis(0, acc * acc);
    _north = _Axis(0, acc * acc);
    _lastTimestamp = timestamp;
  }

  FilteredCoordinate process({
    required double rawLat,
    required double rawLng,
    required double accuracy,
    required DateTime timestamp,
    double speed = 0.0,
    double? heading,
    bool isTurnActive = false,
  }) {
    final acc = accuracy > 0 ? accuracy : 5.0;

    if (!isInitialized || _lastTimestamp == null) {
      setState(rawLat, rawLng, acc, timestamp);
      return FilteredCoordinate(latitude: rawLat, longitude: rawLng, estimatedAccuracy: acc);
    }

    final dt = timestamp.difference(_lastTimestamp!).inMilliseconds / 1000.0;
    if (dt > _maxPredictSeconds) {
      // Long gap (signal lost, service paused): start fresh at this fix.
      setState(rawLat, rawLng, acc, timestamp);
      return FilteredCoordinate(latitude: rawLat, longitude: rawLng, estimatedAccuracy: acc);
    }
    _lastTimestamp = timestamp;

    final zx = (rawLng - _refLng!) * _mPerDegLng;
    final zy = (rawLat - _refLat!) * _mPerDegLat;
    final east = _east!;
    final north = _north!;

    // Acceleration noise: low when standing (kills drift), higher in turns
    // and at speed so the filter follows real manoeuvres without lag.
    final double q;
    final moving = speed > 0.4;
    if (isTurnActive) {
      q = 9.0;
    } else if (speed > 10.0) {
      q = max(processNoiseSpeed, 4.0);
    } else if (moving) {
      q = max(processNoiseSpeed * 0.5, 1.5);
    } else {
      q = 0.05;
    }

    if (dt > 0) {
      east.predict(dt, q);
      north.predict(dt, q);
    }
    if (!moving) {
      // Standing still: bleed off velocity so the point does not creep.
      east.vel *= 0.3;
      north.vel *= 0.3;
    }

    final r = acc * acc;
    east.updatePosition(zx, r);
    north.updatePosition(zy, r);

    // Doppler speed + heading are far more precise than position deltas.
    final h = heading;
    if (speed > 1.0 && h != null && h.isFinite && h >= 0 && h <= 360) {
      final rad = h * pi / 180;
      const rv = 1.0; // (1 m/s)²
      east.updateVelocity(speed * sin(rad), rv);
      north.updateVelocity(speed * cos(rad), rv);
    }

    final lat = _refLat! + north.pos / _mPerDegLat;
    final lng = _refLng! + east.pos / _mPerDegLng;
    final estAcc = sqrt((east.p00 + north.p00) / 2);

    return FilteredCoordinate(
      latitude: lat,
      longitude: lng,
      estimatedAccuracy: estAcc.isFinite ? estAcc.clamp(0.5, 50.0) : acc,
    );
  }
}
