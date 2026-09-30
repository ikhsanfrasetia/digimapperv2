import 'detected_tree_box.dart';

/// Palm-specific detection result with frameId and side classification fields.
class PalmDetectionResult {
  final int classId;
  final String label; // 'palm_base' or 'palm_trunk'
  final double confidence;
  final NormalizedBoundingBox bbox;
  final DateTime timestamp;
  final int frameId;

  const PalmDetectionResult({
    required this.classId,
    required this.label,
    required this.confidence,
    required this.bbox,
    required this.timestamp,
    required this.frameId,
  });

  bool get isPalmBase => classId == 0;
  bool get isPalmTrunk => classId == 1;

  /// Horizontal center of the bounding box in normalized [0..1] coordinates.
  double get centerX => bbox.centroid.dx;

  Map<String, dynamic> toMap() {
    return {
      'classId': classId,
      'label': label,
      'confidence': confidence,
      'bbox': bbox.toMap(),
      'timestamp': timestamp.toIso8601String(),
      'frameId': frameId,
    };
  }

  @override
  String toString() =>
      'PalmDetectionResult($label #$classId: ${(confidence * 100).toStringAsFixed(1)}% frame=$frameId)';
}
