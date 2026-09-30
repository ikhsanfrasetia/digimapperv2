import 'dart:ui';

/// Represents a normalized bounding box with coordinates in [0.0, 1.0].
class NormalizedBoundingBox {
  final double xmin;
  final double ymin;
  final double xmax;
  final double ymax;

  const NormalizedBoundingBox({
    required this.xmin,
    required this.ymin,
    required this.xmax,
    required this.ymax,
  })  : assert(xmin <= xmax, 'xmin ($xmin) must be <= xmax ($xmax)'),
        assert(ymin <= ymax, 'ymin ($ymin) must be <= ymax ($ymax)');

  double get width => (xmax - xmin).clamp(0.0, 1.0);
  double get height => (ymax - ymin).clamp(0.0, 1.0);
  double get area => width * height;

  Offset get centroid => Offset(
        (xmin + xmax) / 2.0,
        (ymin + ymax) / 2.0,
      );

  /// Computes Intersection over Union (IoU) with another normalized bounding box.
  double computeIoU(NormalizedBoundingBox other) {
    final interXmin = xmin > other.xmin ? xmin : other.xmin;
    final interYmin = ymin > other.ymin ? ymin : other.ymin;
    final interXmax = xmax < other.xmax ? xmax : other.xmax;
    final interYmax = ymax < other.ymax ? ymax : other.ymax;

    final interWidth = (interXmax - interXmin).clamp(0.0, 1.0);
    final interHeight = (interYmax - interYmin).clamp(0.0, 1.0);
    final interArea = interWidth * interHeight;

    if (interArea <= 0.0) return 0.0;

    final unionArea = area + other.area - interArea;
    if (unionArea <= 0.0) return 0.0;

    return interArea / unionArea;
  }

  /// Computes Euclidean distance between centroids.
  double distanceTo(NormalizedBoundingBox other) {
    final c1 = centroid;
    final c2 = other.centroid;
    final dx = c1.dx - c2.dx;
    final dy = c1.dy - c2.dy;
    return (dx * dx + dy * dy);
  }

  Map<String, dynamic> toMap() {
    return {
      'xmin': xmin,
      'ymin': ymin,
      'xmax': xmax,
      'ymax': ymax,
    };
  }

  factory NormalizedBoundingBox.fromMap(Map<String, dynamic> map) {
    return NormalizedBoundingBox(
      xmin: (map['xmin'] as num).toDouble(),
      ymin: (map['ymin'] as num).toDouble(),
      xmax: (map['xmax'] as num).toDouble(),
      ymax: (map['ymax'] as num).toDouble(),
    );
  }

  @override
  String toString() => 'Box([$xmin, $ymin] - [$xmax, $ymax])';
}

/// Generic object detection candidate parsed from model output.
class DetectedTreeBox {
  final int classId;
  final String className;
  final double confidence;
  final NormalizedBoundingBox boundingBox;
  final DateTime timestamp;

  const DetectedTreeBox({
    required this.classId,
    required this.className,
    required this.confidence,
    required this.boundingBox,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'classId': classId,
      'className': className,
      'confidence': confidence,
      'boundingBox': boundingBox.toMap(),
      'timestamp': timestamp.toIso8601String(),
    };
  }

  @override
  String toString() =>
      'DetectedTreeBox($className #$classId: ${(confidence * 100).toStringAsFixed(1)}% at $boundingBox)';
}
