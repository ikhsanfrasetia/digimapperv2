import 'dart:async';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/ai_performance_metric.dart';
import '../../domain/models/detected_tree_box.dart';
import '../../domain/models/tracked_tree_object.dart';
import '../../domain/models/tree_tracker_config.dart';
import '../../domain/services/camera_stream_service.dart';
import '../../domain/services/image_preprocessor.dart';
import '../../domain/services/tree_detector_service.dart';
import '../../domain/services/object_tracker_service.dart';
import 'camera_stream_provider.dart';
import 'tree_tracker_provider.dart';
import 'tree_mapping_providers.dart';
import '../../domain/services/palm_tflite_model_adapter.dart';
import '../../domain/services/simulated_tree_detector_adapter.dart';

enum AiEngineStatus {
  idle,
  loadingModel,
  running,
  paused,
  error,
}

class TreeDetectorState {
  final AiEngineStatus status;
  final String? errorMessage;
  final List<DetectedTreeBox> rawDetections;
  final List<TrackedTreeObject> trackedTrees;
  final AiPerformanceMetric metric;

  const TreeDetectorState({
    this.status = AiEngineStatus.idle,
    this.errorMessage,
    this.rawDetections = const [],
    this.trackedTrees = const [],
    required this.metric,
  });

  TreeDetectorState copyWith({
    AiEngineStatus? status,
    String? errorMessage,
    List<DetectedTreeBox>? rawDetections,
    List<TrackedTreeObject>? trackedTrees,
    AiPerformanceMetric? metric,
  }) {
    return TreeDetectorState(
      status: status ?? this.status,
      errorMessage: errorMessage,
      rawDetections: rawDetections ?? this.rawDetections,
      trackedTrees: trackedTrees ?? this.trackedTrees,
      metric: metric ?? this.metric,
    );
  }
}

final imagePreprocessorProvider = Provider<ImagePreprocessor>((ref) {
  final preprocessor = DefaultImagePreprocessor();
  ref.onDispose(() => preprocessor.dispose());
  return preprocessor;
});

final treeDetectorServiceProvider = Provider<TreeDetectorService>((ref) {
  final mode = ref.watch(treeMappingModeProvider);
  final TreeDetectorService service = (mode == TreeMappingMode.fullSimulation)
      ? SimulatedTreeDetectorAdapter() 
      : PalmTfliteModelAdapter();
      
  ref.onDispose(() => service.dispose());
  return service;
});

final treeDetectorProvider = StateNotifierProvider.autoDispose<TreeDetectorNotifier, TreeDetectorState>((ref) {
  final cameraService = ref.watch(cameraStreamServiceProvider);
  final preprocessor = ref.watch(imagePreprocessorProvider);
  final detectorService = ref.watch(treeDetectorServiceProvider);
  final trackerService = ref.watch(objectTrackerServiceProvider);
  final config = ref.watch(treeTrackerConfigProvider);

  final notifier = TreeDetectorNotifier(
    cameraService: cameraService,
    preprocessor: preprocessor,
    detectorService: detectorService,
    trackerService: trackerService,
    config: config,
    ref: ref,
  );

  ref.onDispose(() => notifier.disposeNotifier());
  return notifier;
});

class _TimestampedFrame {
  final CameraImage image;
  final DateTime capturedAt;
  const _TimestampedFrame(this.image, this.capturedAt);
}

class TreeDetectorNotifier extends StateNotifier<TreeDetectorState> {
  final CameraStreamService cameraService;
  final ImagePreprocessor preprocessor;
  final TreeDetectorService detectorService;
  final ObjectTrackerService trackerService;
  final Ref ref;

  DateTime? _lastAiFpsCalcTime;
  int _aiFrameCount = 0;
  double _currentAiFps = 0.0;

  DateTime? _lastPreviewFpsCalcTime;
  int _previewFrameCount = 0;
  double _currentPreviewFps = 0.0;
  bool _timingsCallbackRegistered = false;

