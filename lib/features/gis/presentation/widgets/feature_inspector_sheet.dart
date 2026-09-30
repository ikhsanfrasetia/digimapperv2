import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'unified_feature_inspector_sheet.dart';

/// Legacy / convenience wrapper for [UnifiedFeatureInspectorSheet].
class FeatureInspectorSheet extends ConsumerWidget {
  final LineFeature? line;
  final PolygonFeature? polygon;

  const FeatureInspectorSheet({
    super.key,
    this.line,
    this.polygon,
  }) : assert(line != null || polygon != null);

  static Future<void> showLine(BuildContext context, WidgetRef ref, LineFeature line) {
    return UnifiedFeatureInspectorSheet.showLine(context, ref, line);
  }

  static Future<void> showPolygon(BuildContext context, WidgetRef ref, PolygonFeature polygon) {
    return UnifiedFeatureInspectorSheet.showPolygon(context, ref, polygon);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feature = line != null
        ? LineGisFeature.fromLine(line!)
        : PolygonGisFeature.fromPolygon(polygon!);
    return UnifiedFeatureInspectorSheet(feature: feature);
  }
}
