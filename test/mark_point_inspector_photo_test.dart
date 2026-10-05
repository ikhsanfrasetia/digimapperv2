import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/gis/presentation/widgets/unified_feature_inspector_sheet.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';

import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  setUp(() async {
    final db = await TrackDatabase.instance.database;
    await db.delete('field_marking_photos');
    await db.delete('field_markings');
  });

  group('Mark Point Map Inspector & Photo Viewer Integration Tests', () {
    test('IT-MK-001: Mark Point without photo loads empty photo list from SQLite', () async {
      final db = TrackDatabase.instance;
      final marking = FieldMarking(
        id: 101,
        latitude: 3.5952,
        longitude: 98.6722,
        title: 'Point Tanpa Foto',
        createdAt: DateTime.now(),
        category: 'Inspection',
      );
      await db.insertFieldMarking(marking);

      final photos = await db.getPhotosForMarking(marking.id!);
      expect(photos, isEmpty);

      final feature = PointGisFeature.fromFieldMarking(marking, photos: photos);
      expect(feature.photos, isEmpty);
      expect(feature.name, 'Point Tanpa Foto');
    });

    test('IT-MK-002: Mark Point with 1 photo loads exactly 1 photo from SQLite', () async {
      final db = TrackDatabase.instance;
      final marking = FieldMarking(
        id: 102,
        latitude: 3.5952,
        longitude: 98.6722,
        title: 'Point 1 Foto',
        createdAt: DateTime.now(),
        category: 'Inspection',
      );
      await db.insertFieldMarking(marking);

      final photo = FieldMarkingPhoto(
        markingId: 102,
        filePath: '/tmp/test_photo_102.jpg',
        createdAt: DateTime.now(),
        latitude: 3.5952,
        longitude: 98.6722,
      );
      await db.insertFieldMarkingPhoto(photo);

      final photos = await db.getPhotosForMarking(marking.id!);
      expect(photos.length, 1);
      expect(photos.first.markingId, 102);
      expect(photos.first.filePath, '/tmp/test_photo_102.jpg');

      final feature = PointGisFeature.fromFieldMarking(marking, photos: photos);
      expect(feature.photos.length, 1);
      expect(feature.photos.first.filePath, '/tmp/test_photo_102.jpg');
    });

    test('IT-MK-004: Mark Point with 3 photos loads all photos in chronological order', () async {
      final db = TrackDatabase.instance;
      final marking = FieldMarking(
        id: 104,
        latitude: 3.5952,
        longitude: 98.6722,
        title: 'Point 3 Foto',
        createdAt: DateTime.now(),
        category: 'Sampling',
      );
      await db.insertFieldMarking(marking);

      for (int i = 1; i <= 3; i++) {
        await db.insertFieldMarkingPhoto(
          FieldMarkingPhoto(
            markingId: 104,
            filePath: '/tmp/test_photo_104_$i.jpg',
            createdAt: DateTime.now().add(Duration(seconds: i)),
            latitude: 3.5952,
            longitude: 98.6722,
          ),
        );
      }

      final photos = await db.getPhotosForMarking(marking.id!);
      expect(photos.length, 3);
      expect(photos[0].filePath, '/tmp/test_photo_104_1.jpg');
      expect(photos[1].filePath, '/tmp/test_photo_104_2.jpg');
      expect(photos[2].filePath, '/tmp/test_photo_104_3.jpg');

      final feature = PointGisFeature.fromFieldMarking(marking, photos: photos);
      expect(feature.photos.length, 3);
    });

    test('IT-MK-005: Strict Data Isolation between Marking A and Marking B', () async {
      final db = TrackDatabase.instance;
      final markingA = FieldMarking(
        id: 201,
        latitude: 3.1,
        longitude: 98.1,
        title: 'Marking A',
        createdAt: DateTime.now(),
      );
      final markingB = FieldMarking(
        id: 202,
        latitude: 3.2,
        longitude: 98.2,
        title: 'Marking B',
        createdAt: DateTime.now(),
      );
      await db.insertFieldMarking(markingA);
      await db.insertFieldMarking(markingB);

      await db.insertFieldMarkingPhoto(
        FieldMarkingPhoto(
          markingId: 201,
          filePath: '/tmp/photo_a.jpg',
          createdAt: DateTime.now(),
          latitude: 3.1,
          longitude: 98.1,
        ),
      );

      final photosA = await db.getPhotosForMarking(201);
      final photosB = await db.getPhotosForMarking(202);

      expect(photosA.length, 1);
      expect(photosA.first.filePath, '/tmp/photo_a.jpg');
      expect(photosB.length, 0);

      final featureA = PointGisFeature.fromFieldMarking(markingA, photos: photosA);
      final featureB = PointGisFeature.fromFieldMarking(markingB, photos: photosB);

      expect(featureA.photos.length, 1);
      expect(featureB.photos.length, 0);
    });

    test('IT-MK-006: Mark Point with null id handles safely without throwing', () {
      final markingNullId = FieldMarking(
        id: null,
        latitude: 3.5,
        longitude: 98.5,
        title: 'Marking Tanpa ID',
        createdAt: DateTime.now(),
      );

      List<FieldMarkingPhoto> photos = const [];
      final feature = PointGisFeature.fromFieldMarking(markingNullId, photos: photos);
      expect(feature.photos, isEmpty);
      expect(feature.name, 'Marking Tanpa ID');
    });

    testWidgets('IT-MK-008: UnifiedFeatureInspectorSheet renders photos section properly',
        (tester) async {
      final marking = FieldMarking(
        id: 301,
        latitude: 3.5952,
        longitude: 98.6722,
        title: 'Point Render Test',
        createdAt: DateTime.now(),
        category: 'Inspection',
      );
      final photos = [
        FieldMarkingPhoto(
          id: 1,
          markingId: 301,
          filePath: '/non_existent_file.jpg',
          createdAt: DateTime.now(),
          latitude: 3.5952,
          longitude: 98.6722,
        )
      ];

      final feature = PointGisFeature.fromFieldMarking(marking, photos: photos);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: UnifiedFeatureInspectorSheet(feature: feature),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Point Render Test'), findsOneWidget);
      expect(find.text('FOTO LAPANGAN (1)'), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });
  });
}
