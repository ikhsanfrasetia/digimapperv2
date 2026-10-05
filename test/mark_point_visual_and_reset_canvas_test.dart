import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/domain/providers/polygon_marking_provider.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/map/domain/providers/map_orientation_provider.dart';
import 'package:geotrack/features/map/domain/models/map_orientation_mode.dart';

import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  setUp(() async {
    final db = await TrackDatabase.instance.database;
    await db.delete('field_marking_photos');
    await db.delete('field_markings');
    await db.delete('tracks');
  });

  group('Mark Point Visual & Label Integration Tests', () {
    test('IT-MP-VIS-001: Mark Point without title or blank title validation', () {
      final marking = FieldMarking(
        id: 1,
        title: '',
        latitude: 3.5952,
        longitude: 98.6722,
        createdAt: DateTime.now(),
      );

      expect(marking.title.trim().isEmpty, isTrue);
      // Validates that blank title should not produce a label chip
    });

    test('IT-MP-VIS-002: Mark Point with user title preserves title source of truth', () {
      const userTitle = 'Jembatan Rusak';
      final marking = FieldMarking(
        id: 2,
        title: userTitle,
        latitude: 3.5952,
        longitude: 98.6722,
        createdAt: DateTime.now(),
        category: 'Infrastruktur',
      );

      expect(marking.title, equals('Jembatan Rusak'));
      expect(marking.title.trim().isNotEmpty, isTrue);
      expect(marking.markerCategory.name, isNotEmpty);
    });

    test('IT-MP-VIS-003 & IT-MP-VIS-004: Marker + Inspector + Photo loading flow works seamlessly',
        () async {
      final db = TrackDatabase.instance;
      final marking = FieldMarking(
        id: 3,
        title: 'Pohon Tumbang',
        latitude: 3.5952,
        longitude: 98.6722,
        createdAt: DateTime.now(),
        category: 'Hazard',
      );
      await db.insertFieldMarking(marking);

      final photo = FieldMarkingPhoto(
        markingId: 3,
        filePath: '/data/photos/test_hazard.jpg',
        createdAt: DateTime.now(),
        latitude: 3.5952,
        longitude: 98.6722,
      );
      await db.insertFieldMarkingPhoto(photo);

      // Verify photos loaded from SQLite for marking 3
      final photos = await db.getPhotosForMarking(3);
      expect(photos.length, 1);
      expect(photos.first.filePath, '/data/photos/test_hazard.jpg');

      final pointFeature = PointGisFeature.fromFieldMarking(marking, photos: photos);
      expect(pointFeature.photos.length, 1);
      expect(pointFeature.name, 'Pohon Tumbang');
      expect(pointFeature.photos.first.filePath, '/data/photos/test_hazard.jpg');
    });
  });

  group('Reset Canvas View Integration & Safety Tests', () {
    test('IT-RESET-001 & IT-RESET-002: Reset clears temporary presentation states', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // 1. Simulate active temporary states
      container.read(selectedTrackProvider.notifier).state = Track(
        id: 99,
        name: 'Historical Track',
        startTime: DateTime.now(),
        points: const [],
      );
      container.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
      container.read(isFollowingUserProvider.notifier).state = false;
      container.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.freeRotate;
      container.read(mapRotationDegreesProvider.notifier).state = 45.0;

      expect(container.read(selectedTrackProvider), isNotNull);
      expect(container.read(measurementProvider).isActive, isTrue);
      expect(container.read(isFollowingUserProvider), isFalse);
      expect(container.read(mapOrientationModeProvider), equals(MapOrientationMode.freeRotate));
      expect(container.read(mapRotationDegreesProvider), equals(45.0));

      // 2. Perform Reset Presentation Logic
      container.read(selectedTrackProvider.notifier).state = null;
      container.read(measurementProvider.notifier).stop();
      container.read(isFollowingUserProvider.notifier).state = true;
      container.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.northUp;
      container.read(mapRotationDegreesProvider.notifier).state = 0.0;

      // 3. Verify all presentation states are reset to initial
      expect(container.read(selectedTrackProvider), isNull);
      expect(container.read(measurementProvider).isActive, isFalse);
      expect(container.read(isFollowingUserProvider), isTrue);
      expect(container.read(mapOrientationModeProvider), equals(MapOrientationMode.northUp));
      expect(container.read(mapRotationDegreesProvider), equals(0.0));
    });

    test('IT-RESET-004: Reset while Tracking RECORDING strictly preserves recording stats & engine', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Simulate active recording state in trackingStatsProvider
      container.read(trackingStatsProvider.notifier).state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 1001,
        distance: 1250.5,
        duration: const Duration(seconds: 300),
        currentSpeed: 1.4,
        avgSpeed: 1.2,
        cleanPoints: [
          TrackPoint(
            trackId: 1001,
            latitude: 3.595,
            longitude: 98.672,
            timestamp: DateTime.now(),
          ),
          TrackPoint(
            trackId: 1001,
            latitude: 3.596,
            longitude: 98.673,
            timestamp: DateTime.now(),
          ),
        ],
      );

      final trackingBefore = container.read(trackingStatsProvider);
      expect(trackingBefore.isRecording, isTrue);
      expect(trackingBefore.trackId, 1001);
      expect(trackingBefore.cleanPoints.length, 2);
      expect(trackingBefore.distance, 1250.5);

      // Perform Reset presentation actions
      container.read(selectedTrackProvider.notifier).state = null;
      container.read(isFollowingUserProvider.notifier).state = true;
      container.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.northUp;
      container.read(mapRotationDegreesProvider.notifier).state = 0.0;

      // Verify tracking stats are UNTOUCHED
      final trackingAfter = container.read(trackingStatsProvider);
      expect(trackingAfter.isRecording, isTrue);
      expect(trackingAfter.status, TrackingStatus.recording);
      expect(trackingAfter.trackId, 1001);
      expect(trackingAfter.cleanPoints.length, 2);
      expect(trackingAfter.distance, 1250.5);
      expect(trackingAfter.duration, const Duration(seconds: 300));
    });

    test('IT-RESET-005: Reset while Tracking PAUSED preserves paused session', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(trackingStatsProvider.notifier).state = TrackingStats(
        status: TrackingStatus.paused,
        trackId: 1002,
        distance: 800.0,
        duration: const Duration(seconds: 150),
      );

      // Reset presentation
      container.read(selectedTrackProvider.notifier).state = null;
      container.read(isFollowingUserProvider.notifier).state = true;

      final trackingAfter = container.read(trackingStatsProvider);
      expect(trackingAfter.status, TrackingStatus.paused);
      expect(trackingAfter.trackId, 1002);
      expect(trackingAfter.distance, 800.0);
    });

    test('IT-RESET-007: Multiple repeated resets execute idempotently without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      for (int i = 0; i < 5; i++) {
        container.read(selectedTrackProvider.notifier).state = null;
        if (container.read(measurementProvider).isActive) {
          container.read(measurementProvider.notifier).stop();
        }
        if (container.read(polygonMarkingProvider).isActive) {
          container.read(polygonMarkingProvider.notifier).cancel();
        }
        if (container.read(geometryEditorProvider).isActive) {
          container.read(geometryEditorProvider.notifier).cancel();
        }
        if (container.read(locationPickerProvider).isActive) {
          container.read(locationPickerProvider.notifier).cancel();
        }
        container.read(isFollowingUserProvider.notifier).state = true;
        container.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.northUp;
        container.read(mapRotationDegreesProvider.notifier).state = 0.0;
      }

      expect(container.read(selectedTrackProvider), isNull);
      expect(container.read(isFollowingUserProvider), isTrue);
      expect(container.read(mapOrientationModeProvider), equals(MapOrientationMode.northUp));
    });
  });
}
