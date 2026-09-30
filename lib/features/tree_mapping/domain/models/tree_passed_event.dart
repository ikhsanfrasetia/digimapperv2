import 'tree_side_classification.dart';

/// Event dispatched when an active tree target is confirmed, enters NEAR, and is PASSED.
class TreePassedEvent {
  final String treeId;
  final String trackId;
  final TreeSide side;
  final double latitude;
  final double longitude;
  final double accuracy;
  final DateTime timestamp;
  final double estimatedDistance;
  final double estimatedBearing;
  final double confidence;
  final String detectionClass;
  final String positionSource;
  final String fixQuality;
  final double deviceLatitude;
  final double deviceLongitude;
  final double? deviceHeading;

  const TreePassedEvent({
    required this.treeId,
    required this.trackId,
    required this.side,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
    required this.estimatedDistance,
    required this.estimatedBearing,
    required this.confidence,
    this.detectionClass = 'palm_base',
    this.positionSource = 'GNSS',
    this.fixQuality = 'GPS',
    required this.deviceLatitude,
    required this.deviceLongitude,
    this.deviceHeading,
  });
}
