import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:latlong2/latlong.dart';

import '../../../../core/services/storage_service.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../markers/domain/models/field_marking_photo.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../tracking/data/track_database.dart';
import '../../../tracking/domain/services/track_segmenter.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../models/gis_feature.dart';
import 'shapefile/shapefile_service.dart';
import 'geopackage/geopackage_service.dart';

/// Supported GIS export formats.
enum GisExportFormat {
  geojson('GeoJSON (.geojson)', 'geojson', 'application/geo+json'),
  kml('Google Earth KML (.kml)', 'kml', 'application/vnd.google-earth.kml+xml'),
  kmz('Google Earth KMZ + Foto (.kmz)', 'kmz', 'application/vnd.google-earth.kmz'),
  csv('Tabel CSV / Spreadsheet (.csv)', 'csv', 'text/csv'),
  shapefile('ESRI Shapefile ZIP (.zip)', 'zip', 'application/zip'),
  geopackage('OGC GeoPackage (.gpkg)', 'gpkg', 'application/geopackage+sqlite3');

  final String label;
  final String extension;
  final String mimeType;

  const GisExportFormat(this.label, this.extension, this.mimeType);
}

/// Unified GIS Export Service for GeoTrack.
/// Exports all or selected project features to GeoJSON, KML, KMZ (with photos), and CSV.
class GisExportService {
  final TrackDatabase _db;

  GisExportService([TrackDatabase? db]) : _db = db ?? TrackDatabase.instance;

  /// Exports all features within [projectId] to the requested [format].
  ///
  /// With [createdFrom] / [createdBefore] only data created in that window is
  /// exported (`createdFrom` inclusive, `createdBefore` exclusive; tracks use
  /// their start time), so the same data is not sent again and again.
  Future<File> exportProject({
    required String projectId,
    required GisExportFormat format,
    String? customFileName,
    String? projectName,
    DateTime? createdFrom,
    DateTime? createdBefore,
  }) async {
    bool inRange(DateTime t) =>
        (createdFrom == null || !t.isBefore(createdFrom)) &&
        (createdBefore == null || t.isBefore(createdBefore));

    final waypoints =
        (await _db.getWaypointsByProject(projectId)).where((w) => inRange(w.createdAt)).toList();
    final markings =
        (await _db.getFieldMarkingsByProject(projectId)).where((m) => inRange(m.createdAt)).toList();
    final lines = (await _db.getLinesByProject(projectId)).where((l) => inRange(l.createdAt)).toList();
    final areas = (await _db.getAreasByProject(projectId)).where((a) => inRange(a.createdAt)).toList();
    final tracks = (await _db.getTracksByProject(projectId)).where((t) => inRange(t.startTime)).toList();

    final isFiltered = createdFrom != null || createdBefore != null;
    if (isFiltered &&
        waypoints.isEmpty &&
        markings.isEmpty &&
        lines.isEmpty &&
        areas.isEmpty &&
        tracks.isEmpty) {
      throw StateError('Tidak ada data pada rentang tanggal yang dipilih.');
    }

    final trackPointsMap = <int, List<TrackPoint>>{};
    for (final track in tracks) {
      if (track.id != null) {
        trackPointsMap[track.id!] = await _db.getPointsForTrack(track.id!);
      }
    }

    final photosMap = <int, List<FieldMarkingPhoto>>{};
    for (final m in markings) {
      if (m.id != null) {
        photosMap[m.id!] = await _db.getPhotosForMarking(m.id!);
      }
    }

    final waypointPhotosMap = <int, List<FieldMarkingPhoto>>{};
    for (final w in waypoints) {
      if (w.id != null) {
        final feat = PointGisFeature.fromWaypoint(w);
        if (feat.photos.isNotEmpty) {
          waypointPhotosMap[w.id!] = feat.photos;
        }
      }
    }

    return await _generateExportFile(
      projectId: projectId,
      projectName: projectName ?? 'Project_$projectId',
      format: format,
      customFileName: customFileName,
      waypoints: waypoints,
      fieldMarkings: markings,
      lines: lines,
      polygons: areas,
      tracks: tracks,
      trackPointsMap: trackPointsMap,
      photosMap: photosMap,
      waypointPhotosMap: waypointPhotosMap,
    );
  }

  /// Exports a list of [GisFeature] items (from bulk selection) to the requested [format].
  Future<File> exportFeatures({
    required List<GisFeature> features,
    required String projectId,
    required GisExportFormat format,
    String? customFileName,
    String? projectName,
    // Tracks to include (e.g. the tracks shown by the Data screen filter).
    List<Track> tracks = const [],
  }) async {
    final waypoints = <Waypoint>[];
    final markings = <FieldMarking>[];
    final lines = <LineFeature>[];
    final polygons = <PolygonFeature>[];
    final photosMap = <int, List<FieldMarkingPhoto>>{};
    final waypointPhotosMap = <int, List<FieldMarkingPhoto>>{};

    for (final feat in features) {
      if (feat is PointGisFeature) {
        if (feat.isWaypoint && feat.underlyingWaypoint != null) {
          final w = feat.underlyingWaypoint!;
          waypoints.add(w);
          if (feat.photos.isNotEmpty && w.id != null) {
            waypointPhotosMap[w.id!] = feat.photos;
          }
        } else if (feat.underlyingFieldMarking != null) {
          final m = feat.underlyingFieldMarking!;
          markings.add(m);
          if (feat.photos.isNotEmpty) {
            photosMap[m.id ?? 0] = feat.photos;
          } else if (m.id != null) {
            photosMap[m.id!] = await _db.getPhotosForMarking(m.id!);
          }
        }
      } else if (feat is LineGisFeature) {
        lines.add(feat.underlyingLine);
      } else if (feat is PolygonGisFeature) {
        polygons.add(feat.underlyingPolygon);
      }
    }

    return await _generateExportFile(
      projectId: projectId,
      projectName: projectName ?? 'Selected_Features',
      format: format,
      customFileName: customFileName,
      waypoints: waypoints,
      fieldMarkings: markings,
      lines: lines,
      polygons: polygons,
      tracks: tracks,
      trackPointsMap: await _loadTrackPoints(tracks),
      photosMap: photosMap,
      waypointPhotosMap: waypointPhotosMap,
    );
  }

