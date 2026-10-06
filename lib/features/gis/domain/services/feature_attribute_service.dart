import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

/// Service responsible for managing dynamic custom attribute persistence
/// with strict project workspace isolation.
class FeatureAttributeService {
  final TrackDatabase _db;

  FeatureAttributeService([TrackDatabase? db]) : _db = db ?? TrackDatabase.instance;

  /// Saves updated custom dynamic attributes for any native [GisFeature].
  ///
  /// Enforces project isolation against [activeProjectId].
  /// Throws [StateError] if trying to mutate imported (read-only) features
  /// or if feature belongs to a different project.
  Future<void> saveAttributes({
    required dynamic ref,
    required GisFeature feature,
    required Map<String, dynamic> newCustomAttributes,
  }) async {
    if (feature.isImported) {
      throw StateError('Fitur impor bersifat Read-Only dan tidak dapat diubah atributnya.');
    }

    final activeProjectId = ref.read(activeProjectIdProvider);
    if (feature.projectId.isNotEmpty && feature.projectId != activeProjectId) {
      throw StateError('Fitur berada di luar Proyek Aktif saat ini ($activeProjectId).');
    }

    final now = DateTime.now();

    if (feature is PointGisFeature) {
      if (feature.isWaypoint && feature.underlyingWaypoint != null) {
        final wp = feature.underlyingWaypoint!;
        final mergedAttributes = Map<String, dynamic>.from(newCustomAttributes);
        if (wp.customAttributes.containsKey('photos') && !mergedAttributes.containsKey('photos')) {
          mergedAttributes['photos'] = wp.customAttributes['photos'];
        }
        final updated = wp.copyWith(
          customAttributes: mergedAttributes,
          updatedAt: now,
        );
        await _db.updateWaypointScoped(updated, activeProjectId);
        ref.invalidate(waypointsProvider);
        return;
      } else if (feature.isFieldMarking && feature.underlyingFieldMarking != null) {
        final fm = feature.underlyingFieldMarking!;
        final mergedAttributes = Map<String, dynamic>.from(newCustomAttributes);
        if (fm.customAttributes.containsKey('photos') && !mergedAttributes.containsKey('photos')) {
          mergedAttributes['photos'] = fm.customAttributes['photos'];
        }
        final updated = fm.copyWith(
          customAttributes: mergedAttributes,
          updatedAt: now,
        );
        await _db.updateFieldMarkingScoped(updated, activeProjectId);
        ref.invalidate(fieldMarkingsProvider);
        return;
      }
    } else if (feature is LineGisFeature) {
      final line = feature.underlyingLine;
      final updated = line.copyWith(
        customAttributes: newCustomAttributes,
        updatedAt: now,
      );
      await ref.read(linesProvider.notifier).updateLine(updated);
      return;
    } else if (feature is PolygonGisFeature) {
      final poly = feature.underlyingPolygon;
      final updated = poly.copyWith(
        customAttributes: newCustomAttributes,
        updatedAt: now,
      );
      await ref.read(areasProvider.notifier).updateArea(updated);
      return;
    }

    throw UnsupportedError('Tipe fitur ${feature.runtimeType} tidak didukung untuk perubahan atribut.');
  }
}

final featureAttributeServiceProvider = Provider<FeatureAttributeService>((ref) {
  return FeatureAttributeService();
});
