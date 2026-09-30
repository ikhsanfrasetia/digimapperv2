import 'dart:async';
import 'package:geolocator/geolocator.dart';

enum GPSAccuracyMode {
  high,    // For tracking
  medium,  // For map browsing
  low      // For battery saving
}

class GPSService {
  StreamSubscription<Position>? _positionSubscription;
  final _positionController = StreamController<Position>.broadcast();

  Stream<Position> get positionStream => _positionController.stream;

  Future<bool> handlePermission() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return false;

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return false;
    }

    if (permission == LocationPermission.deniedForever) return false;

    return true;
  }

  LocationSettings getAdaptiveSettings(double speed) {
    int interval;
    int distanceFilter;

    if (speed > 5) {
      interval = 1;
      distanceFilter = 5;
    } else if (speed > 1) {
      interval = 3;
      distanceFilter = 10;
    } else if (speed > 0.1) {
      interval = 10;
      distanceFilter = 20;
    } else {
      interval = 30;
      distanceFilter = 50;
    }

    return AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilter,
      intervalDuration: Duration(seconds: interval),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationText: "GeoTrack is optimized for battery",
        notificationTitle: "Adaptive GPS Active",
        enableWakeLock: true,
      ),
    );
  }

  Future<void> startTracking() async {
    await stopTracking();

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: getAdaptiveSettings(0),
    ).listen((Position position) {
      _positionController.add(position);
    });
  }

  Future<void> stopTracking() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  Future<Position?> getCurrentLocation() async {
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }

  void dispose() {
    stopTracking();
    _positionController.close();
  }
}
