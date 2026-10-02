import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../../map/domain/models/map_vector_features.dart';
import '../../models/gis_feature.dart';
import '../geojson_service.dart';
import 'gpkg_wkb_codec.dart';

/// Service coordinating OGC GeoPackage (.gpkg) standalone SQLite import and export.
class GeoPackageService {
  /// Ensures SQLite FFI databaseFactory is initialized on desktop platforms.
  static void _ensureDbFactory() {
    if (Platform.isWindows || Platform.isLinux) {
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// Imports an OGC GeoPackage file (.gpkg) and parses all feature tables into [MapVectorFeatures].
  static Future<MapVectorFeatures> importGpkg(String gpkgPath) async {
    final file = File(gpkgPath);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file GeoPackage (.gpkg) tidak ditemukan');
    }

    _ensureDbFactory();

    Database? db;
    try {
      db = await openDatabase(
        gpkgPath,
        readOnly: true,
        singleInstance: false,
      );

      // 1. Validate gpkg_contents table exists
      final contentsTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='gpkg_contents'",
      );
      if (contentsTable.isEmpty) {
        throw const FormatException('File bukan GeoPackage yang valid (tabel gpkg_contents tidak ditemukan)');
      }

      // 2. Discover feature tables
      final featureEntries = await db.rawQuery(
        "SELECT table_name, data_type, identifier, srs_id FROM gpkg_contents WHERE data_type = 'features'",
      );

      // Fallback: If no 'features' data_type, query all tables except gpkg_*
      List<String> targetTables = [];
      if (featureEntries.isNotEmpty) {
        targetTables = featureEntries.map((e) => e['table_name'] as String).toList();
      } else {
        final allTables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'gpkg_%' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'rtree_%'",
        );
        targetTables = allTables.map((e) => e['name'] as String).toList();
      }

      if (targetTables.isEmpty) {
        return const MapVectorFeatures.empty();
      }

      // 3. Inspect geometry column declarations if available
      final geomColMap = <String, String>{};
      final geomColExists = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='gpkg_geometry_columns'",
      );
      if (geomColExists.isNotEmpty) {
        final cols = await db.rawQuery(
          "SELECT table_name, column_name, geometry_type_name, srs_id FROM gpkg_geometry_columns",
        );
        for (final row in cols) {
          final tName = row['table_name'] as String?;
          final cName = row['column_name'] as String?;
          if (tName != null && cName != null) {
            geomColMap[tName] = cName;
          }
        }
      }

      final markers = <Marker>[];
      final polylines = <Polyline>[];
      final polygons = <Polygon>[];
      final labels = <Marker>[];
      final polygonItems = <MapVectorPolygon>[];