  // Decoupled Frame Buffer
  _TimestampedFrame? _latestFrameBuffer;
  bool _isAiWorkerBusy = false;
  bool _isRunning = false;
  Timer? _adaptiveLoopTimer;
  Timer? _telemetryTimer;

  int _cameraFrameCount = 0;
  int _inferenceAttemptCount = 0;
  int _inferenceSuccessCount = 0;
  int _inferenceErrorCount = 0;
  int _skippedStaleFramesCount = 0;

  TreeDetectorNotifier({
    required this.cameraService,
    required this.preprocessor,
    required this.detectorService,
    required this.trackerService,
    required dynamic config,
    required this.ref,
  }) : super(
          TreeDetectorState(
            metric: AiPerformanceMetric(
              engineStatus: 'UNINITIALIZED',
              lastUpdated: DateTime.now(),
            ),
          ),
        );

  String get detectorClassName => detectorService.runtimeType.toString();
  int get inferenceErrorCount => _inferenceErrorCount;

  void _onFrameTimings(List<FrameTiming> timings) {
    _previewFrameCount += timings.length;
    final now = DateTime.now();
    if (_lastPreviewFpsCalcTime == null) {
      _lastPreviewFpsCalcTime = now;
      return;
    }
    final diffMs = now.difference(_lastPreviewFpsCalcTime!).inMilliseconds;
    if (diffMs >= 1000) {
      _currentPreviewFps = (_previewFrameCount * 1000.0) / diffMs;
      _previewFrameCount = 0;
      _lastPreviewFpsCalcTime = now;
    }
  }

  Future<void> startDetectionPipeline() async {
    state = state.copyWith(
      status: AiEngineStatus.loadingModel,
      metric: state.metric.copyWith(engineStatus: 'INITIALIZING'),
    );

    try {
      await detectorService.initialize();
      trackerService.reset();

      if (!detectorService.isReady) {
        final modelStatus = detectorService is PalmTfliteModelAdapter
            ? (detectorService as PalmTfliteModelAdapter).modelStatus
            : 'UNKNOWN';
        state = state.copyWith(
          status: AiEngineStatus.error,
          errorMessage: detectorService.lastError,
          metric: state.metric.copyWith(
            engineStatus: 'MODEL_ERROR ($modelStatus)',
            lastError: detectorService.lastError,
            diagnostics: detectorService.diagnostics,
            lastUpdated: DateTime.now(),
          ),
        );
        debugPrint('[TreeDetector] Model NOT ready after initialize. Status: $modelStatus');
      } else {
        state = state.copyWith(
          status: AiEngineStatus.running,
          metric: state.metric.copyWith(
            engineStatus: 'RUNNING',
            diagnostics: detectorService.diagnostics,
          ),
        );
        debugPrint('[TreeDetector] Model READY. Starting adaptive AI pipeline.');
      }

      _isRunning = true;
      _lastAiFpsCalcTime = DateTime.now();
      _aiFrameCount = 0;

      // Start Preview VSync FPS tracking
      if (!_timingsCallbackRegistered) {
        WidgetsBinding.instance.addTimingsCallback(_onFrameTimings);
        _timingsCallbackRegistered = true;
      }

      // 1. Connect non-blocking Camera Frame Stream to latestFrameBuffer (0ms callback)
      await cameraService.startImageStream((cameraImage) {
        _cameraFrameCount++;
        
        // Drop previous pending frame if unconsumed
        if (_latestFrameBuffer != null) {
          cameraService.incrementDroppedFrames();
        }
        
        // Store freshest frame with timestamp
        _latestFrameBuffer = _TimestampedFrame(cameraImage, DateTime.now());
      });

      // 2. Start Adaptive AI Inference Loop
      _scheduleNextInference(cooldownMs: 50);

      // 3. Start Telemetry Periodic Update (every 500ms)
      _startTelemetryTimer();

    } catch (e) {
      state = state.copyWith(
        status: AiEngineStatus.error,
        errorMessage: e.toString(),
        metric: state.metric.copyWith(
          engineStatus: 'ERROR',
          lastError: e.toString(),
        ),
      );
    }
  }

