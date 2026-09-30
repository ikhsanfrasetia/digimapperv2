import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/map_orientation_mode.dart';

final mapOrientationModeProvider = StateProvider<MapOrientationMode>(
  (ref) => MapOrientationMode.northUp,
);

final mapRotationDegreesProvider = StateProvider<double>(
  (ref) => 0.0,
);

final isFollowingUserProvider = StateProvider<bool>(
  (ref) => true,
);

/// Stream provider for smoothed device magnetic heading
final deviceCompassHeadingProvider = StreamProvider<double>((ref) async* {
  double lastHeading = 0.0;
  const double alpha = 0.25; // smoothing factor
  const double deadband = 1.5; // minimum degree change threshold

  try {
    final compassEvents = FlutterCompass.events;
    if (compassEvents != null) {
      await for (final event in compassEvents) {
        final heading = event.heading;
        if (heading != null && !heading.isNaN) {
          // Normalize to [0, 360)
          final norm = (heading % 360.0 + 360.0) % 360.0;
          
          // Compute shortest angular delta
          final delta = ((norm - lastHeading + 540.0) % 360.0) - 180.0;
          if (delta.abs() >= deadband) {
            lastHeading = (lastHeading + (alpha * delta) + 360.0) % 360.0;
            yield lastHeading;
          }
        }
      }
    }
  } catch (_) {
    // If hardware magnetometer is unavailable on device/simulator
    yield 0.0;
  }
});

class MapOrientationHelper {
  /// Computes target camera rotation angle based on mode, GPS heading, and compass
  static double computeTargetRotation({
    required MapOrientationMode mode,
    required double currentMapRotation,
    double? gpsCourse,
    double? gpsSpeed,
    double? deviceHeading,
  }) {
    switch (mode) {
      case MapOrientationMode.northUp:
      case MapOrientationMode.follow:
        return 0.0;

      case MapOrientationMode.courseUp:
        // Only rotate by course if user is moving with valid speed (> 0.6 m/s)
        if (gpsSpeed != null && gpsSpeed > 0.6 && gpsCourse != null && !gpsCourse.isNaN) {
          return (gpsCourse % 360.0);
        }
        // When stationary, keep existing rotation to avoid jitter
        return currentMapRotation;

      case MapOrientationMode.compass:
        if (deviceHeading != null && !deviceHeading.isNaN) {
          return (deviceHeading % 360.0);
        }
        return currentMapRotation;

      case MapOrientationMode.freeRotate:
        return currentMapRotation;
    }
  }
}
