import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/services/gis_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Waypoint Photo & attributes_json Tests', () {
    test('1. Waypoint serializes and deserializes photos metadata in attributes_json', () {
      final now = DateTime(2026, 10, 3, 14, 30);
      final photoItem = {
        'file_path': '/storage/field_photos/waypoint_1/photo_123.png',
        'original_file_path': '/storage/field_photos/waypoint_1/orig_123.jpg',
        'created_at': now.toIso8601String(),
        'latitude': 3.585210,
        'longitude': 98.675420,
        'altitude': 45.2,
        'accuracy': 2.1,
        'has_timestamp_overlay': 1,
      };

      final wp = Waypoint(
        id: 101,
        name: 'Patok Batas Blok A',
        description: 'Patok batas dengan foto lapangan',
        category: 'Infrastructure',
        latitude: 3.585210,
        longitude: 98.675420,
        altitude: 45.2,
        accuracy: 2.1,
        createdAt: now,
        customAttributes: {
          'photos': [photoItem],
          'condition': 'Good',
        },
      );

      expect(wp.hasPhotos, isTrue);
      expect(wp.photos.length, equals(1));
      expect(wp.photos.first['file_path'], equals('/storage/field_photos/waypoint_1/photo_123.png'));

      // Test map serialization
      final map = wp.toMap();
      expect(map['attributes_json'], isNotNull);
      expect(map['attributes_json'], contains('photo_123.png'));

      // Test deserialization
      final recovered = Waypoint.fromMap(map);
      expect(recovered.hasPhotos, isTrue);
      expect(recovered.photos.length, equals(1));
      expect(recovered.photos.first['latitude'], equals(3.585210));
      expect(recovered.customAttributes['condition'], equals('Good'));
    });

    test('2. PointGisFeature.fromWaypoint extracts photos into FieldMarkingPhoto list for inspector and viewers', () {
      final now = DateTime(2026, 10, 3, 14, 30);
      final photoItem = {
        'file_path': '/storage/field_photos/waypoint_2/photo_456.png',
        'original_file_path': '/storage/field_photos/waypoint_2/orig_456.jpg',
        'created_at': now.toIso8601String(),
        'latitude': 3.585210,
        'longitude': 98.675420,
        'altitude': 45.2,
        'accuracy': 2.1,
        'has_timestamp_overlay': 1,
      };

      final wp = Waypoint(
        id: 202,
        name: 'Waypoint With Photo',
        category: 'Boundary',
        latitude: 3.585210,
        longitude: 98.675420,
        createdAt: now,
        customAttributes: {
          'photos': [photoItem],
        },
      );

      final gisFeat = PointGisFeature.fromWaypoint(wp);
      expect(gisFeat.isWaypoint, isTrue);
      expect(gisFeat.photos.length, equals(1));
      expect(gisFeat.photos.first.filePath, equals('/storage/field_photos/waypoint_2/photo_456.png'));
      expect(gisFeat.photos.first.latitude, equals(3.585210));
      expect(gisFeat.attributes['photo_count'], equals(1));
    });

    test('3. GisExportService buildKml renders photos for Waypoint in KMZ mode', () {
      final now = DateTime(2026, 10, 3, 14, 30);
      final photoItem = {
        'file_path': '/storage/field_photos/waypoint_3/wp_photo_789.png',
        'created_at': now.toIso8601String(),
        'latitude': 3.585210,
        'longitude': 98.675420,
      };

      final wp = Waypoint(
        id: 303,
        name: 'Waypoint 303',
        description: 'Patok Utama',
        category: 'Boundary',
        latitude: 3.585210,
        longitude: 98.675420,
        createdAt: now,
        customAttributes: {
          'photos': [photoItem],
        },
      );

      final feat = PointGisFeature.fromWaypoint(wp);
      final waypointPhotosMap = {
        303: feat.photos,
      };

      final kml = GisExportService.buildKml(
        waypoints: [wp],
        waypointPhotosMap: waypointPhotosMap,
        isKmz: true,
      );

      expect(kml, contains('<Folder>'));
      expect(kml, contains('<name>Titik Waypoint</name>'));
      expect(kml, contains('<name>Waypoint 303</name>'));
      expect(kml, contains('images/wp_photo_789.png'));
      expect(kml, contains('<coordinates>98.67542,3.58521,0.0</coordinates>'));
    });

    test('4. GisExportService buildGeoJson includes photo metadata in Waypoint properties', () {
      final now = DateTime(2026, 10, 3, 14, 30);
      final photoItem = {
        'file_path': '/storage/field_photos/waypoint_4/wp_photo_999.png',
        'created_at': now.toIso8601String(),
        'latitude': 3.585210,
        'longitude': 98.675420,
      };

      final wp = Waypoint(
        id: 404,
        name: 'Waypoint 404',
        category: 'Infrastructure',
        latitude: 3.585210,
        longitude: 98.675420,
        createdAt: now,
        customAttributes: {
          'photos': [photoItem],
        },
      );

      final geojson = GisExportService.buildGeoJson(
        waypoints: [wp],
        projectName: 'Test_Project',
      );

      expect(geojson, contains('"feature_type": "Waypoint"'));
      expect(geojson, contains('"name": "Waypoint 404"'));
      expect(geojson, contains('wp_photo_999.png'));
    });
  });
}