  void _scheduleNextInference({int cooldownMs = 30}) {
    if (!_isRunning) return;
    _adaptiveLoopTimer?.cancel();
    _adaptiveLoopTimer = Timer(Duration(milliseconds: cooldownMs), () {
      _processNextFrame();
    });
  }

  Future<void> _processNextFrame() async {
    if (_isAiWorkerBusy || !_isRunning) return;
    if (_latestFrameBuffer == null) {
      _scheduleNextInference(cooldownMs: 20);
      return;
    }
    if (!detectorService.isReady || state.status != AiEngineStatus.running) return;

    final frameData = _latestFrameBuffer!;
    _latestFrameBuffer = null; // Take freshest frame and clear

    final now = DateTime.now();
    final frameAgeMs = now.difference(frameData.capturedAt).inMilliseconds;

    // Requirement 5: Frame age control — reject stale frames (> 500ms)
    if (frameAgeMs > 500) {
      _skippedStaleFramesCount++;
      _scheduleNextInference(cooldownMs: 10);
      return;
    }

    _isAiWorkerBusy = true;
    _inferenceAttemptCount++;
    cameraService.incrementProcessedFrames();

    final t0 = DateTime.now();

    try {
      // Step 1: Preprocess Frame (YUV420 to 320x320 RGB)
      final tensorBuffer = await preprocessor.process(
        cameraImage: frameData.image,
        targetWidth: 320,
        targetHeight: 320,
      );
      final t1 = DateTime.now();
      final preprocessMs = t1.difference(t0).inMilliseconds;

      // Step 2: Run Inference on edge model (diagnostic threshold 0.05 to collect all raw candidates)
      final detections = await detectorService.detectObjects(
        tensorBuffer,
        config: const TreeDetectorConfig(confidenceThreshold: 0.05),
      );
      final t2 = DateTime.now();
      final inferMs = t2.difference(t1).inMilliseconds;

      if (detectorService.lastError.isEmpty) {
        _inferenceSuccessCount++;
      } else {
        _inferenceErrorCount++;
      }

      // Step 3: Object Tracking & Strict Filtering (acquire 0.50, retain 0.35, EMA smoothing)
      final tPostStart = DateTime.now();
      final tracked = trackerService.updateTracks(detections, t2);
      final t3 = DateTime.now();
      final postprocessMs = t3.difference(tPostStart).inMilliseconds;
      final totalCycleMs = t3.difference(t0).inMilliseconds;

      // Step 4: Calculate AI FPS
      _aiFrameCount++;
      final diffMs = t3.difference(_lastAiFpsCalcTime ?? t3).inMilliseconds;
      if (diffMs >= 1000) {
        _currentAiFps = (_aiFrameCount * 1000.0) / diffMs;
        _aiFrameCount = 0;
        _lastAiFpsCalcTime = t3;
      }

      // Step 5: Update State & Telemetry
      final isTflite = detectorService is PalmTfliteModelAdapter;
      final tflite = isTflite ? (detectorService as PalmTfliteModelAdapter) : null;

      state = state.copyWith(
        rawDetections: detections,
        trackedTrees: tracked,
        metric: state.metric.copyWith(
          previewFps: _currentPreviewFps > 0 ? _currentPreviewFps : 30.0,
          streamFps: cameraService.currentStreamFps,
          cameraFps: cameraService.currentStreamFps,
          aiFps: _currentAiFps,
          inferenceTimeMs: inferMs,
          preprocessTimeMs: preprocessMs,
          postprocessTimeMs: postprocessMs,
          totalCycleMs: totalCycleMs,
          frameAgeMs: frameAgeMs,
          capturedFrames: cameraService.capturedFrames,
          processedFrames: cameraService.processedFrames,
          droppedFrames: cameraService.droppedFrames,
          skippedStaleFrames: _skippedStaleFramesCount,
          engineStatus: 'RUNNING',
          lastError: detectorService.lastError,
          diagnostics: detectorService.diagnostics,
          cameraFrameCount: _cameraFrameCount,
          inferenceAttemptCount: _inferenceAttemptCount,
          inferenceSuccessCount: _inferenceSuccessCount,
          rawDetectionCount: trackerService.lastRawCount,
          palmDetectionCount: trackerService.lastPalmCount,
          acceptedCount: trackerService.lastAcceptedCount,
          rejectedByConfidence: trackerService.lastRejectedByConfidence,
          rejectedByGeometry: trackerService.lastRejectedByGeometry,
          rejectedByClass: trackerService.lastRejectedByClass,
          maxScore: trackerService.lastMaxScore,
          acquireThreshold: trackerService.acquireThreshold,
          retainThreshold: trackerService.retainThreshold,
          focusMode: cameraService.focusModeString,
          previewResolution: cameraService.previewResolutionString,
          streamResolution: cameraService.streamResolutionString,
          highestClass: tflite?.highestClass ?? (detections.isNotEmpty ? detections.first.className : 'none'),
          rawClassesSummary: tflite?.rawClassesSummary ?? '',
          inputTensorInfo: tflite?.inputTensorInfo ?? '',
          outputTensorInfo: tflite?.outputTensorInfo ?? '',
          lastUpdated: t3,
        ),
      );

      ref.read(trackedTreesProvider.notifier).state = tracked;
    } catch (e) {
      _inferenceErrorCount++;
      state = state.copyWith(
        metric: state.metric.copyWith(
          engineStatus: 'INFERENCE_ERROR',
          lastError: e.toString(),
          cameraFrameCount: _cameraFrameCount,
          inferenceAttemptCount: _inferenceAttemptCount,
          inferenceSuccessCount: _inferenceSuccessCount,
        ),
      );
    } finally {
      _isAiWorkerBusy = false;
      // Adaptive Cooldown (30ms) before next inference
      _scheduleNextInference(cooldownMs: 30);
    }
  }

