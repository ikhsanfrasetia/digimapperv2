/// Holds realtime performance metrics of the camera acquisition and AI inference loop.
class AiPerformanceMetric {
  final double previewFps;
  final double streamFps;
  final double cameraFps; // Legacy alias for streamFps
  final double aiFps;
  final int inferenceTimeMs;
  final int preprocessTimeMs;
  final int postprocessTimeMs;
  final int totalCycleMs;
  final int frameAgeMs;
  final int capturedFrames;
  final int processedFrames;
  final int droppedFrames;
  final int skippedStaleFrames;
  final String engineStatus;
  final String lastError;
  final String diagnostics;
  final int cameraFrameCount;
  final int inferenceAttemptCount;
  final int inferenceSuccessCount;
  final int rawDetectionCount;
  final int palmDetectionCount;
  final int acceptedCount;
  final int rejectedByConfidence;
  final int rejectedByGeometry;
  final int rejectedByClass;
  final double maxScore;
  final double acquireThreshold;
  final double retainThreshold;
  final String highestClass;
  final String rawClassesSummary;
  final String inputTensorInfo;
  final String outputTensorInfo;
  final String focusMode;
  final String previewResolution;
  final String streamResolution;
  final DateTime lastUpdated;

  const AiPerformanceMetric({
    this.previewFps = 0.0,
    this.streamFps = 0.0,
    this.cameraFps = 0.0,
    this.aiFps = 0.0,
    this.inferenceTimeMs = 0,
    this.preprocessTimeMs = 0,
    this.postprocessTimeMs = 0,
    this.totalCycleMs = 0,
    this.frameAgeMs = 0,
    this.capturedFrames = 0,
    this.processedFrames = 0,
    this.droppedFrames = 0,
    this.skippedStaleFrames = 0,
    this.engineStatus = 'IDLE',
    this.lastError = '',
    this.diagnostics = '',
    this.cameraFrameCount = 0,
    this.inferenceAttemptCount = 0,
    this.inferenceSuccessCount = 0,
    this.rawDetectionCount = 0,
    this.palmDetectionCount = 0,
    this.acceptedCount = 0,
    this.rejectedByConfidence = 0,
    this.rejectedByGeometry = 0,
    this.rejectedByClass = 0,
    this.maxScore = 0.0,
    this.acquireThreshold = 0.50,
    this.retainThreshold = 0.35,
    this.highestClass = 'none',
    this.rawClassesSummary = '',
    this.inputTensorInfo = '',
    this.outputTensorInfo = '',
    this.focusMode = 'AUTO',
    this.previewResolution = '',
    this.streamResolution = '',
    required this.lastUpdated,
  });

