import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_session.dart';
import 'package:geotrack/features/navigation/domain/services/navigation_calculator.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';

void main() {
  group('PHASE 8 — Bearing, Distance & Direction Calculations', () {
    test('Test A: Geodesic Bearing calculation for cardinal pairs', () {
      const origin = LatLng(0.0, 0.0);

      // Due North: (0, 0) -> (1, 0)
      final bearingNorth = NavigationCalculator.calculateBearing(origin, const LatLng(1.0, 0.0));
      expect(bearingNorth, closeTo(0.0, 0.1));

      // Due East: (0, 0) -> (0, 1)
      final bearingEast = NavigationCalculator.calculateBearing(origin, const LatLng(0.0, 1.0));
      expect(bearingEast, closeTo(90.0, 0.1));

      // Due South: (0, 0) -> (-1, 0)
      final bearingSouth = NavigationCalculator.calculateBearing(origin, const LatLng(-1.0, 0.0));
      expect(bearingSouth, closeTo(180.0, 0.1));

      // Due West: (0, 0) -> (0, -1)
      final bearingWest = NavigationCalculator.calculateBearing(origin, const LatLng(0.0, -1.0));
      expect(bearingWest, closeTo(270.0, 0.1));

      // North-East: (0, 0) -> (1, 1)
      final bearingNE = NavigationCalculator.calculateBearing(origin, const LatLng(1.0, 1.0));
      expect(bearingNE, closeTo(45.0, 1.0));
    });

    test('Test B: Geodesic Distance consistency with GisCalculator', () {
      const p1 = LatLng(3.5951, 98.6722);
      const p2 = LatLng(3.5980, 98.6750);

      final dist = NavigationCalculator.calculateDistance(p1, p2);
      expect(dist, greaterThan(400.0));
      expect(dist, lessThan(600.0));
    });

    test('Test C: Direction classification (8-point cardinal conversions)', () {
      expect(NavigationCalculator.bearingToCardinal8(0.0), 'N');
      expect(NavigationCalculator.bearingToCardinal8(15.0), 'N');
      expect(NavigationCalculator.bearingToCardinal8(45.0), 'NE');
      expect(NavigationCalculator.bearingToCardinal8(90.0), 'E');
      expect(NavigationCalculator.bearingToCardinal8(135.0), 'SE');
      expect(NavigationCalculator.bearingToCardinal8(180.0), 'S');
      expect(NavigationCalculator.bearingToCardinal8(225.0), 'SW');
      expect(NavigationCalculator.bearingToCardinal8(270.0), 'W');
      expect(NavigationCalculator.bearingToCardinal8(315.0), 'NW');
      expect(NavigationCalculator.bearingToCardinal8(355.0), 'N');
    });

    test('Test I: Relative navigation arrow angle calculation', () {
      // Current Heading = 120°, Target Bearing = 180° -> Relative Arrow = +60°
      final rel1 = NavigationCalculator.calculateRelativeAngle(180.0, 120.0);
      expect(rel1, closeTo(60.0, 0.01));

      // Heading = 350°, Target Bearing = 10° -> Relative Arrow = +20°
      final rel2 = NavigationCalculator.calculateRelativeAngle(10.0, 350.0);
      expect(rel2, closeTo(20.0, 0.01));

      // Heading = 90°, Target Bearing = 0° -> Relative Arrow = 270° (Turn left 90°)
      final rel3 = NavigationCalculator.calculateRelativeAngle(0.0, 90.0);
      expect(rel3, closeTo(270.0, 0.01));
    });

    test('Test J: ETA calculation for moving and stationary speeds', () {
      // 1000m at 2.0 m/s (7.2 km/h) -> 500 seconds (8 min 20 sec)
      final etaMoving = NavigationCalculator.calculateEta(1000.0, 2.0);
      expect(etaMoving, isNotNull);
      expect(etaMoving!.inSeconds, 500);
      expect(NavigationCalculator.formatEta(etaMoving), '8 min');

      // Stationary / low speed (< 0.5 m/s) -> ETA is null / '--'
      final etaStationary = NavigationCalculator.calculateEta(1000.0, 0.2);
      expect(etaStationary, isNull);
      expect(NavigationCalculator.formatEta(etaStationary), '--');
    });
  });

  group('PHASE 8 — Arrival Detection & Navigation State Transitions', () {
    test('Test D: Arrival state triggered when distance <= arrivalRadius', () {
      const current = LatLng(3.59510, 98.67220);
      // Target very close (~5m away)
      const targetNear = LatLng(3.59514, 98.67220);

      final target = NavigationTarget.fromCoordinate(targetNear, title: 'Control Point A');
      final session = NavigationSession.start(
        target: target,
        initialPosition: current,
        arrivalRadiusMeters: 10.0,
      );

      expect(session.distanceMeters, lessThanOrEqualTo(10.0));
      expect(session.status, NavigationStatus.arrived);
      expect(session.isArrived, isTrue);
    });

    test('Test E: Navigating state when distance > arrivalRadius', () {
      const current = LatLng(3.5951, 98.6722);
      // Target 500m away
      const targetFar = LatLng(3.5990, 98.6750);

      final target = NavigationTarget.fromCoordinate(targetFar, title: 'Boundary Post 14');
      final session = NavigationSession.start(
        target: target,
        initialPosition: current,
        arrivalRadiusMeters: 10.0,
      );

      expect(session.distanceMeters, greaterThan(10.0));
      expect(session.status, NavigationStatus.navigating);
      expect(session.isArrived, isFalse);
      expect(session.isActive, isTrue);
    });

    test('Test D & E Update: Transition from Navigating to Arrived on location update', () {
      const startPos = LatLng(3.5900, 98.6700);
      const targetPos = LatLng(3.6000, 98.6700);

      final target = NavigationTarget.fromCoordinate(targetPos, title: 'Checkpoint 1');
      var session = NavigationSession.start(
        target: target,
        initialPosition: startPos,
        arrivalRadiusMeters: 10.0,
      );

      expect(session.status, NavigationStatus.navigating);

      // User moves close to target (~3m away)
      final arrivedPos = LatLng(3.59998, 98.6700);
      session = session.updateLocation(
        newPosition: arrivedPos,
        speedMps: 1.4,
        headingOrCourse: 0.0,
      );

      expect(session.status, NavigationStatus.arrived);
      expect(session.isArrived, isTrue);
    });
  });

  group('PHASE 8 — Target Model Sources (Waypoint, FieldMarking, Coordinate)', () {
    test('Test F: Navigation from Waypoint model', () {
      final wp = Waypoint(
        id: 42,
        name: 'Hilltop Benchmark',
        category: 'Survey',
        latitude: 3.6120,
        longitude: 98.6810,
        altitude: 125.0,
        createdAt: DateTime.now(),
      );

      final target = NavigationTarget.fromWaypoint(wp);
      expect(target.id, 'wp_42');
      expect(target.title, 'Hilltop Benchmark');
      expect(target.sourceType, NavigationTargetType.waypoint);
      expect(target.sourceId, 42);
      expect(target.latitude, 3.6120);
      expect(target.longitude, 98.6810);
      expect(target.altitude, 125.0);
    });

    test('Test G: Navigation from FieldMarking model', () {
      final fm = FieldMarking(
        id: 77,
        trackId: 5,
        title: 'Broken Culvert #3',
        category: 'Infrastructure',
        note: 'Requires immediate drainage repair',
        latitude: 3.5925,
        longitude: 98.6735,
        altitude: 45.0,
        createdAt: DateTime.now(),
      );

      final target = NavigationTarget.fromFieldMarking(fm);
      expect(target.id, 'fm_77');
      expect(target.title, 'Broken Culvert #3');
      expect(target.sourceType, NavigationTargetType.fieldMarking);
      expect(target.sourceId, 77);
      expect(target.latitude, 3.5925);
      expect(target.longitude, 98.6735);
      expect(target.description, 'Requires immediate drainage repair');
    });

    test('Test H: Direct Coordinate Navigation Target', () {
      const coord = LatLng(-6.1754, 106.8272);
      final target = NavigationTarget.fromCoordinate(coord, title: 'Monas Monument');

      expect(target.latitude, -6.1754);
      expect(target.longitude, 106.8272);
      expect(target.sourceType, NavigationTargetType.coordinate);
      expect(target.title, 'Monas Monument');
    });
  });
}
