/// Position fix abstraction for GNSS / RTK sources.
///
/// All tree mapping services consume [PositionFix] regardless of whether
/// the underlying source is standard GNSS or RTK.

enum PositionSource { gnss, rtk }

enum FixQuality { none, gps, floatRtk, fixedRtk }

class PositionFix {
  final double latitude;
  final double longitude;
  final double? altitude;
  final double accuracy; // meters
  final double? heading; // degrees 0-360
  final double? speed; // m/s
  final DateTime timestamp;
  final PositionSource source;
  final FixQuality fixQuality;

  const PositionFix({
    required this.latitude,
    required this.longitude,
    this.altitude,
    required this.accuracy,
    this.heading,
    this.speed,
    required this.timestamp,
    this.source = PositionSource.gnss,
    this.fixQuality = FixQuality.gps,
  });

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90.0 &&
      longitude.abs() <= 180.0 &&
      accuracy < 100.0;

  String get sourceLabel => source == PositionSource.rtk ? 'RTK' : 'GNSS';

  String get fixQualityLabel {
    switch (fixQuality) {
      case FixQuality.none:
        return 'NONE';
      case FixQuality.gps:
        return 'GPS';
      case FixQuality.floatRtk:
        return 'FLOAT';
      case FixQuality.fixedRtk:
        return 'FIXED';
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'heading': heading,
      'speed': speed,
      'timestamp': timestamp.toIso8601String(),
      'source': source.name,
      'fixQuality': fixQuality.name,
    };
  }

  factory PositionFix.fromMap(Map<String, dynamic> map) {
    return PositionFix(
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num).toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      timestamp: DateTime.parse(map['timestamp'] as String),
      source: PositionSource.values.firstWhere(
        (e) => e.name == map['source'],
        orElse: () => PositionSource.gnss,
      ),
      fixQuality: FixQuality.values.firstWhere(
        (e) => e.name == map['fixQuality'],
        orElse: () => FixQuality.gps,
      ),
    );
  }

  @override
  String toString() =>
      'PositionFix($latitude, $longitude, acc=${accuracy.toStringAsFixed(1)}m, $sourceLabel/$fixQualityLabel)';
}