  AiPerformanceMetric copyWith({
    double? previewFps,
    double? streamFps,
    double? cameraFps,
    double? aiFps,
    int? inferenceTimeMs,
    int? preprocessTimeMs,
    int? postprocessTimeMs,
    int? totalCycleMs,
    int? frameAgeMs,
    int? capturedFrames,
    int? processedFrames,
    int? droppedFrames,
    int? skippedStaleFrames,
    String? engineStatus,
    String? lastError,
    String? diagnostics,
    int? cameraFrameCount,
    int? inferenceAttemptCount,
    int? inferenceSuccessCount,
    int? rawDetectionCount,
    int? palmDetectionCount,
    int? acceptedCount,
    int? rejectedByConfidence,
    int? rejectedByGeometry,
    int? rejectedByClass,
    double? maxScore,
    double? acquireThreshold,
    double? retainThreshold,
    String? highestClass,
    String? rawClassesSummary,
    String? inputTensorInfo,
    String? outputTensorInfo,
    String? focusMode,
    String? previewResolution,
    String? streamResolution,
    DateTime? lastUpdated,
  }) {
    final effectiveStreamFps = streamFps ?? cameraFps ?? this.streamFps;
    return AiPerformanceMetric(
      previewFps: previewFps ?? this.previewFps,
      streamFps: effectiveStreamFps,
      cameraFps: effectiveStreamFps,
      aiFps: aiFps ?? this.aiFps,
      inferenceTimeMs: inferenceTimeMs ?? this.inferenceTimeMs,
      preprocessTimeMs: preprocessTimeMs ?? this.preprocessTimeMs,
      postprocessTimeMs: postprocessTimeMs ?? this.postprocessTimeMs,
      totalCycleMs: totalCycleMs ?? this.totalCycleMs,
      frameAgeMs: frameAgeMs ?? this.frameAgeMs,
      capturedFrames: capturedFrames ?? this.capturedFrames,
      processedFrames: processedFrames ?? this.processedFrames,
      droppedFrames: droppedFrames ?? this.droppedFrames,
      skippedStaleFrames: skippedStaleFrames ?? this.skippedStaleFrames,
      engineStatus: engineStatus ?? this.engineStatus,
      lastError: lastError ?? this.lastError,
      diagnostics: diagnostics ?? this.diagnostics,
      cameraFrameCount: cameraFrameCount ?? this.cameraFrameCount,
      inferenceAttemptCount: inferenceAttemptCount ?? this.inferenceAttemptCount,
      inferenceSuccessCount: inferenceSuccessCount ?? this.inferenceSuccessCount,
      rawDetectionCount: rawDetectionCount ?? this.rawDetectionCount,
      palmDetectionCount: palmDetectionCount ?? this.palmDetectionCount,
      acceptedCount: acceptedCount ?? this.acceptedCount,
      rejectedByConfidence: rejectedByConfidence ?? this.rejectedByConfidence,
      rejectedByGeometry: rejectedByGeometry ?? this.rejectedByGeometry,
      rejectedByClass: rejectedByClass ?? this.rejectedByClass,
      maxScore: maxScore ?? this.maxScore,
      acquireThreshold: acquireThreshold ?? this.acquireThreshold,
      retainThreshold: retainThreshold ?? this.retainThreshold,
      highestClass: highestClass ?? this.highestClass,
      rawClassesSummary: rawClassesSummary ?? this.rawClassesSummary,
      inputTensorInfo: inputTensorInfo ?? this.inputTensorInfo,
      outputTensorInfo: outputTensorInfo ?? this.outputTensorInfo,
      focusMode: focusMode ?? this.focusMode,
      previewResolution: previewResolution ?? this.previewResolution,
      streamResolution: streamResolution ?? this.streamResolution,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }

  Map<String, dynamic> toMap() => {
        'previewFps': previewFps,
        'streamFps': streamFps,
        'cameraFps': cameraFps > 0 ? cameraFps : streamFps,
        'aiFps': aiFps,
        'inferenceTimeMs': inferenceTimeMs,
        'preprocessTimeMs': preprocessTimeMs,
        'postprocessTimeMs': postprocessTimeMs,
        'totalCycleMs': totalCycleMs,
        'frameAgeMs': frameAgeMs,
        'capturedFrames': capturedFrames,
        'processedFrames': processedFrames,
        'droppedFrames': droppedFrames,
        'skippedStaleFrames': skippedStaleFrames,
        'engineStatus': engineStatus,
        'lastError': lastError,
        'diagnostics': diagnostics,
        'cameraFrameCount': cameraFrameCount,
        'inferenceAttemptCount': inferenceAttemptCount,
        'inferenceSuccessCount': inferenceSuccessCount,
        'rawDetectionCount': rawDetectionCount,
        'palmDetectionCount': palmDetectionCount,
        'acceptedCount': acceptedCount,
        'rejectedByConfidence': rejectedByConfidence,
        'rejectedByGeometry': rejectedByGeometry,
        'rejectedByClass': rejectedByClass,
        'maxScore': maxScore,
        'acquireThreshold': acquireThreshold,
        'retainThreshold': retainThreshold,
        'highestClass': highestClass,
        'rawClassesSummary': rawClassesSummary,
        'inputTensorInfo': inputTensorInfo,
        'outputTensorInfo': outputTensorInfo,
        'focusMode': focusMode,
        'previewResolution': previewResolution,
        'streamResolution': streamResolution,
        'lastUpdated': lastUpdated.toIso8601String(),
      };
}

