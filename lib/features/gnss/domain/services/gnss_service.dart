import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/gnss_status_data.dart';

class GnssService {
  static const EventChannel _eventChannel = EventChannel('com.ichsan.geotrack/gnss_status');
  static Stream<GnssStatusData>? _gnssStream;

  static Stream<GnssStatusData> get gnssStatusStream {
    if (_gnssStream != null) return _gnssStream!;

    if (!Platform.isAndroid) {
      // Return empty/idle stream on non-Android platforms without crashing
      _gnssStream = Stream.value(GnssStatusData.empty()).asBroadcastStream();
      return _gnssStream!;
    }

    _gnssStream = _eventChannel
        .receiveBroadcastStream()
        .map((dynamic event) {
          if (event is Map) {
            return GnssStatusData.fromPlatformMap(event);
          }
          return GnssStatusData.empty();
        })
        .handleError((error) {
          debugPrint('[GNSS SERVICE] Platform stream error: $error');
          return GnssStatusData.empty();
        })
        .asBroadcastStream();

    return _gnssStream!;
  }
}
