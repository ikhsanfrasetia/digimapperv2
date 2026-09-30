import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_compass/flutter_compass.dart';
import '../models/position_fix.dart';

/// Provides [PositionFix] from available position sources (GNSS or future RTK).
///
/// Tree mapping services consume this provider exclusively, never geolocator directly.
class PositionFixProvider {
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<CompassEvent>? _compassSub;

  PositionFix? _lastFix;
  double? _compassHeading;

  final StreamController<PositionFix> _fixController =
      StreamController<PositionFix>.broadcast();

  Stream<PositionFix> get fixStream => _fixController.stream;
  PositionFix? get lastFix => _lastFix;

  Future<void> start() async {
    // Start compass for heading
    _compassSub = FlutterCompass.events?.listen((event) {
      _compassHeading = event.heading;
    });

    // Start GNSS position stream
    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 0,
    );

    _positionSub = Geolocator.getPositionStream(locationSettings: locationSettings)
        .listen(
      (position) {
        final fix = PositionFix(
          latitude: position.latitude,
          longitude: position.longitude,
          altitude: position.altitude,
          accuracy: position.accuracy,
          heading: _compassHeading ?? position.heading,
          speed: position.speed,
          timestamp: position.timestamp,
          source: PositionSource.gnss,
          fixQuality: _inferFixQuality(position.accuracy),
        );

        _lastFix = fix;
        _fixController.add(fix);
      },
      onError: (e) {
        debugPrint('[PositionFixProvider] GNSS stream error: $e');
      },
    );
  }

  FixQuality _inferFixQuality(double accuracy) {
    if (accuracy <= 0.0) return FixQuality.none;
    if (accuracy <= 0.02) return FixQuality.fixedRtk; // cm-level → RTK fixed
    if (accuracy <= 0.5) return FixQuality.floatRtk; // sub-meter → RTK float
    return FixQuality.gps; // standard GNSS
  }

  void stop() {
    _positionSub?.cancel();
    _positionSub = null;
    _compassSub?.cancel();
    _compassSub = null;
  }

  void dispose() {
    stop();
    _fixController.close();
  }
}