  void _startTelemetryTimer() {
    _telemetryTimer?.cancel();
    _telemetryTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (state.status == AiEngineStatus.running) {
        state = state.copyWith(
          metric: state.metric.copyWith(
            previewFps: _currentPreviewFps > 0 ? _currentPreviewFps : 30.0,
            streamFps: cameraService.currentStreamFps,
            cameraFps: cameraService.currentStreamFps,
            aiFps: _currentAiFps,
            focusMode: cameraService.focusModeString,
            previewResolution: cameraService.previewResolutionString,
            streamResolution: cameraService.streamResolutionString,
            capturedFrames: cameraService.capturedFrames,
            processedFrames: cameraService.processedFrames,
            droppedFrames: cameraService.droppedFrames,
            skippedStaleFrames: _skippedStaleFramesCount,
            lastUpdated: DateTime.now(),
          ),
        );
      }
    });
  }

  Future<void> runStaticTest() async {
    if (detectorService is PalmTfliteModelAdapter) {
      await (detectorService as PalmTfliteModelAdapter).runStaticTest();
      state = state.copyWith(
        metric: state.metric.copyWith(
          diagnostics: detectorService.diagnostics,
          lastError: detectorService.lastError,
          lastUpdated: DateTime.now(),
        ),
      );
    }
  }

  void pausePipeline() {
    _isRunning = false;
    _adaptiveLoopTimer?.cancel();
    _telemetryTimer?.cancel();
    _latestFrameBuffer = null;
    state = state.copyWith(status: AiEngineStatus.paused);
  }

  void resumePipeline() {
    _isRunning = true;
    state = state.copyWith(status: AiEngineStatus.running);
    _scheduleNextInference(cooldownMs: 50);
    _startTelemetryTimer();
  }

  void disposeNotifier() {
    _isRunning = false;
    _adaptiveLoopTimer?.cancel();
    _telemetryTimer?.cancel();
    _latestFrameBuffer = null;
    if (_timingsCallbackRegistered) {
      WidgetsBinding.instance.removeTimingsCallback(_onFrameTimings);
      _timingsCallbackRegistered = false;
    }
  }
}
