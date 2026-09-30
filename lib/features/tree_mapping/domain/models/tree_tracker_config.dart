/// Tunable configuration parameters for object detection and temporary tracking.
class TreeDetectorConfig {
  final double confidenceThreshold;
  final double iouThreshold;
  final double maxCentroidDistance;
  final int maxLostFrames;
  final bool isEcoMode;
  final int targetInputWidth;
  final int targetInputHeight;

  const TreeDetectorConfig({
    this.confidenceThreshold = 0.50,
    this.iouThreshold = 0.30,
    this.maxCentroidDistance = 0.20,
    this.maxLostFrames = 5,
    this.isEcoMode = false,
    this.targetInputWidth = 300,
    this.targetInputHeight = 300,
  });

  TreeDetectorConfig copyWith({
    double? confidenceThreshold,
    double? iouThreshold,
    double? maxCentroidDistance,
    int? maxLostFrames,
    bool? isEcoMode,
    int? targetInputWidth,
    int? targetInputHeight,
  }) {
    return TreeDetectorConfig(
      confidenceThreshold: confidenceThreshold ?? this.confidenceThreshold,
      iouThreshold: iouThreshold ?? this.iouThreshold,
      maxCentroidDistance: maxCentroidDistance ?? this.maxCentroidDistance,
      maxLostFrames: maxLostFrames ?? this.maxLostFrames,
      isEcoMode: isEcoMode ?? this.isEcoMode,
      targetInputWidth: targetInputWidth ?? this.targetInputWidth,
      targetInputHeight: targetInputHeight ?? this.targetInputHeight,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'confidenceThreshold': confidenceThreshold,
      'iouThreshold': iouThreshold,
      'maxCentroidDistance': maxCentroidDistance,
      'maxLostFrames': maxLostFrames,
      'isEcoMode': isEcoMode,
      'targetInputWidth': targetInputWidth,
      'targetInputHeight': targetInputHeight,
    };
  }
}
