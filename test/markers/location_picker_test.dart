import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/services/gis_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocationPicker Provider & Lifecycle Tests', () {
    test('Initial state is inactive with no selected point', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = container.read(locationPickerProvider);
      expect(state.isActive, isFalse);
      expect(state.selectedPoint, isNull);
    });

    test('startPicking activates location picker mode', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(locationPickerProvider.notifier).startPicking();

      final state = container.read(locationPickerProvider);
      expect(state.isActive, isTrue);
      expect(state.selectedPoint, isNull);
    });

    test('setPoint updates the selected LatLng coordinate', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(locationPickerProvider.notifier).startPicking();
      container.read(locationPickerProvider.notifier).setPoint(const LatLng(3.5951, 98.6722));

      final state = container.read(locationPickerProvider);
      expect(state.isActive, isTrue);
      expect(state.selectedPoint?.latitude, 3.5951);
      expect(state.selectedPoint?.longitude, 98.6722);

      // Tap another point to move preview marker
      container.read(locationPickerProvider.notifier).setPoint(const LatLng(3.6000, 98.7000));
      final updatedState = container.read(locationPickerProvider);
      expect(updatedState.selectedPoint?.latitude, 3.6000);
      expect(updatedState.selectedPoint?.longitude, 98.7000);
    });

    test('cancel resets the picker state', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(locationPickerProvider.notifier).startPicking();
      container.read(locationPickerProvider.notifier).setPoint(const LatLng(3.5951, 98.6722));
      container.read(locationPickerProvider.notifier).cancel();

      final state = container.read(locationPickerProvider);
      expect(state.isActive, isFalse);
      expect(state.selectedPoint, isNull);
    });

    test('confirm closes picker mode and clears temporary point', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(locationPickerProvider.notifier).startPicking();
      container.read(locationPickerProvider.notifier).setPoint(const LatLng(3.5951, 98.6722));
      container.read(locationPickerProvider.notifier).confirm();

      final state = container.read(locationPickerProvider);
      expect(state.isActive, isFalse);
      expect(state.selectedPoint, isNull);
    });
  });

  group('Waypoint Model & GIS Export Compatibility Tests', () {
    test('Waypoint model serializes and maps to PointGisFeature correctly', () {
      final now = DateTime.now();
      final wp = Waypoint(
        id: 101,
        projectId: '00000000-0000-0000-0000-000000000001',
        name: 'Pohon Induk 01',
        category: 'Tree',
        description: 'Blok A Pohon Utama',
        latitude: 3.595123,
        longitude: 98.672245,
        altitude: 45.2,
        accuracy: 1.5,
        createdAt: now,
      );

      expect(wp.isValidCoordinate, isTrue);

      final gisFeat = PointGisFeature.fromWaypoint(wp);
      expect(gisFeat.geometryType, GisGeometryType.point);
      expect(gisFeat.name, 'Pohon Induk 01');
      expect(gisFeat.latitude, 3.595123);
      expect(gisFeat.longitude, 98.672245);
      expect(gisFeat.altitude, 45.2);
      expect(gisFeat.accuracy, 1.5);
    });

    test('GisExportService.buildGeoJson generates valid RFC 7946 Point feature for Waypoint', () {
      final wp = Waypoint(
        id: 1,
        name: 'Pos Pantau 1',
        category: 'Camp',
        latitude: 3.5500,
        longitude: 98.6500,
        createdAt: DateTime.now(),
      );

      final geoJson = GisExportService.buildGeoJson(waypoints: [wp]);
      expect(geoJson, contains('FeatureCollection'));
      expect(geoJson, contains('Point'));
      expect(geoJson, contains('Pos Pantau 1'));
      expect(geoJson, contains('98.65'));
      expect(geoJson, contains('3.55'));
    });

    test('GisExportService.buildCsv generates valid CSV record for Waypoint', () {
      final wp = Waypoint(
        id: 2,
        name: 'Patok Batas Timur',
        category: 'Border',
        description: 'Batas Kebun',
        latitude: 3.512345,
        longitude: 98.612345,
        createdAt: DateTime.now(),
      );

      final csv = GisExportService.buildCsv(waypoints: [wp]);
      expect(csv, contains('Patok Batas Timur'));
      expect(csv, contains('Border'));
      expect(csv, contains('3.512345'));
      expect(csv, contains('98.612345'));
    });
  });
}