  Future<List<Track>> _attachEvents(List<Track> tracks) async {
    final out = <Track>[];
    for (final t in tracks) {
      if (t.id == null || t.events.isNotEmpty) {
        out.add(t);
        continue;
      }
      List<TrackEvent> events = const [];
      try {
        events = await _db.getEventsForTrack(t.id!);
      } catch (_) {}
      out.add(Track(
        id: t.id,
        projectId: t.projectId,
        name: t.name,
        startTime: t.startTime,
        endTime: t.endTime,
        distance: t.distance,
        duration: t.duration,
        points: t.points,
        events: events,
      ));
    }
    return out;
  }

  Future<Map<int, List<TrackPoint>>> _loadTrackPoints(List<Track> tracks) async {
    final map = <int, List<TrackPoint>>{};
    for (final track in tracks) {
      if (track.id != null) {
        map[track.id!] = await _db.getPointsForTrack(track.id!);
      }
    }
    return map;
  }

  /// Generates the output export file based on the specified format.
  Future<File> _generateExportFile({
    required String projectId,
    required String projectName,
    required GisExportFormat format,
    String? customFileName,
    required List<Waypoint> waypoints,
    required List<FieldMarking> fieldMarkings,
    required List<LineFeature> lines,
    required List<PolygonFeature> polygons,
    required List<Track> tracks,
    required Map<int, List<TrackPoint>> trackPointsMap,
    required Map<int, List<FieldMarkingPhoto>> photosMap,
    Map<int, List<FieldMarkingPhoto>> waypointPhotosMap = const {},
  }) async {
    // Jeda / Lanjut moments travel with each track into every format.
    tracks = await _attachEvents(tracks);
    final exportDir = await StorageService.getExportsDirectory();
    final safeProject = projectName.replaceAll(RegExp(r'[^\w\-]'), '_');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseName = customFileName?.trim().isNotEmpty == true
        ? customFileName!.replaceAll(RegExp(r'[^\w\-]'), '_')
        : '${safeProject}_$timestamp';

    final targetPath = p.join(exportDir, '$baseName.${format.extension}');
    final targetFile = File(targetPath);

    switch (format) {
      case GisExportFormat.geojson:
        final jsonContent = buildGeoJson(
          waypoints: waypoints,
          fieldMarkings: fieldMarkings,
          lines: lines,
          polygons: polygons,
          tracks: tracks,
          trackPointsMap: trackPointsMap,
          projectName: projectName,
        );
        await targetFile.writeAsString(jsonContent);
        return targetFile;

      case GisExportFormat.kml:
        final kmlContent = buildKml(
          waypoints: waypoints,
          fieldMarkings: fieldMarkings,
          lines: lines,
          polygons: polygons,
          tracks: tracks,
          trackPointsMap: trackPointsMap,
          photosMap: photosMap,
          waypointPhotosMap: waypointPhotosMap,
          projectName: projectName,
          isKmz: false,
        );
        await targetFile.writeAsString(kmlContent);
        return targetFile;

      case GisExportFormat.kmz:
        final kmlContent = buildKml(
          waypoints: waypoints,
          fieldMarkings: fieldMarkings,
          lines: lines,
          polygons: polygons,
          tracks: tracks,
          trackPointsMap: trackPointsMap,
          photosMap: photosMap,
          waypointPhotosMap: waypointPhotosMap,
          projectName: projectName,
          isKmz: true,
        );

        final archive = Archive();
        final kmlBytes = utf8.encode(kmlContent);
        archive.addFile(ArchiveFile('doc.kml', kmlBytes.length, kmlBytes));

        // Add original photos into images/ folder in KMZ archive (both field markings and waypoints)
        final addedPhotoPaths = <String>{};
        final allPhotos = <FieldMarkingPhoto>[];
        for (final list in photosMap.values) {
          allPhotos.addAll(list);
        }
        for (final list in waypointPhotosMap.values) {
          allPhotos.addAll(list);
        }

        for (final photo in allPhotos) {
          final f = File(photo.filePath);
          if (f.existsSync() && !addedPhotoPaths.contains(photo.filePath)) {
            addedPhotoPaths.add(photo.filePath);
            final photoBytes = await f.readAsBytes();
            final photoName = p.basename(photo.filePath);
            archive.addFile(ArchiveFile('images/$photoName', photoBytes.length, photoBytes));
          }
        }

        final zipEncoder = ZipEncoder();
        final zipBytes = zipEncoder.encode(archive);
        if (zipBytes == null) {
          throw const FormatException('Gagal mengompresi arsip KMZ');
        }

        await targetFile.writeAsBytes(zipBytes);
        return targetFile;

      case GisExportFormat.csv:
        final csvContent = buildCsv(
          waypoints: waypoints,
          fieldMarkings: fieldMarkings,
          lines: lines,
          polygons: polygons,
          tracks: tracks,
          trackPointsMap: trackPointsMap,
        );
        await targetFile.writeAsString(csvContent);
        return targetFile;

      case GisExportFormat.shapefile:
        final allGisFeatures = <GisFeature>[];
        for (final w in waypoints) {
          allGisFeatures.add(PointGisFeature.fromWaypoint(w, photos: waypointPhotosMap[w.id ?? 0] ?? const []));
        }
        for (final m in fieldMarkings) {
          allGisFeatures.add(PointGisFeature.fromFieldMarking(m, photos: photosMap[m.id ?? 0] ?? const []));
        }
        for (final l in lines) {
          allGisFeatures.add(LineGisFeature.fromLine(l));
        }
        for (final p in polygons) {
          allGisFeatures.add(PolygonGisFeature.fromPolygon(p));
        }
        for (final track in tracks) {
          allGisFeatures.addAll(_trackGisFeatures(track, trackPointsMap[track.id] ?? track.points));
        }
        if (allGisFeatures.isEmpty) {
          throw StateError(
            'Proyek ini belum memiliki titik, garis, area, atau track dengan minimal dua titik koordinat untuk diekspor sebagai Shapefile.',
          );
        }
        return await ShapefileService.exportFeaturesToZip(
          features: allGisFeatures,
          baseName: baseName,
          targetZipPath: targetPath,
        );

      case GisExportFormat.geopackage:
        final allGisFeatures = <GisFeature>[];
        for (final w in waypoints) {
          allGisFeatures.add(PointGisFeature.fromWaypoint(w, photos: waypointPhotosMap[w.id ?? 0] ?? const []));
        }
        for (final m in fieldMarkings) {
          allGisFeatures.add(PointGisFeature.fromFieldMarking(m, photos: photosMap[m.id ?? 0] ?? const []));
        }
        for (final l in lines) {
          allGisFeatures.add(LineGisFeature.fromLine(l));
        }
        for (final p in polygons) {
          allGisFeatures.add(PolygonGisFeature.fromPolygon(p));
        }
        for (final track in tracks) {
          allGisFeatures.addAll(_trackGisFeatures(track, trackPointsMap[track.id] ?? track.points));
        }
        return await GeoPackageService.exportFeaturesToGpkg(
          features: allGisFeatures,
          targetGpkgPath: targetPath,
          projectName: projectName,
        );
    }
  }

