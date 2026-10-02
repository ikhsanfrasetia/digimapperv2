import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/gis_feature.dart';

/// Type classification for a spatial snap target.
enum SnapTargetType {
  /// Snapped directly to an existing geometry vertex.
  vertex,

  /// Snapped orthogonally onto an existing linear edge/segment.
  edge,
}

/// Immutable result object encapsulating a successful snap decision.
class SnapResult {
  /// The resulting WGS84 coordinate after applying snapping.
  final LatLng snappedPoint;

  /// Whether the snap target is a vertex or an edge.
  final SnapTargetType type;

  /// The target feature that attracted the snap, if known.
  final GisFeature? targetFeature;

  /// Unique identifier of the target feature.
  final String? targetFeatureId;

  /// The original target vertex coordinate (only when type == vertex).
  final LatLng? targetVertex;

  /// The original target segment endpoints (only when type == edge).
  final (LatLng, LatLng)? targetSegment;

  /// Perpendicular distance in screen pixels from pointer to snap target.
  final double distancePixels;

  const SnapResult({
    required this.snappedPoint,
    required this.type,
    this.targetFeature,
    this.targetFeatureId,
    this.targetVertex,
    this.targetSegment,
    required this.distancePixels,
  });

  @override
  String toString() =>
      'SnapResult(type: ${type.name}, dist: ${distancePixels.toStringAsFixed(1)}px, point: $snappedPoint, targetId: $targetFeatureId)';
}

/// Core spatial snapping engine for DigiMapper.
///
/// Provides domain-agnostic, deterministic Vertex-to-Vertex and Vertex-to-Edge
/// spatial snapping in screen-space pixel coordinates with conversion to WGS84.
class SpatialSnapEngine {
  /// Default screen-space tolerance radius for vertex snapping (pixels).
  static const double defaultVertexTolerancePixels = 20.0;

  /// Default screen-space perpendicular tolerance for edge snapping (pixels).
  static const double defaultEdgeTolerancePixels = 16.0;

  /// Calculates perpendicular projection of a screen point [p] onto segment [a]-[b].
  static ({Offset projection, double t, double distance}) projectPointToSegmentPixels(
    Offset p,
    Offset a,
    Offset b,
  ) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final l2 = dx * dx + dy * dy;

    if (l2 == 0) {
      return (
        projection: a,
        t: 0.0,
        distance: (p - a).distance,
      );
    }

    final t = max(0.0, min(1.0, ((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / l2));
    final projection = Offset(a.dx + t * dx, a.dy + t * dy);
    final distance = (p - projection).distance;

    return (
      projection: projection,
      t: t,
      distance: distance,
    );
  }

  /// Evaluates spatial snapping against a collection of candidate GIS features.
  ///
  /// Enforces:
  /// 1. Project isolation (`projectId == activeProjectId`)
  /// 2. Self-exclusion (ignoring active vertex and adjacent neighbors)
  /// 3. Deterministic priority (Vertex > Edge > Shortest distance)
  /// 4. Screen-space tolerance evaluation converted to WGS84 `LatLng`
  static SnapResult? evaluateSnap({
    required Offset dragScreenOffset,
    required LatLng dragLatLng,
    required List<GisFeature> candidateFeatures,
    required MapCamera camera,
    required String activeProjectId,
    String? activeFeatureId,
    int? activeVertexIndex,
    List<LatLng>? workingPoints,
    bool isPolygon = false,
    double vertexTolerancePixels = defaultVertexTolerancePixels,
    double edgeTolerancePixels = defaultEdgeTolerancePixels,
  }) {
    SnapResult? bestVertexResult;
    SnapResult? bestEdgeResult;

    for (final feature in candidateFeatures) {
      // Rule: Strict Project Isolation
      if (feature.projectId.isNotEmpty &&
          feature.projectId != '00000000-0000-0000-0000-000000000001' &&
          activeProjectId.isNotEmpty &&
          activeProjectId != '00000000-0000-0000-0000-000000000001' &&
          feature.projectId != activeProjectId) {
        continue;
      }

      final isSameFeature = activeFeatureId != null &&
          (feature.id == activeFeatureId || feature.id == 'line_$activeFeatureId' || feature.id == 'poly_$activeFeatureId');

      final coords = isSameFeature && workingPoints != null ? workingPoints : feature.coordinates;
      if (coords.isEmpty) continue;

      final n = coords.length;

      // ── 1. VERTEX SNAPPING EVALUATION ──────────────────────────────
      for (int i = 0; i < n; i++) {
        // Self-exclusion rules when evaluating vertices of the active feature
        if (isSameFeature && activeVertexIndex != null) {
          // Exclude the dragged vertex itself
          if (i == activeVertexIndex) continue;

          // Exclude adjacent neighbors
          if (isPolygon) {
            final prev = (activeVertexIndex - 1 + n) % n;
            final next = (activeVertexIndex + 1) % n;
            if (i == prev || i == next) continue;
          } else {
            if (i == activeVertexIndex - 1 || i == activeVertexIndex + 1) continue;
          }
        }

        final vertex = coords[i];
        final vertexOffset = camera.latLngToScreenOffset(vertex);
        final dist = (dragScreenOffset - vertexOffset).distance;

        if (dist <= vertexTolerancePixels) {
          if (bestVertexResult == null || dist < bestVertexResult.distancePixels) {
            bestVertexResult = SnapResult(
              snappedPoint: vertex,
              type: SnapTargetType.vertex,
              targetFeature: feature,
              targetFeatureId: feature.id,
              targetVertex: vertex,
              distancePixels: dist,
            );
          }
        }
      }

      // ── 2. EDGE SNAPPING EVALUATION ────────────────────────────────
      if (n >= 2 && feature.geometryType != GisGeometryType.point) {
        final isPolyFeature = isSameFeature ? isPolygon : (feature.geometryType == GisGeometryType.polygon);
        final segmentCount = isPolyFeature ? n : n - 1;

        for (int i = 0; i < segmentCount; i++) {
          final p1 = coords[i];
          final p2 = coords[(i + 1) % n];

          // Self-exclusion rules for segments of the active feature
          if (isSameFeature && activeVertexIndex != null) {
            if (isPolygon) {
              final prevSeg = (activeVertexIndex - 1 + n) % n;
              final currSeg = activeVertexIndex % n;
              if (i == prevSeg || i == currSeg) continue;
            } else {
              if (i == activeVertexIndex - 1 || i == activeVertexIndex) continue;
            }
          }

          final aOffset = camera.latLngToScreenOffset(p1);
          final bOffset = camera.latLngToScreenOffset(p2);

          final proj = projectPointToSegmentPixels(dragScreenOffset, aOffset, bOffset);

          if (proj.distance <= edgeTolerancePixels) {
            final snappedGeo = camera.screenOffsetToLatLng(proj.projection);

            if (bestEdgeResult == null || proj.distance < bestEdgeResult.distancePixels) {
              bestEdgeResult = SnapResult(
                snappedPoint: snappedGeo,
                type: SnapTargetType.edge,
                targetFeature: feature,
                targetFeatureId: feature.id,
                targetSegment: (p1, p2),
                distancePixels: proj.distance,
              );
            }
          }
        }
      }
    }

    // ── 3. DETERMINISTIC PRIORITY RESOLUTION ──────────────────────────
    // Priority 1: Vertex Snapping
    if (bestVertexResult != null) {
      return bestVertexResult;
    }

    // Priority 2: Edge Snapping
    if (bestEdgeResult != null) {
      return bestEdgeResult;
    }

    return null;
  }
}