      // 4. Read features from each table
      for (final tableName in targetTables) {
        final tableInfo = await db.rawQuery("PRAGMA table_info('$tableName')");
        if (tableInfo.isEmpty) continue;

        String? geomColumn = geomColMap[tableName];
        if (geomColumn == null) {
          // Detect blob or geometry named column
          for (final col in tableInfo) {
            final colName = (col['name'] as String?)?.toLowerCase() ?? '';
            final colType = (col['type'] as String?)?.toUpperCase() ?? '';
            if (colName == 'geom' || colName == 'geometry' || colName == 'shape' || colType.contains('BLOB') || colType.contains('GEOMETRY')) {
              geomColumn = col['name'] as String;
              break;
            }
          }
        }

        if (geomColumn == null) continue;

        final rows = await db.query(tableName);
        for (final row in rows) {
          final rawGeom = row[geomColumn];
          if (rawGeom == null) continue;

          final Uint8List geomBytes;
          if (rawGeom is Uint8List) {
            geomBytes = rawGeom;
          } else if (rawGeom is List<int>) {
            geomBytes = Uint8List.fromList(rawGeom);
          } else {
            continue;
          }

          final props = <String, dynamic>{};
          for (final entry in row.entries) {
            if (entry.key != geomColumn) {
              props[entry.key] = entry.value;
            }
          }

          final featureName = props['name']?.toString() ??
              props['NAME']?.toString() ??
              props['label']?.toString() ??
              props['identifier']?.toString() ??
              'Feature ${row['fid'] ?? row['id'] ?? ''}';

          final blockLabel = GeoJsonService.extractBlockLabel(props) ??
              (featureName != '-' ? featureName : null);

          try {
            final geom = GpkgWkbCodec.decodeGpkgBlob(geomBytes);

            if (geom.isPoint && (geom.point != null || (geom.points != null && geom.points!.isNotEmpty))) {
              final pts = geom.points ?? [geom.point!];
              for (final pt in pts) {
                markers.add(Marker(
                  point: pt,
                  width: 36,
                  height: 36,
                  child: Tooltip(
                    message: featureName,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blueAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2)),
                        ],
                      ),
                      child: const Icon(Icons.location_on, color: Colors.white, size: 18),
                    ),
                  ),
                ));
              }
            } else if (geom.isLine) {
              final parts = geom.multiParts ?? (geom.points != null ? [geom.points!] : <List<LatLng>>[]);
              for (final linePts in parts) {
                if (linePts.length >= 2) {
                  polylines.add(Polyline(
                    points: linePts,
                    color: const Color(0xFFE53935),
                    strokeWidth: 3.0,
                  ));
                }
              }
            } else if (geom.isPolygon) {
              final rings = geom.polygonRings ?? geom.multiParts ?? (geom.points != null ? [geom.points!] : <List<LatLng>>[]);
              for (final ring in rings) {
                if (ring.length >= 3) {
                  final poly = Polygon(
                    points: ring,
                    color: const Color(0x3300BCD4),
                    borderColor: const Color(0xFF00BCD4),
                    borderStrokeWidth: 2.5,
                  );
                  polygons.add(poly);

                  final centroid = GeoJsonService.computeCentroid(ring);
                  polygonItems.add(MapVectorPolygon(
                    polygon: poly,
                    centroid: centroid,
                    label: blockLabel,
                    properties: props,
                    sourceFillColor: const Color(0x3300BCD4),
                    sourceBorderColor: const Color(0xFF00BCD4),
                    sourceBorderWidth: 2.5,
                  ));

                  if (blockLabel != null && blockLabel.isNotEmpty && blockLabel != '-') {
                    labels.add(Marker(
                      point: centroid,
                      width: 80,
                      height: 28,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xE6101820),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.8), width: 1),
                            boxShadow: const [
                              BoxShadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 1)),
                            ],
                          ),
                          child: Text(
                            blockLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 10,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ));
                  }
                }
              }
            }
          } catch (e) {
            debugPrint('[GeoPackageService] Error parsing geometry in $tableName: $e');
          }
        }
      }

      return MapVectorFeatures(
        markers: markers,
        polylines: polylines,
        polygons: polygons,
        labels: labels,
        polygonItems: polygonItems,
      );
    } finally {
      if (db != null && db.isOpen) {
        await db.close();
      }
    }
  }

  /// Exports a list of [GisFeature] items into a standalone OGC GeoPackage (.gpkg) file.
  static Future<File> exportFeaturesToGpkg({
    required List<GisFeature> features,
    required String targetGpkgPath,
    String? projectName,
  }) async {
    _ensureDbFactory();

    final targetFile = File(targetGpkgPath);
    if (targetFile.existsSync()) {
      await targetFile.delete();
    }
    await targetFile.parent.create(recursive: true);

    final db = await openDatabase(targetGpkgPath, version: 1);

    try {
      // 1. Create standard OGC GeoPackage metadata tables
      await db.execute('''
        CREATE TABLE gpkg_spatial_ref_sys (
          srs_name TEXT NOT NULL,
          srs_id INTEGER NOT NULL PRIMARY KEY,
          organization TEXT NOT NULL,
          organization_coordsys_id INTEGER NOT NULL,
          definition TEXT NOT NULL,
          description TEXT
        );
      ''');

      await db.execute('''
        CREATE TABLE gpkg_contents (
          table_name TEXT NOT NULL PRIMARY KEY,
          data_type TEXT NOT NULL,
          identifier TEXT UNIQUE,
          description TEXT DEFAULT '',
          last_change DATETIME NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
          min_x DOUBLE,
          min_y DOUBLE,
          max_x DOUBLE,
          max_y DOUBLE,
          srs_id INTEGER,
          CONSTRAINT fk_gc_r_srs_id FOREIGN KEY (srs_id) REFERENCES gpkg_spatial_ref_sys(srs_id)
        );
      ''');

      await db.execute('''
        CREATE TABLE gpkg_geometry_columns (
          table_name TEXT NOT NULL,
          column_name TEXT NOT NULL,
          geometry_type_name TEXT NOT NULL,
          srs_id INTEGER NOT NULL,
          z TINYINT NOT NULL,
          m TINYINT NOT NULL,
          CONSTRAINT pk_geom_cols PRIMARY KEY (table_name, column_name),
          CONSTRAINT fk_gc_tn FOREIGN KEY (table_name) REFERENCES gpkg_contents(table_name),
          CONSTRAINT fk_gc_srs FOREIGN KEY (srs_id) REFERENCES gpkg_spatial_ref_sys(srs_id)
        );
      ''');

      // Populate standard SRS records (WGS84 EPSG:4326 + undefined)
      await db.insert('gpkg_spatial_ref_sys', {
        'srs_name': 'WGS 84',
        'srs_id': 4326,
        'organization': 'EPSG',
        'organization_coordsys_id': 4326,
        'definition': 'GEOGCS["WGS 84",DATUM["WGS_1984",SPHEROID["WGS 84",6378137,298.257223563,AUTHORITY["EPSG","7030"]],AUTHORITY["EPSG","6326"]],PRIMEM["Greenwich",0,AUTHORITY["EPSG","8901"]],UNIT["degree",0.0174532925199433,AUTHORITY["EPSG","9122"]],AUTHORITY["EPSG","4326"]]',
        'description': 'WGS 84 geographic coordinate system',
      });

      await db.insert('gpkg_spatial_ref_sys', {
        'srs_name': 'Undefined geographic SRS',
        'srs_id': 0,
        'organization': 'NONE',
        'organization_coordsys_id': 0,
        'definition': 'undefined',
        'description': 'undefined geographic coordinate reference system',
      });

      // Group features by geometry type
      final points = <PointGisFeature>[];
      final lines = <LineGisFeature>[];
      final polygons = <PolygonGisFeature>[];

      for (final feat in features) {
        if (feat is PointGisFeature) {
          points.add(feat);
        } else if (feat is LineGisFeature) {
          lines.add(feat);
        } else if (feat is PolygonGisFeature) {
          polygons.add(feat);
        }
      }

      // ── 2. CREATE AND POPULATE POINTS TABLE ───────────────────────
      if (points.isNotEmpty) {
        await _exportPointTable(db, points, projectName);
      }

      // ── 3. CREATE AND POPULATE LINES TABLE ────────────────────────
      if (lines.isNotEmpty) {
        await _exportLineTable(db, lines, projectName);
      }

      // ── 4. CREATE AND POPULATE POLYGONS TABLE ─────────────────────
      if (polygons.isNotEmpty) {
        await _exportPolygonTable(db, polygons, projectName);
      }

      // If empty feature set, create an empty feature table
      if (points.isEmpty && lines.isEmpty && polygons.isEmpty) {
        await _createEmptyTable(db, 'features', 'POINT');
      }

      return targetFile;
    } finally {
      if (db.isOpen) {
        await db.close();
      }
    }
  }

  static Future<void> _exportPointTable(
    Database db,
    List<PointGisFeature> points,
    String? projectName,
  ) async {
    const tableName = 'points';
    final dynamicKeys = _collectDynamicKeys(points);

    // Build column definitions
    final colDefs = <String>[
      'fid INTEGER PRIMARY KEY AUTOINCREMENT',
      'geom BLOB NOT NULL',
      'name TEXT',
      'category TEXT',
      'description TEXT',
      'latitude DOUBLE',
      'longitude DOUBLE',
    ];
    for (final k in dynamicKeys) {
      colDefs.add('"${_sanitizeCol(k)}" TEXT');
    }

    await db.execute('CREATE TABLE $tableName (${colDefs.join(', ')});');

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;

    final batch = db.batch();
    for (final p in points) {
      final pt = p.point;
      minX = pt.longitude < minX ? pt.longitude : minX;
      minY = pt.latitude < minY ? pt.latitude : minY;
      maxX = pt.longitude > maxX ? pt.longitude : maxX;
      maxY = pt.latitude > maxY ? pt.latitude : maxY;

      final blob = GpkgWkbCodec.encodePointBlob(pt);
      final row = <String, dynamic>{
        'geom': blob,
        'name': p.name,
        'category': p.category,
        'description': p.description ?? '',
        'latitude': pt.latitude,
        'longitude': pt.longitude,
      };

      for (final k in dynamicKeys) {
        final val = p.dynamicAttributes[k];
        row[_sanitizeCol(k)] = val?.toString();
      }

      batch.insert(tableName, row);
    }
    await batch.commit(noResult: true);

    // Register in metadata tables
    await db.insert('gpkg_contents', {
      'table_name': tableName,
      'data_type': 'features',
      'identifier': tableName,
      'description': 'Exported Point features from ${projectName ?? 'DigiMapper'}',
      'srs_id': 4326,
      'min_x': minX.isFinite ? minX : 0.0,
      'min_y': minY.isFinite ? minY : 0.0,
      'max_x': maxX.isFinite ? maxX : 0.0,
      'max_y': maxY.isFinite ? maxY : 0.0,
    });

    await db.insert('gpkg_geometry_columns', {
      'table_name': tableName,
      'column_name': 'geom',
      'geometry_type_name': 'POINT',
      'srs_id': 4326,
      'z': 0,
      'm': 0,
    });
  }

  static Future<void> _exportLineTable(
    Database db,
    List<LineGisFeature> lines,
    String? projectName,
  ) async {
    const tableName = 'lines';
    final dynamicKeys = _collectDynamicKeys(lines);

    final colDefs = <String>[
      'fid INTEGER PRIMARY KEY AUTOINCREMENT',
      'geom BLOB NOT NULL',
      'name TEXT',
      'category TEXT',
      'description TEXT',
      'length_meters DOUBLE',
    ];
    for (final k in dynamicKeys) {
      colDefs.add('"${_sanitizeCol(k)}" TEXT');
    }

    await db.execute('CREATE TABLE $tableName (${colDefs.join(', ')});');

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;

    final batch = db.batch();
    for (final l in lines) {
      if (l.points.length < 2) continue;
      for (final pt in l.points) {
        minX = pt.longitude < minX ? pt.longitude : minX;
        minY = pt.latitude < minY ? pt.latitude : minY;
        maxX = pt.longitude > maxX ? pt.longitude : maxX;
        maxY = pt.latitude > maxY ? pt.latitude : maxY;
      }

      final blob = GpkgWkbCodec.encodeLineStringBlob(l.points);
      final row = <String, dynamic>{
        'geom': blob,
        'name': l.name,
        'category': l.category,
        'description': l.description ?? '',
        'length_meters': l.lengthMeters,
      };

      for (final k in dynamicKeys) {
        final val = l.dynamicAttributes[k];
        row[_sanitizeCol(k)] = val?.toString();
      }

      batch.insert(tableName, row);
    }
    await batch.commit(noResult: true);

    await db.insert('gpkg_contents', {
      'table_name': tableName,
      'data_type': 'features',
      'identifier': tableName,
      'description': 'Exported Line features from ${projectName ?? 'DigiMapper'}',
      'srs_id': 4326,
      'min_x': minX.isFinite ? minX : 0.0,
      'min_y': minY.isFinite ? minY : 0.0,
      'max_x': maxX.isFinite ? maxX : 0.0,
      'max_y': maxY.isFinite ? maxY : 0.0,
    });

    await db.insert('gpkg_geometry_columns', {
      'table_name': tableName,
      'column_name': 'geom',
      'geometry_type_name': 'LINESTRING',
      'srs_id': 4326,
      'z': 0,
      'm': 0,
    });
  }

  static Future<void> _exportPolygonTable(
    Database db,
    List<PolygonGisFeature> polygons,
    String? projectName,
  ) async {
    const tableName = 'polygons';
    final dynamicKeys = _collectDynamicKeys(polygons);

    final colDefs = <String>[
      'fid INTEGER PRIMARY KEY AUTOINCREMENT',
      'geom BLOB NOT NULL',
      'name TEXT',
      'category TEXT',
      'description TEXT',
      'area_hectares DOUBLE',
    ];
    for (final k in dynamicKeys) {
      colDefs.add('"${_sanitizeCol(k)}" TEXT');
    }

    await db.execute('CREATE TABLE $tableName (${colDefs.join(', ')});');

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;

    final batch = db.batch();
    for (final p in polygons) {
      if (p.points.length < 3) continue;
      for (final pt in p.points) {
        minX = pt.longitude < minX ? pt.longitude : minX;
        minY = pt.latitude < minY ? pt.latitude : minY;
        maxX = pt.longitude > maxX ? pt.longitude : maxX;
        maxY = pt.latitude > maxY ? pt.latitude : maxY;
      }

      final blob = GpkgWkbCodec.encodePolygonBlob(p.points);
      final row = <String, dynamic>{
        'geom': blob,
        'name': p.name,
        'category': p.category,
        'description': p.description ?? '',
        'area_hectares': p.areaHectares,
      };

      for (final k in dynamicKeys) {
        final val = p.dynamicAttributes[k];
        row[_sanitizeCol(k)] = val?.toString();
      }

      batch.insert(tableName, row);
    }
    await batch.commit(noResult: true);

    await db.insert('gpkg_contents', {
      'table_name': tableName,
      'data_type': 'features',
      'identifier': tableName,
      'description': 'Exported Polygon features from ${projectName ?? 'DigiMapper'}',
      'srs_id': 4326,
      'min_x': minX.isFinite ? minX : 0.0,
      'min_y': minY.isFinite ? minY : 0.0,
      'max_x': maxX.isFinite ? maxX : 0.0,
      'max_y': maxY.isFinite ? maxY : 0.0,
    });

    await db.insert('gpkg_geometry_columns', {
      'table_name': tableName,
      'column_name': 'geom',
      'geometry_type_name': 'POLYGON',
      'srs_id': 4326,
      'z': 0,
      'm': 0,
    });
  }

  static Future<void> _createEmptyTable(Database db, String tableName, String geomType) async {
    await db.execute('''
      CREATE TABLE $tableName (
        fid INTEGER PRIMARY KEY AUTOINCREMENT,
        geom BLOB NOT NULL,
        name TEXT
      );
    ''');
    await db.insert('gpkg_contents', {
      'table_name': tableName,
      'data_type': 'features',
      'identifier': tableName,
      'srs_id': 4326,
      'min_x': 0.0,
      'min_y': 0.0,
      'max_x': 0.0,
      'max_y': 0.0,
    });
    await db.insert('gpkg_geometry_columns', {
      'table_name': tableName,
      'column_name': 'geom',
      'geometry_type_name': geomType,
      'srs_id': 4326,
      'z': 0,
      'm': 0,
    });
  }

  static Set<String> _collectDynamicKeys(List<GisFeature> features) {
    final keys = <String>{};
    for (final feat in features) {
      keys.addAll(feat.dynamicAttributes.keys);
    }
    return keys;
  }

  static String _sanitizeCol(String col) {
    return col.replaceAll(RegExp(r'[^\w]'), '_');
  }
}