  // ==========================================
  // FORMAT BUILDER 1: GEOJSON
  // ==========================================

  /// Builds a valid RFC 7946 GeoJSON FeatureCollection containing all feature geometries and dynamic attributes.
  static String buildGeoJson({
    List<Waypoint> waypoints = const [],
    List<FieldMarking> fieldMarkings = const [],
    List<LineFeature> lines = const [],
    List<PolygonFeature> polygons = const [],
    List<Track> tracks = const [],
    Map<int, List<TrackPoint>> trackPointsMap = const {},
    String? projectName,
  }) {
    final features = <Map<String, dynamic>>[];

    // 1. Waypoints
    for (final wp in waypoints) {
      features.add({
        'type': 'Feature',
        'id': 'waypoint_${wp.id}',
        'properties': {
          'feature_type': 'Waypoint',
          'name': wp.name,
          'category': wp.category,
          'description': wp.description,
          'created_at': wp.createdAt.toIso8601String(),
          if (wp.updatedAt != null) 'updated_at': wp.updatedAt!.toIso8601String(),
          if (wp.altitude != null) 'altitude': wp.altitude,
          if (wp.accuracy != null) 'accuracy': wp.accuracy,
          ...wp.customAttributes,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [wp.longitude, wp.latitude, if (wp.altitude != null) wp.altitude!],
        },
      });
    }

    // 2. Field Markings
    for (final fm in fieldMarkings) {
      features.add({
        'type': 'Feature',
        'id': 'field_marking_${fm.id}',
        'properties': {
          'feature_type': 'FieldMarking',
          'name': fm.title,
          'category': fm.category,
          'note': fm.note,
          'track_id': fm.trackId,
          'created_at': fm.createdAt.toIso8601String(),
          if (fm.updatedAt != null) 'updated_at': fm.updatedAt!.toIso8601String(),
          if (fm.altitude != null) 'altitude': fm.altitude,
          if (fm.accuracy != null) 'accuracy': fm.accuracy,
          if (fm.heading != null) 'heading': fm.heading,
          if (fm.speed != null) 'speed': fm.speed,
          ...fm.customAttributes,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [fm.longitude, fm.latitude, if (fm.altitude != null) fm.altitude!],
        },
      });
    }

    // 3. Lines
    for (final line in lines) {
      features.add(line.toGeoJsonFeature());
    }

    // 4. Polygons
    for (final poly in polygons) {
      features.add(poly.toGeoJsonFeature());
    }

    // 5. Tracks
    for (final track in tracks) {
      if (track.id == null) continue;
      final points = trackPointsMap[track.id!] ?? [];
      if (points.length < 2) continue;

      // Parts where GPS was continuous; holes become separate grey
      // "Sinyal GPS hilang" features instead of a fake straight line.
      final split = _splitTrack(points, track.events);
      final parts = split.segments.where((s) => s.length >= 2).toList();
      if (parts.isEmpty) continue;
      features.add({
        'type': 'Feature',
        'id': 'track_${track.id}',
        'properties': {
          'feature_type': 'Track',
          'name': track.name,
          'start_time': track.startTime.toIso8601String(),
          'end_time': track.endTime?.toIso8601String(),
          'distance_m': track.distance,
          'duration_s': track.duration.inSeconds,
          'gps_gaps': split.signalGaps.length,
          'gps_gap_s': split.totalGapDuration.inSeconds,
          'pause_count': split.pauses.length,
          'pause_s': split.totalPauseDuration.inSeconds,
          'low_quality_pts': points.where((p) => p.isLowQuality).length,
        },
        'geometry': {
          'type': 'MultiLineString',
          'coordinates': [
            for (final part in parts) part.map((p) => [p.longitude, p.latitude, p.altitude ?? 0.0]).toList(),
          ],
        },
      });
      final pauses = split.pauses;
      for (var i = 0; i < pauses.length; i++) {
        final g = pauses[i];
        final start = g.pause?.start ?? g.from.timestamp;
        final end = g.pause?.end ?? g.to.timestamp;
        final common = {
          'track_id': track.id,
          'track_name': track.name,
          'jeda_ke': i + 1,
          'jeda_mulai': start.toIso8601String(),
          'lanjut': end.toIso8601String(),
          'durasi_jeda_s': end.difference(start).inSeconds,
        };
        features.add({
          'type': 'Feature',
          'id': 'track_${track.id}_jeda_${i + 1}',
          'properties': {'feature_type': 'Jeda', 'name': 'Jeda ${i + 1}', ...common},
          'geometry': {'type': 'Point', 'coordinates': [g.from.longitude, g.from.latitude]},
        });
        features.add({
          'type': 'Feature',
          'id': 'track_${track.id}_lanjut_${i + 1}',
          'properties': {'feature_type': 'Lanjut', 'name': 'Lanjut ${i + 1}', ...common},
          'geometry': {'type': 'Point', 'coordinates': [g.to.longitude, g.to.latitude]},
        });
        features.add({
          'type': 'Feature',
          'id': 'track_${track.id}_jeda_line_${i + 1}',
          'properties': {'feature_type': 'JedaLine', 'name': 'Jeda ${i + 1}', ...common},
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [g.from.longitude, g.from.latitude],
              [g.to.longitude, g.to.latitude],
            ],
          },
        });
      }
      final signalGaps = split.signalGaps;
      for (var i = 0; i < signalGaps.length; i++) {
        final g = signalGaps[i];
        features.add({
          'type': 'Feature',
          'id': 'track_${track.id}_gap_${i + 1}',
          'properties': {
            'feature_type': 'GpsGap',
            'name': 'Sinyal GPS hilang',
            'track_id': track.id,
            'track_name': track.name,
            'gap_start': g.from.timestamp.toIso8601String(),
            'gap_end': g.to.timestamp.toIso8601String(),
            'gap_s': g.duration.inSeconds,
            'gap_m': g.distanceMeters.round(),
          },
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [g.from.longitude, g.from.latitude],
              [g.to.longitude, g.to.latitude],
            ],
          },
        });
      }
    }

    final collection = {
      'type': 'FeatureCollection',
      'generator': 'DigiMapper (Phase 3D)',
      'project': projectName,
      'timestamp': DateTime.now().toIso8601String(),
      'features': features,
    };

    return const JsonEncoder.withIndent('  ').convert(collection);
  }

  // ==========================================
  // FORMAT BUILDER 2: KML / KMZ
  // ==========================================

  /// Builds OGC KML 2.2 XML with extended data, styles, and optional image links.
  static String buildKml({
    List<Waypoint> waypoints = const [],
    List<FieldMarking> fieldMarkings = const [],
    List<LineFeature> lines = const [],
    List<PolygonFeature> polygons = const [],
    List<Track> tracks = const [],
    Map<int, List<TrackPoint>> trackPointsMap = const {},
    Map<int, List<FieldMarkingPhoto>> photosMap = const {},
    Map<int, List<FieldMarkingPhoto>> waypointPhotosMap = const {},
    String? projectName,
    bool isKmz = false,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln('<kml xmlns="http://www.opengis.net/kml/2.2">');
    buffer.writeln('  <Document>');
    buffer.writeln('    <name>${_escapeXml(projectName ?? "DigiMapper Export")}</name>');
    buffer.writeln('    <description>Diekspor menggunakan DigiMapper</description>');

    // Styles
    buffer.writeln('    <Style id="waypointStyle">');
    buffer.writeln('      <IconStyle>');
    buffer.writeln('        <color>ff00ff00</color>');
    buffer.writeln('        <scale>1.1</scale>');
    buffer.writeln('        <Icon><href>http://maps.google.com/mapfiles/kml/shapes/placemark_circle.png</href></Icon>');
    buffer.writeln('      </IconStyle>');
    buffer.writeln('    </Style>');

    buffer.writeln('    <Style id="fieldMarkingStyle">');
    buffer.writeln('      <IconStyle>');
    buffer.writeln('        <color>ff00aaff</color>');
    buffer.writeln('        <scale>1.1</scale>');
    buffer.writeln('        <Icon><href>http://maps.google.com/mapfiles/kml/shapes/target.png</href></Icon>');
    buffer.writeln('      </IconStyle>');
    buffer.writeln('    </Style>');

    buffer.writeln('    <Style id="pauseStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>cc0b9ef5</color>');
    buffer.writeln('        <width>2</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('      <IconStyle><color>ff0b9ef5</color></IconStyle>');
    buffer.writeln('    </Style>');
    buffer.writeln('    <Style id="gapStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>99b8a394</color>');
    buffer.writeln('        <width>2</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('    </Style>');

    buffer.writeln('    <Style id="trackStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>ff00d0ff</color>');
    buffer.writeln('        <width>4</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('    </Style>');

    // 1. Waypoints Folder
    if (waypoints.isNotEmpty) {
      buffer.writeln('    <Folder>');
      buffer.writeln('      <name>Titik Waypoint</name>');
      for (final wp in waypoints) {
        final photos = wp.id != null ? (waypointPhotosMap[wp.id!] ?? (photosMap[wp.id!] ?? [])) : <FieldMarkingPhoto>[];
        final descBuf = StringBuffer();
        if (wp.description != null && wp.description!.isNotEmpty) {
          descBuf.writeln('<p>${_escapeXml(wp.description!)}</p>');
        }
        if (photos.isNotEmpty) {
          descBuf.writeln('<div>');
          for (final pItem in photos) {
            final photoName = p.basename(pItem.filePath);
            if (isKmz) {
              descBuf.writeln('<p><img src="images/$photoName" width="300"/><br/><small>${_escapeXml(photoName)}</small></p>');
            } else {
              descBuf.writeln('<p>[Foto: ${_escapeXml(photoName)}]</p>');
            }
          }
          descBuf.writeln('</div>');
        }

        buffer.writeln('      <Placemark>');
        buffer.writeln('        <name>${_escapeXml(wp.name)}</name>');
        buffer.writeln('        <styleUrl>#waypointStyle</styleUrl>');
        if (photos.isNotEmpty || (wp.description != null && wp.description!.isNotEmpty)) {
          buffer.writeln('        <description><![CDATA[${descBuf.toString()}]]></description>');
        } else {
          buffer.writeln('        <description></description>');
        }
        _writeKmlExtendedData(buffer, {
          'Category': wp.category,
          if (wp.altitude != null) 'Altitude': '${wp.altitude} m',
          if (wp.accuracy != null) 'Accuracy': '${wp.accuracy} m',
          'Created': wp.createdAt.toIso8601String(),
          ...wp.customAttributes,
        });
        buffer.writeln('        <Point>');
        buffer.writeln('          <coordinates>${wp.longitude},${wp.latitude},${wp.altitude ?? 0}</coordinates>');
        buffer.writeln('        </Point>');
        buffer.writeln('      </Placemark>');
      }
      buffer.writeln('    </Folder>');
    }

    // 2. Field Markings Folder
    if (fieldMarkings.isNotEmpty) {
      buffer.writeln('    <Folder>');
      buffer.writeln('      <name>Titik Survei Lapangan</name>');
      for (final fm in fieldMarkings) {
        final photos = fm.id != null ? (photosMap[fm.id!] ?? []) : <FieldMarkingPhoto>[];
        final descBuf = StringBuffer();
        if (fm.note != null && fm.note!.isNotEmpty) {
          descBuf.writeln('<p>${_escapeXml(fm.note!)}</p>');
        }
        if (photos.isNotEmpty) {
          descBuf.writeln('<div>');
          for (final pItem in photos) {
            final photoName = p.basename(pItem.filePath);
            if (isKmz) {
              descBuf.writeln('<p><img src="images/$photoName" width="300"/><br/><small>${_escapeXml(photoName)}</small></p>');
            } else {
              descBuf.writeln('<p>[Foto: ${_escapeXml(photoName)}]</p>');
            }
          }
          descBuf.writeln('</div>');
        }

        buffer.writeln('      <Placemark>');
        buffer.writeln('        <name>${_escapeXml(fm.title)}</name>');
        buffer.writeln('        <styleUrl>#fieldMarkingStyle</styleUrl>');
        buffer.writeln('        <description><![CDATA[${descBuf.toString()}]]></description>');
        _writeKmlExtendedData(buffer, {
          'Category': fm.category,
          if (fm.altitude != null) 'Altitude': '${fm.altitude} m',
          if (fm.accuracy != null) 'Accuracy': '${fm.accuracy} m',
          if (fm.heading != null) 'Heading': '${fm.heading}°',
          if (fm.speed != null) 'Speed': '${fm.speed} m/s',
          'PhotosCount': '${photos.length}',
          'Created': fm.createdAt.toIso8601String(),
          ...fm.customAttributes,
        });
        buffer.writeln('        <Point>');
        buffer.writeln('          <coordinates>${fm.longitude},${fm.latitude},${fm.altitude ?? 0}</coordinates>');
        buffer.writeln('        </Point>');
        buffer.writeln('      </Placemark>');
      }
      buffer.writeln('    </Folder>');
    }

    // 3. Lines Folder
    if (lines.isNotEmpty) {
      buffer.writeln('    <Folder>');
      buffer.writeln('      <name>Garis &amp; Jalur Survei</name>');
      for (final line in lines) {
        final colorKml = _kmlColorFromARGB(line.colorValue);
        buffer.writeln('      <Placemark>');
        buffer.writeln('        <name>${_escapeXml(line.name)}</name>');
        buffer.writeln('        <description>${_escapeXml(line.description ?? "")}</description>');
        buffer.writeln('        <Style>');
        buffer.writeln('          <LineStyle>');
        buffer.writeln('            <color>$colorKml</color>');
        buffer.writeln('            <width>${line.strokeWidth}</width>');
        buffer.writeln('          </LineStyle>');
        buffer.writeln('        </Style>');
        _writeKmlExtendedData(buffer, {
          'Category': line.category,
          'Length': line.formattedLength,
          'LengthMeters': line.lengthMeters,
          'Created': line.createdAt.toIso8601String(),
          ...line.customAttributes,
        });
        buffer.writeln('        <LineString>');
        buffer.writeln('          <tessellate>1</tessellate>');
        buffer.writeln('          <coordinates>');
        for (final pt in line.points) {
          buffer.write('            ${pt.longitude},${pt.latitude},0\n');
        }
        buffer.writeln('          </coordinates>');
        buffer.writeln('        </LineString>');
        buffer.writeln('      </Placemark>');
      }
      buffer.writeln('    </Folder>');
    }

    // 4. Polygons Folder
    if (polygons.isNotEmpty) {
      buffer.writeln('    <Folder>');
      buffer.writeln('      <name>Area &amp; Poligon Survei</name>');
      for (final poly in polygons) {
        final strokeKml = _kmlColorFromARGB(poly.strokeColorValue);
        final fillKml = _kmlColorFromARGB(poly.fillColorValue);
        buffer.writeln('      <Placemark>');
        buffer.writeln('        <name>${_escapeXml(poly.name)}</name>');
        buffer.writeln('        <description>${_escapeXml(poly.description ?? "")}</description>');
        buffer.writeln('        <Style>');
        buffer.writeln('          <LineStyle>');
        buffer.writeln('            <color>$strokeKml</color>');
        buffer.writeln('            <width>${poly.strokeWidth}</width>');
        buffer.writeln('          </LineStyle>');
        buffer.writeln('          <PolyStyle>');
        buffer.writeln('            <color>$fillKml</color>');
        buffer.writeln('            <fill>1</fill>');
        buffer.writeln('            <outline>1</outline>');
        buffer.writeln('          </PolyStyle>');
        buffer.writeln('        </Style>');
        _writeKmlExtendedData(buffer, {
          'Category': poly.category,
          'Area': poly.formattedArea,
          'AreaSqMeters': poly.areaSquareMeters,
          'Perimeter': poly.formattedPerimeter,
          'PerimeterMeters': poly.perimeterMeters,
          'Created': poly.createdAt.toIso8601String(),
          ...poly.customAttributes,
        });
        buffer.writeln('        <Polygon>');
        buffer.writeln('          <tessellate>1</tessellate>');
        buffer.writeln('          <outerBoundaryIs>');
        buffer.writeln('            <LinearRing>');
        buffer.writeln('              <coordinates>');
        for (final pt in poly.points) {
          buffer.write('                ${pt.longitude},${pt.latitude},0\n');
        }
        // Ensure polygon ring closes
        if (poly.points.isNotEmpty &&
            (poly.points.first.latitude != poly.points.last.latitude ||
                poly.points.first.longitude != poly.points.last.longitude)) {
          buffer.write('                ${poly.points.first.longitude},${poly.points.first.latitude},0\n');
        }
        buffer.writeln('              </coordinates>');
        buffer.writeln('            </LinearRing>');
        buffer.writeln('          </outerBoundaryIs>');
        buffer.writeln('        </Polygon>');
        buffer.writeln('      </Placemark>');
      }
      buffer.writeln('    </Folder>');
    }

    // 5. Tracks Folder
    if (tracks.isNotEmpty) {
      buffer.writeln('    <Folder>');
      buffer.writeln('      <name>Track GPS</name>');
      for (final trk in tracks) {
        if (trk.id == null) continue;
        final pts = trackPointsMap[trk.id!] ?? [];
        if (pts.length < 2) continue;

        buffer.writeln('      <Placemark>');
        buffer.writeln('        <name>${_escapeXml(trk.name)}</name>');
        buffer.writeln('        <styleUrl>#trackStyle</styleUrl>');
        _writeKmlExtendedData(buffer, {
          'DistanceMeters': trk.distance,
          'DurationSeconds': trk.duration.inSeconds,
          'LowQualityPoints': pts.where((p) => p.isLowQuality).length,
          'StartTime': trk.startTime.toIso8601String(),
          if (trk.endTime != null) 'EndTime': trk.endTime!.toIso8601String(),
        });
        final split = _splitTrack(pts, trk.events);
        buffer.writeln('        <MultiGeometry>');
        for (final part in split.segments.where((s) => s.length >= 2)) {
          buffer.writeln('        <LineString>');
          buffer.writeln('          <tessellate>1</tessellate>');
          buffer.writeln('          <coordinates>');
          for (final p in part) {
            buffer.write('            ${p.longitude},${p.latitude},${p.altitude ?? 0}\n');
          }
          buffer.writeln('          </coordinates>');
          buffer.writeln('        </LineString>');
        }
        buffer.writeln('        </MultiGeometry>');
        buffer.writeln('      </Placemark>');

        // Jeda / Lanjut: points plus an amber line between them.
        var jedaNo = 0;
        for (final g in split.pauses) {
          jedaNo++;
          final start = g.pause?.start ?? g.from.timestamp;
          final end = g.pause?.end ?? g.to.timestamp;
          final desc = '${_escapeXml(trk.name)}: Jeda $jedaNo ${start.toIso8601String()} – ${end.toIso8601String()} '
              '(${end.difference(start).inMinutes} mnt)';
          buffer.writeln('      <Placemark><name>Jeda $jedaNo</name><description>$desc</description><styleUrl>#pauseStyle</styleUrl>');
          buffer.writeln('        <TimeStamp><when>${start.toIso8601String()}</when></TimeStamp>');
          buffer.writeln('        <Point><coordinates>${g.from.longitude},${g.from.latitude},0</coordinates></Point></Placemark>');
          buffer.writeln('      <Placemark><name>Lanjut $jedaNo</name><description>$desc</description><styleUrl>#pauseStyle</styleUrl>');
          buffer.writeln('        <TimeStamp><when>${end.toIso8601String()}</when></TimeStamp>');
          buffer.writeln('        <Point><coordinates>${g.to.longitude},${g.to.latitude},0</coordinates></Point></Placemark>');
          buffer.writeln('      <Placemark><name>Jeda $jedaNo</name><description>$desc</description><styleUrl>#pauseStyle</styleUrl>');
          buffer.writeln('        <LineString><tessellate>1</tessellate><coordinates>');
          buffer.writeln('          ${g.from.longitude},${g.from.latitude},0 ${g.to.longitude},${g.to.latitude},0');
          buffer.writeln('        </coordinates></LineString></Placemark>');
        }

        // Holes in the recording: grey "Sinyal GPS hilang" lines.
        for (final g in split.signalGaps) {
          buffer.writeln('      <Placemark>');
          buffer.writeln('        <name>Sinyal GPS hilang</name>');
          buffer.writeln('        <description>${_escapeXml(trk.name)}: ${g.from.timestamp.toIso8601String()} – '
              '${g.to.timestamp.toIso8601String()} (${g.duration.inSeconds} detik, ${g.distanceMeters.round()} m)</description>');
          buffer.writeln('        <styleUrl>#gapStyle</styleUrl>');
          buffer.writeln('        <LineString><tessellate>1</tessellate><coordinates>');
          buffer.writeln('          ${g.from.longitude},${g.from.latitude},0 ${g.to.longitude},${g.to.latitude},0');
          buffer.writeln('        </coordinates></LineString>');
          buffer.writeln('      </Placemark>');
        }
      }
      buffer.writeln('    </Folder>');
    }

    buffer.writeln('  </Document>');
    buffer.writeln('</kml>');
    return buffer.toString();
  }

  // ==========================================
  // FORMAT BUILDER 3: CSV / GEOCSV
  // ==========================================

  /// Builds a standard CSV string with WKT geometry, metrics, and dynamically extracted attribute columns.
  static String buildCsv({
    List<Waypoint> waypoints = const [],
    List<FieldMarking> fieldMarkings = const [],
    List<LineFeature> lines = const [],
    List<PolygonFeature> polygons = const [],
    List<Track> tracks = const [],
    Map<int, List<TrackPoint>> trackPointsMap = const {},
  }) {
    // 1. Collect all distinct custom attribute keys across all features
    final allAttrKeys = <String>{};
    for (final w in waypoints) {
      allAttrKeys.addAll(w.customAttributes.keys);
    }
    for (final m in fieldMarkings) {
      allAttrKeys.addAll(m.customAttributes.keys);
    }
    for (final l in lines) {
      allAttrKeys.addAll(l.customAttributes.keys);
    }
    for (final p in polygons) {
      allAttrKeys.addAll(p.customAttributes.keys);
    }

    final sortedAttrKeys = allAttrKeys.toList()..sort();

    // 2. Standard CSV Columns
    final headers = [
      'feature_type',
      'id',
      'name',
      'category',
      'description',
      'latitude',
      'longitude',
      'altitude',
      'accuracy',
      'length_meters',
      'area_m2',
      'perimeter_m',
      'created_at',
      'wkt_geometry',
      ...sortedAttrKeys.map((k) => 'attr_$k'),
    ];

    final buffer = StringBuffer();
    buffer.writeln(headers.map(_csvEscape).join(','));

    // 3. Write Waypoints
    for (final wp in waypoints) {
      final wkt = 'POINT(${wp.longitude} ${wp.latitude})';
      final row = [
        'Waypoint',
        wp.id?.toString() ?? '',
        wp.name,
        wp.category,
        wp.description ?? '',
        wp.latitude.toString(),
        wp.longitude.toString(),
        wp.altitude?.toString() ?? '',
        wp.accuracy?.toString() ?? '',
        '',
        '',
        '',
        wp.createdAt.toIso8601String(),
        wkt,
        ...sortedAttrKeys.map((k) => wp.customAttributes[k]?.toString() ?? ''),
      ];
      buffer.writeln(row.map(_csvEscape).join(','));
    }

    // 4. Write Field Markings
    for (final fm in fieldMarkings) {
      final wkt = 'POINT(${fm.longitude} ${fm.latitude})';
      final row = [
        'FieldMarking',
        fm.id?.toString() ?? '',
        fm.title,
        fm.category,
        fm.note ?? '',
        fm.latitude.toString(),
        fm.longitude.toString(),
        fm.altitude?.toString() ?? '',
        fm.accuracy?.toString() ?? '',
        '',
        '',
        '',
        fm.createdAt.toIso8601String(),
        wkt,
        ...sortedAttrKeys.map((k) => fm.customAttributes[k]?.toString() ?? ''),
      ];
      buffer.writeln(row.map(_csvEscape).join(','));
    }

    // 5. Write Lines
    for (final line in lines) {
      final wktCoords = line.points.map((p) => '${p.longitude} ${p.latitude}').join(', ');
      final wkt = 'LINESTRING($wktCoords)';
      final centerLat = line.points.isNotEmpty ? line.points.first.latitude.toString() : '';
      final centerLon = line.points.isNotEmpty ? line.points.first.longitude.toString() : '';

      final row = [
        'Line',
        line.id?.toString() ?? '',
        line.name,
        line.category,
        line.description ?? '',
        centerLat,
        centerLon,
        '',
        '',
        line.lengthMeters.toString(),
        '',
        '',
        line.createdAt.toIso8601String(),
        wkt,
        ...sortedAttrKeys.map((k) => line.customAttributes[k]?.toString() ?? ''),
      ];
      buffer.writeln(row.map(_csvEscape).join(','));
    }

    // 6. Write Polygons
    for (final poly in polygons) {
      final pts = List<LatLng>.from(poly.points);
      if (pts.isNotEmpty && (pts.first.latitude != pts.last.latitude || pts.first.longitude != pts.last.longitude)) {
        pts.add(pts.first);
      }
      final wktCoords = pts.map((p) => '${p.longitude} ${p.latitude}').join(', ');
      final wkt = 'POLYGON(($wktCoords))';
      final center = poly.points.isNotEmpty ? poly.points.first : const LatLng(0, 0);

      final row = [
        'Polygon',
        poly.id?.toString() ?? '',
        poly.name,
        poly.category,
        poly.description ?? '',
        center.latitude.toString(),
        center.longitude.toString(),
        '',
        '',
        '',
        poly.areaSquareMeters.toString(),
        poly.perimeterMeters.toString(),
        poly.createdAt.toIso8601String(),
        wkt,
        ...sortedAttrKeys.map((k) => poly.customAttributes[k]?.toString() ?? ''),
      ];
      buffer.writeln(row.map(_csvEscape).join(','));
    }

    // 7. Write Tracks
    for (final trk in tracks) {
      if (trk.id == null) continue;
      final pts = trackPointsMap[trk.id!] ?? [];
      if (pts.length < 2) continue;

      final split = _splitTrack(pts, trk.events);
      final parts = split.segments.where((s) => s.length >= 2).toList();
      if (parts.isEmpty) continue;
      final wkt = 'MULTILINESTRING(${parts.map((part) => '(${part.map((p) => '${p.longitude} ${p.latitude}').join(', ')})').join(', ')})';
      final start = pts.first;

      final row = [
        'Track',
        trk.id.toString(),
        trk.name,
        'GPS Track',
        '',
        start.latitude.toString(),
        start.longitude.toString(),
        start.altitude?.toString() ?? '',
        '',
        trk.distance.toString(),
        '',
        '',
        trk.startTime.toIso8601String(),
        wkt,
        ...sortedAttrKeys.map((_) => ''),
      ];
      buffer.writeln(row.map(_csvEscape).join(','));

      var jedaNo = 0;
      for (final g in split.pauses) {
        jedaNo++;
        final start = g.pause?.start ?? g.from.timestamp;
        final end = g.pause?.end ?? g.to.timestamp;
        for (final row in [
          ['Jeda', 'Jeda $jedaNo', g.from, start],
          ['Lanjut', 'Lanjut $jedaNo', g.to, end],
        ]) {
          final pt = row[2] as TrackPoint;
          final when = row[3] as DateTime;
          final eventRow = [
            row[0] as String,
            trk.id.toString(),
            row[1] as String,
            trk.name,
            'Jeda ${start.toIso8601String()} - ${end.toIso8601String()} (${end.difference(start).inSeconds} detik)',
            pt.latitude.toString(),
            pt.longitude.toString(),
            pt.altitude?.toString() ?? '',
            '',
            '',
            '',
            '',
            when.toIso8601String(),
            'POINT(${pt.longitude} ${pt.latitude})',
            ...sortedAttrKeys.map((_) => ''),
          ];
          buffer.writeln(eventRow.map(_csvEscape).join(','));
        }
      }

      for (final g in split.signalGaps) {
        final gapRow = [
          'GpsGap',
          trk.id.toString(),
          'Sinyal GPS hilang',
          trk.name,
          '${g.from.timestamp.toIso8601String()} - ${g.to.timestamp.toIso8601String()} (${g.duration.inSeconds} detik)',
          g.from.latitude.toString(),
          g.from.longitude.toString(),
          '',
          '',
          g.distanceMeters.toStringAsFixed(1),
          '',
          '',
          g.from.timestamp.toIso8601String(),
          'LINESTRING(${g.from.longitude} ${g.from.latitude}, ${g.to.longitude} ${g.to.latitude})',
          ...sortedAttrKeys.map((_) => ''),
        ];
        buffer.writeln(gapRow.map(_csvEscape).join(','));
      }
    }

    return buffer.toString();
  }

  // ==========================================
  // HELPERS
  // ==========================================

  static TrackSegments _splitTrack(List<TrackPoint> points, [List<TrackEvent> events = const []]) =>
      TrackSegmenter.split(
        points.where((p) => p.isValidCoordinate && !p.isOutlier).toList(),
        events: events,
      );

  /// A track as line features for Shapefile / GeoPackage: one feature per
  /// continuous part, plus one "Sinyal GPS hilang" line per GPS gap
  /// (category GPS_GAP), so no fake straight line is exported.
  static List<GisFeature> _trackGisFeatures(Track track, List<TrackPoint> points) {
    final split = _splitTrack(points, track.events);
    final parts = split.segments.where((s) => s.length >= 2).toList();
    final out = <GisFeature>[];
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      var length = 0.0;
      for (var j = 1; j < part.length; j++) {
        length += TrackSegmenter.distance(part[j - 1], part[j]);
      }
      out.add(LineGisFeature.fromLine(LineFeature(
        id: track.id,
        projectId: track.projectId,
        name: parts.length > 1 ? '${track.name} (bagian ${i + 1}/${parts.length})' : track.name,
        category: 'TRACK',
        points: [for (final p in part) LatLng(p.latitude, p.longitude)],
        lengthMeters: parts.length > 1 ? length : track.distance,
        createdAt: track.startTime,
        customAttributes: {
          'feature_type': 'Track',
          if (track.id != null) 'track_id': track.id,
          'start_time': track.startTime.toUtc().toIso8601String(),
          if (track.endTime != null) 'end_time': track.endTime!.toUtc().toIso8601String(),
          'distance_m': track.distance,
          'duration_s': track.duration.inSeconds,
          'segment': i + 1,
          'segments': parts.length,
          'low_q_pts': part.where((p) => p.isLowQuality).length,
          'gps_gaps': split.signalGaps.length,
          'gps_gap_s': split.totalGapDuration.inSeconds,
          'jeda': split.pauses.length,
          'jeda_s': split.totalPauseDuration.inSeconds,
        },
      )));
    }
    // Jeda: line from the Jeda spot to the Lanjut spot (category JEDA).
    var jedaNo = 0;
    for (final g in split.pauses) {
      jedaNo++;
      final start = g.pause?.start ?? g.from.timestamp;
      final end = g.pause?.end ?? g.to.timestamp;
      out.add(LineGisFeature.fromLine(LineFeature(
        projectId: track.projectId,
        name: 'Jeda $jedaNo',
        category: 'JEDA',
        points: g.line,
        lengthMeters: g.distanceMeters,
        createdAt: start,
        customAttributes: {
          'feature_type': 'Jeda',
          if (track.id != null) 'track_id': track.id,
          'track_name': track.name,
          'jeda_mulai': start.toUtc().toIso8601String(),
          'lanjut': end.toUtc().toIso8601String(),
          'jeda_s': end.difference(start).inSeconds,
        },
      )));
    }
    for (final g in split.signalGaps) {
      out.add(LineGisFeature.fromLine(LineFeature(
        projectId: track.projectId,
        name: 'Sinyal GPS hilang',
        category: 'GPS_GAP',
        points: g.line,
        lengthMeters: g.distanceMeters,
        createdAt: g.from.timestamp,
        customAttributes: {
          'feature_type': 'GpsGap',
          if (track.id != null) 'track_id': track.id,
          'track_name': track.name,
          'gap_start': g.from.timestamp.toUtc().toIso8601String(),
          'gap_end': g.to.timestamp.toUtc().toIso8601String(),
          'gap_s': g.duration.inSeconds,
        },
      )));
    }
    return out;
  }

  static void _writeKmlExtendedData(StringBuffer buffer, Map<String, dynamic> data) {
    if (data.isEmpty) return;
    buffer.writeln('        <ExtendedData>');
    for (final entry in data.entries) {
      if (entry.value != null) {
        final valStr = entry.value.toString();
        buffer.writeln('          <Data name="${_escapeXml(entry.key)}">');
        buffer.writeln('            <value>${_escapeXml(valStr)}</value>');
        buffer.writeln('          </Data>');
      }
    }
    buffer.writeln('        </ExtendedData>');
  }

  /// Converts ARGB color integer (0xAARRGGBB) to KML color format (aabbggrr hex).
  static String _kmlColorFromARGB(int argb) {
    final a = (argb >> 24) & 0xFF;
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;

    final aHex = a.toRadixString(16).padLeft(2, '0');
    final bHex = b.toRadixString(16).padLeft(2, '0');
    final gHex = g.toRadixString(16).padLeft(2, '0');
    final rHex = r.toRadixString(16).padLeft(2, '0');

    return '$aHex$bHex$gHex$rHex';
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _csvEscape(String field) {
    if (field.contains(',') || field.contains('"') || field.contains('\n') || field.contains('\r')) {
      final escaped = field.replaceAll('"', '""');
      return '"$escaped"';
    }
    return field;
  }
}
