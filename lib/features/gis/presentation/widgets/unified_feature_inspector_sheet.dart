import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/main.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/dynamic_attribute.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/services/feature_conversion_service.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';
import 'package:geotrack/features/gis/presentation/widgets/attribute_editor_dialog.dart';

/// Consolidated, polymorphic inspector bottom sheet for examining details,
/// viewing/editing dynamic attributes, initiating geometry editing,
/// converting imported features, and navigation across all GIS feature types.
class UnifiedFeatureInspectorSheet extends ConsumerWidget {
  final GisFeature feature;

  const UnifiedFeatureInspectorSheet({
    super.key,
    required this.feature,
  });

  /// Opens the unified inspector for any polymorphic [GisFeature].
  static Future<void> show(BuildContext context, WidgetRef ref, GisFeature feature) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => UnifiedFeatureInspectorSheet(feature: feature),
    );
  }

  /// Convenience helper for Point features.
  static Future<void> showPoint(BuildContext context, WidgetRef ref, PointGisFeature pointFeature) {
    return show(context, ref, pointFeature);
  }

  /// Convenience helper for Line features.
  static Future<void> showLine(BuildContext context, WidgetRef ref, LineFeature line) {
    return show(context, ref, LineGisFeature.fromLine(line));
  }

  /// Convenience helper for Polygon features.
  static Future<void> showPolygon(BuildContext context, WidgetRef ref, PolygonFeature polygon) {
    return show(context, ref, PolygonGisFeature.fromPolygon(polygon));
  }

  /// Convenience helper for Waypoint points.
  static Future<void> showWaypoint(BuildContext context, WidgetRef ref, Waypoint waypoint) {
    return show(context, ref, PointGisFeature.fromWaypoint(waypoint));
  }

  /// Convenience helper for Field Marking points.
  static Future<void> showFieldMarking(
    BuildContext context,
    WidgetRef ref,
    FieldMarking marking,
  ) async {
    List<FieldMarkingPhoto> photos = const [];
    if (marking.id != null) {
      try {
        photos = await TrackDatabase.instance.getPhotosForMarking(marking.id!);
      } catch (e, stackTrace) {
        debugPrint(
          '[UnifiedFeatureInspectorSheet] Error loading photos for marking ${marking.id}: $e\n$stackTrace',
        );
      }
    }
    if (!context.mounted) return;
    return show(
      context,
      ref,
      PointGisFeature.fromFieldMarking(
        marking,
        photos: photos,
      ),
    );
  }

  /// Convenience helper for Imported Vector Polygons.
  static Future<void> showImportedVector({
    required BuildContext context,
    required WidgetRef ref,
    required ImportedMapLayer layer,
    required MapVectorPolygon item,
  }) {
    final importedFeature = ImportedGisFeature.fromVectorPolygon(
      layerId: layer.id.toString(),
      projectId: layer.projectId,
      polygonItem: item,
    );
    return show(context, ref, importedFeature);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dateFormat = DateFormat('dd MMM yyyy, HH:mm');
    final style = feature.style;
    final color = style.strokeColor;
    final isLine = feature.geometryType == GisGeometryType.lineString;
    final isPolygon = feature.geometryType == GisGeometryType.polygon;
    final isPoint = feature.geometryType == GisGeometryType.point;
    final isImported = feature.isImported;
    final customAttrs = Map<String, dynamic>.from(feature.customAttributes)
      ..removeWhere((k, _) => k == 'photos' || k.startsWith('_'));

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Drag Handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // 2. Header: Icon, Name, Category badge & Read-Only badge
              if (!isImported) ...[
          OutlinedButton.icon(
            onPressed: () => _focusFeatureOnMap(context, ref),
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text(
              'LIHAT DI PETA',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF047857),
              backgroundColor: const Color(0xFFECFDF5),
              side: const BorderSide(color: Color(0xFFA7F3D0)),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
                    ),
                    child: Icon(
                      _getFeatureIcon(),
                      color: color,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          feature.name,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        if (!isImported) ...[
          OutlinedButton.icon(
            onPressed: () => _focusFeatureOnMap(context, ref),
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text(
              'LIHAT DI PETA',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF047857),
              backgroundColor: const Color(0xFFECFDF5),
              side: const BorderSide(color: Color(0xFFA7F3D0)),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
                          children: [
                            if (feature.category != null && feature.category!.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  feature.category!.toUpperCase(),
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              _getGeometryLabel(),
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (isImported) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: const Text(
                                  'READ-ONLY',
                                  style: TextStyle(
                                    color: Color(0xFFB45309),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),
              const Divider(color: Color(0xFFE2E8F0), height: 1),
              const SizedBox(height: 14),

              // 3. Geometry / Metrics Section
              _buildMetricsSection(isPoint, isLine, isPolygon, isImported),

              // 4. Photos Section (Point features with photos)
              if (isPoint) _buildPhotosSection(context),

              // 5. Description / Notes Section if present
              if (feature.description != null && feature.description!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CATATAN / DESKRIPSI',
                        style: TextStyle(
                          fontSize: 10,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        feature.description!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF0F172A),
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 6. Dynamic Attributes Section
              const SizedBox(height: 14),
              _buildDynamicAttributesSection(context, ref, customAttrs, isImported),

              // 7. Timestamps (if native)
              if (!isImported) ...[
                const SizedBox(height: 14),
                Text(
                  'Dibuat: ${dateFormat.format(feature.createdAt)}${feature.updatedAt != null ? ' • Diedit: ${dateFormat.format(feature.updatedAt!)}' : ''}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],

              const SizedBox(height: 18),

              // 8. Action Buttons
              _buildActionButtons(context, ref, isPoint, isLine, isPolygon, isImported),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getFeatureIcon() {
    switch (feature.geometryType) {
      case GisGeometryType.point:
        return Icons.location_on_rounded;
      case GisGeometryType.lineString:
        return Icons.timeline_rounded;
      case GisGeometryType.polygon:
      case GisGeometryType.multiPolygon:
        return Icons.crop_square_rounded;
      case GisGeometryType.raster:
        return Icons.map_outlined;
    }
  }

  String _getGeometryLabel() {
    switch (feature.geometryType) {
      case GisGeometryType.point:
        return 'Fitur Titik (Point)';
      case GisGeometryType.lineString:
        return 'Fitur Garis (Polyline)';
      case GisGeometryType.polygon:
      case GisGeometryType.multiPolygon:
        return 'Fitur Poligon / Area';
      case GisGeometryType.raster:
        return 'Layer Raster';
    }
  }

  Widget _buildMetricsSection(bool isPoint, bool isLine, bool isPolygon, bool isImported) {
    if (isPoint) {
      final pointFeat = feature as PointGisFeature;
      return Row(
        children: [
          Expanded(
            child: _buildMetricCard(
              label: 'KOORDINAT',
              value: '${pointFeat.latitude.toStringAsFixed(6)}, ${pointFeat.longitude.toStringAsFixed(6)}',
              icon: Icons.my_location_rounded,
              accentColor: const Color(0xFF10B981),
            ),
          ),
          if (pointFeat.altitude != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricCard(
                label: 'ELEVASI',
                value: '${pointFeat.altitude!.toStringAsFixed(1)} m',
                icon: Icons.height_rounded,
                accentColor: const Color(0xFFF59E0B),
              ),
            ),
          ],
        ],
      );
    } else if (isLine) {
      final lineFeat = feature as LineGisFeature;
      return Row(
        children: [
          Expanded(
            child: _buildMetricCard(
              label: 'PANJANG TOTAL',
              value: lineFeat.underlyingLine.formattedLength,
              icon: Icons.straighten_rounded,
              accentColor: const Color(0xFF10B981),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMetricCard(
              label: 'JUMLAH VERTEX',
              value: '${lineFeat.coordinates.length} Titik',
              icon: Icons.grain_rounded,
              accentColor: const Color(0xFFF59E0B),
            ),
          ),
        ],
      );
    } else if (isPolygon) {
      if (feature is PolygonGisFeature) {
        final polyFeat = feature as PolygonGisFeature;
        return Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                label: 'LUAS AREA',
                value: polyFeat.underlyingPolygon.formattedArea,
                icon: Icons.aspect_ratio_rounded,
                accentColor: const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricCard(
                label: 'KELILING',
                value: polyFeat.underlyingPolygon.formattedPerimeter,
                icon: Icons.square_foot_rounded,
                accentColor: const Color(0xFF0284C7),
              ),
            ),
          ],
        );
      } else {
        return Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                label: 'VERTEX',
                value: '${feature.coordinates.length} Titik',
                icon: Icons.grain_rounded,
                accentColor: const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricCard(
                label: 'ATRIBUT IMPOR',
                value: '${feature.customAttributes.length} Properti',
                icon: Icons.table_chart_outlined,
                accentColor: const Color(0xFFF59E0B),
              ),
            ),
          ],
        );
      }
    }
    return const SizedBox.shrink();
  }

  Widget _buildPhotosSection(BuildContext context) {
    final pointFeat = feature as PointGisFeature;
    if (pointFeat.photos.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'FOTO LAPANGAN (${pointFeat.photos.length})',
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 72,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: pointFeat.photos.length,
            itemBuilder: (ctx, i) {
              final photo = pointFeat.photos[i];
              final file = File(photo.filePath);
              final exists = file.existsSync();

              return GestureDetector(
                onTap: () {
                  PhotoViewerDialog.show(
                    context,
                    photo: photo,
                  );
                },
                child: Container(
                  width: 72,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: exists
                        ? Image.file(file, fit: BoxFit.cover)
                        : const Center(
                            child: Icon(Icons.broken_image_outlined, size: 24, color: Color(0xFF94A3B8)),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDynamicAttributesSection(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> customAttrs,
    bool isImported,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isImported) ...[
          OutlinedButton.icon(
            onPressed: () => _focusFeatureOnMap(context, ref),
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text(
              'LIHAT DI PETA',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF047857),
              backgroundColor: const Color(0xFFECFDF5),
              side: const BorderSide(color: Color(0xFFA7F3D0)),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (!isImported) ...[
          OutlinedButton.icon(
            onPressed: () => _focusFeatureOnMap(context, ref),
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text(
              'LIHAT DI PETA',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF047857),
              backgroundColor: const Color(0xFFECFDF5),
              side: const BorderSide(color: Color(0xFFA7F3D0)),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 14, color: Color(0xFF10B981)),
                  const SizedBox(width: 6),
                  Text(
                    isImported ? 'PROPERTI LAYER IMPOR' : 'ATRIBUT DINAMIS',
                    style: const TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              if (!isImported)
                InkWell(
                  onTap: () => _openAttributeEditor(context, ref),
                  borderRadius: BorderRadius.circular(4),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      children: [
                        Icon(Icons.edit_note_rounded, size: 14, color: Color(0xFF0284C7)),
                        SizedBox(width: 4),
                        Text(
                          'Kelola',
                          style: TextStyle(
                            color: Color(0xFF0284C7),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (customAttrs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: Text(
                  isImported
                      ? 'Tidak ada properti tambahan pada fitur ini.'
                      : 'Belum ada atribut kustom. Tekan "Kelola" untuk menambahkan.',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            Column(
              children: customAttrs.entries.map((entry) {
                final inferredType = isImported
                    ? AttributeType.text
                    : DynamicAttributeValidator.inferType(entry.value);
                final formattedVal = isImported
                    ? entry.value.toString()
                    : DynamicAttributeValidator.formatValue(entry.value, inferredType);

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        margin: const EdgeInsets.only(top: 1, right: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          inferredType.name.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 8,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          entry.key,
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const Text(': ', style: TextStyle(color: Color(0xFF94A3B8))),
                      Expanded(
                        flex: 3,
                        child: Text(
                          formattedVal,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    WidgetRef ref,
    bool isPoint,
    bool isLine,
    bool isPolygon,
    bool isImported,
  ) {
    return Column(
      children: [
        if (isImported && feature is ImportedGisFeature) ...[
          // CONVERT TO NATIVE FEATURE BUTTON (Phase 3D Hard Requirement #3)
          ElevatedButton.icon(
            onPressed: () => _handleConvertToNative(context, ref, feature as ImportedGisFeature),
            icon: const Icon(Icons.transform, size: 18),
            label: const Text(
              'KONVERSI KE FITUR NATIVE',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (!isImported) ...[
          OutlinedButton.icon(
            onPressed: () => _focusFeatureOnMap(context, ref),
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text(
              'LIHAT DI PETA',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF047857),
              backgroundColor: const Color(0xFFECFDF5),
              side: const BorderSide(color: Color(0xFFA7F3D0)),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF64748B),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: const Text(
                  'TUTUP',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ),
            if (!isImported) ...[
              const SizedBox(width: 8),
              if (isPoint) ...[
                // Point Navigation Button
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _startPointNavigation(context, ref),
                    icon: const Icon(Icons.navigation, size: 16),
                    label: const Text('NAVIGASI', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _openAttributeEditor(context, ref),
                    icon: const Icon(Icons.edit_note_rounded, size: 16),
                    label: const Text('ATRIBUT', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ] else if (isLine || isPolygon) ...[
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      if (isLine && feature is LineGisFeature) {
                        ref.read(geometryEditorProvider.notifier).startEditingLine(
                              (feature as LineGisFeature).underlyingLine,
                            );
                      } else if (isPolygon && feature is PolygonGisFeature) {
                        ref.read(geometryEditorProvider.notifier).startEditingPolygon(
                              (feature as PolygonGisFeature).underlyingPolygon,
                            );
                      }
                    },
                    icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
                    label: const Text(
                      'EDIT GEOMETRI',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ],
    );
  }

  void _openAttributeEditor(BuildContext context, WidgetRef ref) {
    Navigator.pop(context);
    AttributeEditorDialog.show(
      context,
      feature: feature,
    );
  }

  Future<void> _focusFeatureOnMap(BuildContext context, WidgetRef ref) async {
    LayerItemType? itemType;
    int? itemId;
    LatLngBounds? bounds;
    double maxZoom = 18.0;

    final feat = feature;
    if (feat is PointGisFeature) {
      if (feat.isWaypoint) {
        itemType = LayerItemType.waypoint;
        itemId = feat.underlyingWaypoint?.id;
      } else {
        itemType = LayerItemType.fieldMarking;
        itemId = feat.underlyingFieldMarking?.id;
      }
      final pt = LatLng(feat.latitude, feat.longitude);
      bounds = LatLngBounds(pt, pt);
      maxZoom = 17.5;
    } else if (feat is LineGisFeature) {
      itemType = LayerItemType.line;
      itemId = feat.underlyingLine.id;
      if (feat.coordinates.isNotEmpty) {
        bounds = LatLngBounds.fromPoints(feat.coordinates);
      }
    } else if (feat is PolygonGisFeature) {
      itemType = LayerItemType.area;
      itemId = feat.underlyingPolygon.id;
      if (feat.coordinates.isNotEmpty) {
        bounds = LatLngBounds.fromPoints(feat.coordinates);
      }
    }

    if (itemType != null && itemId != null) {
      ref.read(layerManagerProvider.notifier).focusExclusiveItem(itemType, itemId);
      await ref.read(importedLayersProvider.notifier).setAllLayersVisibility(false);
    }
    ref.read(selectedTrackProvider.notifier).state = null;
    if (bounds != null) {
      triggerMapFocusBounds(ref, bounds, maxZoom: maxZoom);
    }
    ref.read(navigationTabIndexProvider.notifier).state = 0;
    if (context.mounted) {
      Navigator.pop(context);
    }
  }

  void _startPointNavigation(BuildContext context, WidgetRef ref) {
    if (feature is! PointGisFeature) return;
    final pointFeat = feature as PointGisFeature;
    final target = NavigationTarget(
      id: pointFeat.id.toString(),
      title: pointFeat.name,
      latitude: pointFeat.latitude,
      longitude: pointFeat.longitude,
      sourceType: NavigationTargetType.waypoint,
    );

    ref.read(navigationSessionProvider.notifier).startNavigation(target);
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF0284C7),
        content: Text('Memulai navigasi ke "${pointFeat.name}"'),
      ),
    );
  }

  Future<void> _handleConvertToNative(BuildContext context, WidgetRef ref, ImportedGisFeature imported) async {
    final activeProjectId = ref.read(activeProjectIdProvider);
    final service = FeatureConversionService();

    try {
      final nativeFeature = await service.convertFeature(
        importedFeature: imported,
        projectId: activeProjectId,
      );

      // Invalidate providers
      ref.invalidate(areasProvider);
      ref.invalidate(linesProvider);
      ref.invalidate(fieldMarkingsProvider);
      ref.invalidate(waypointsProvider);

      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF059669),
            content: Text('Berhasil mengonversi "${nativeFeature.name}" ke fitur native!'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text('Gagal konversi: $e'),
          ),
        );
      }
    }
  }

  Widget _buildMetricCard({
    required String label,
    required String value,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
