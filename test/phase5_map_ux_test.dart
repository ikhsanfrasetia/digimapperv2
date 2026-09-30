import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/map/domain/models/map_orientation_mode.dart';
import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/map/domain/providers/map_orientation_provider.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';

void main() {
  group('PHASE 5 — Map Orientation Modes & Calculations', () {
    test('MapOrientationMode enum provides correct labels and descriptions', () {
      expect(MapOrientationMode.northUp.label, 'North Up');
      expect(MapOrientationMode.follow.label, 'Follow Me');
      expect(MapOrientationMode.courseUp.label, 'Course Up');
      expect(MapOrientationMode.compass.label, 'Compass');
      expect(MapOrientationMode.freeRotate.label, 'Free Rotate');

      expect(MapOrientationMode.northUp.description, contains('0°'));
      expect(MapOrientationMode.courseUp.description, contains('Course'));
    });

    test('Test A & B — North Up and Follow modes lock rotation to 0 degrees', () {
      final rotNorth = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.northUp,
        currentMapRotation: 45.0,
        gpsCourse: 120.0,
        gpsSpeed: 5.0,
      );
      expect(rotNorth, 0.0);

      final rotFollow = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.follow,
        currentMapRotation: 60.0,
        gpsCourse: 180.0,
        gpsSpeed: 3.0,
      );
      expect(rotFollow, 0.0);
    });

    test('Test D — Course Up follows movement heading when moving fast enough', () {
      final rotCourseMoving = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.courseUp,
        currentMapRotation: 0.0,
        gpsCourse: 135.0,
        gpsSpeed: 2.5, // 2.5 m/s > 0.6 threshold
      );
      expect(rotCourseMoving, 135.0);
    });

    test('Test F — Course Up holds current rotation when stationary (< 0.6 m/s)', () {
      final rotCourseStationary = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.courseUp,
        currentMapRotation: 135.0,
        gpsCourse: 270.0,
        gpsSpeed: 0.2, // Below threshold: stationary
      );
      // Keeps previous rotation, does not spin wildly
      expect(rotCourseStationary, 135.0);
    });

    test('Test E — Compass mode follows device magnetic heading', () {
      final rotCompass = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.compass,
        currentMapRotation: 0.0,
        deviceHeading: 245.5,
      );
      expect(rotCompass, 245.5);
    });

    test('Free Rotate preserves manual map rotation', () {
      final rotFree = MapOrientationHelper.computeTargetRotation(
        mode: MapOrientationMode.freeRotate,
        currentMapRotation: 72.0,
        gpsCourse: 180.0,
        deviceHeading: 90.0,
      );
      expect(rotFree, 72.0);
    });
  });

  group('PHASE 5 — Layer Manager Architecture & State Transitions', () {
    test('Default layer state shows primary GIS layers', () {
      const state = MapLayerState();
      expect(state.showBaseMap, isTrue);
      expect(state.showCurrentPosition, isTrue);
      expect(state.showAccuracyCircle, isTrue);
      expect(state.showHeadingCone, isTrue);
      expect(state.showActiveTrack, isTrue);
      expect(state.showWaypoints, isTrue);
      expect(state.showFieldMarkings, isTrue);
      expect(state.showGeoPhotosBadge, isTrue);
      expect(state.showImportedVectors, isTrue);
      expect(state.showContour, isFalse);
      expect(state.showHillshade, isFalse);
    });

    test('Test G — LayerManagerNotifier toggles individual layers safely', () {
      final notifier = LayerManagerNotifier();
      expect(notifier.state.showBaseMap, isTrue);

      // Toggle Base Map
      notifier.toggleBaseMap();
      expect(notifier.state.showBaseMap, isFalse);

      // Toggle Accuracy Circle
      notifier.toggleAccuracyCircle();
      expect(notifier.state.showAccuracyCircle, isFalse);

      // Toggle Waypoints
      notifier.toggleWaypoints();
      expect(notifier.state.showWaypoints, isFalse);

      // Adjust Base Map Opacity with clamping
      notifier.setBaseMapOpacity(0.65);
      expect(notifier.state.baseMapOpacity, 0.65);

      notifier.setBaseMapOpacity(1.5); // should clamp to 1.0
      expect(notifier.state.baseMapOpacity, 1.0);

      // Reset Defaults
      notifier.resetDefaults();
      expect(notifier.state.showBaseMap, isTrue);
      expect(notifier.state.showAccuracyCircle, isTrue);
      expect(notifier.state.showWaypoints, isTrue);
    });
  });
}
