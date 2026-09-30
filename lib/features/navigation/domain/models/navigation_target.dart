import 'package:latlong2/latlong.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../tracking/domain/models/track.dart';

enum NavigationTargetType {
  waypoint,
  fieldMarking,
  coordinate,
  trackPoint,
  line,
  area;

  String get label {
    switch (this) {
      case NavigationTargetType.waypoint:
        return 'Waypoint';
      case NavigationTargetType.fieldMarking:
        return 'Field Marking';
      case NavigationTargetType.coordinate:
        return 'Target Coordinate';
      case NavigationTargetType.trackPoint:
        return 'Track Point';
      case NavigationTargetType.line:
        return 'Line';
      case NavigationTargetType.area:
        return 'Area';
    }
  }
}

class NavigationTarget {
  final String id;
  final String title;
  final double latitude;
  final double longitude;
  final double? altitude;
  final NavigationTargetType sourceType;
  final dynamic sourceId;
  final String? description;

  const NavigationTarget({
    required this.id,
    required this.title,
    required this.latitude,
    required this.longitude,
    this.altitude,
    required this.sourceType,
    this.sourceId,
    this.description,
  });

  LatLng get latLng => LatLng(latitude, longitude);

  factory NavigationTarget.fromWaypoint(Waypoint waypoint) {
    return NavigationTarget(
      id: 'wp_${waypoint.id ?? waypoint.name}',
      title: waypoint.name,
      latitude: waypoint.latitude,
      longitude: waypoint.longitude,
      altitude: waypoint.altitude,
      sourceType: NavigationTargetType.waypoint,
      sourceId: waypoint.id,
      description: waypoint.description,
    );
  }

  factory NavigationTarget.fromFieldMarking(FieldMarking marking) {
    return NavigationTarget(
      id: 'fm_${marking.id ?? marking.title}',
      title: marking.title,
      latitude: marking.latitude,
      longitude: marking.longitude,
      altitude: marking.altitude,
      sourceType: NavigationTargetType.fieldMarking,
      sourceId: marking.id,
      description: marking.note,
    );
  }

  factory NavigationTarget.fromCoordinate(
    LatLng point, {
    String? title,
    double? altitude,
    String? description,
  }) {
    return NavigationTarget(
      id: 'coord_${point.latitude.toStringAsFixed(5)}_${point.longitude.toStringAsFixed(5)}',
      title: title ?? 'Target (${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)})',
      latitude: point.latitude,
      longitude: point.longitude,
      altitude: altitude,
      sourceType: NavigationTargetType.coordinate,
      description: description,
    );
  }

  factory NavigationTarget.fromTrackPoint(
    TrackPoint point, {
    int? trackId,
    int? pointIndex,
    String? trackName,
  }) {
    return NavigationTarget(
      id: 'tp_${trackId ?? 0}_${pointIndex ?? 0}',
      title: trackName != null ? '$trackName (Point #${pointIndex ?? 1})' : 'Track Point #${pointIndex ?? 1}',
      latitude: point.latitude,
      longitude: point.longitude,
      altitude: point.altitude,
      sourceType: NavigationTargetType.trackPoint,
      sourceId: point.id,
    );
  }
}
