import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

typedef OnCameraFrameCallback = void Function(CameraImage image);

class CameraStreamService {
  CameraController? _controller;
  bool _isStreaming = false;
  int _capturedFrames = 0;
  int _processedFrames = 0;
  int _droppedFrames = 0;

  DateTime? _lastFpsCalcTime;
  int _fpsFrameCount = 0;
  double _currentStreamFps = 0.0;

  String _focusModeString = 'UNKNOWN';
  String _previewResolutionString = '';
  String _streamResolutionString = '';

  CameraController? get controller => _controller;
  bool get isInitialized => _controller != null && _controller!.value.isInitialized;
  bool get isStreaming => _isStreaming;
  int get capturedFrames => _capturedFrames;
  int get processedFrames => _processedFrames;
  int get droppedFrames => _droppedFrames;
  double get currentStreamFps => _currentStreamFps;
  double get currentCameraFps => _currentStreamFps; // Legacy alias
  String get focusModeString => _focusModeString;
  String get previewResolutionString => _previewResolutionString;
  String get streamResolutionString => _streamResolutionString;

  /// Increments processed frame count (called by decoupled AI worker)
  void incrementProcessedFrames() => _processedFrames++;

  /// Increments dropped frame count (called by decoupled AI worker)
  void incrementDroppedFrames([int count = 1]) => _droppedFrames += count;

  /// Initializes the rear camera with ResolutionPreset.medium (or configurable) for crisp native preview & fast AI stream.
  Future<void> initialize({
    ResolutionPreset resolution = ResolutionPreset.medium,
  }) async {
    // If already initialized with valid controller, clean previous instance first
    if (_controller != null) {
      await dispose();
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw CameraException('no_camera', 'No camera sensor found on device');
    }

    // Prioritize rear camera
    final rearCamera = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    _controller = CameraController(
      rearCamera,
      resolution,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    await _controller!.initialize();
    try {
      await _controller!.lockCaptureOrientation(DeviceOrientation.portraitUp);
    } catch (_) {}

    // Setup lifecycle-based continuous autofocus & auto exposure
    try {
      await _controller!.setFocusMode(FocusMode.auto);
      _focusModeString = 'AUTO';
    } catch (_) {
      _focusModeString = 'DEFAULT';
    }

    try {
      await _controller!.setExposureMode(ExposureMode.auto);
    } catch (_) {}

    if (_controller!.value.previewSize != null) {
      final s = _controller!.value.previewSize!;
      // On portrait phone, displayed preview dimensions are inverted from landscape sensor
      _previewResolutionString = '${s.height.toInt()}x${s.width.toInt()}';
      _streamResolutionString = '${s.width.toInt()}x${s.height.toInt()}';
    }

    _lastFpsCalcTime = DateTime.now();
    _fpsFrameCount = 0;
    _capturedFrames = 0;
    _processedFrames = 0;
    _droppedFrames = 0;
    _isStreaming = false;
  }

  /// Starts streaming camera frames with non-blocking delivery to prevent preview stuttering.
  Future<void> startImageStream(OnCameraFrameCallback onFrame) async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    if (_isStreaming) return; // Strict guard: only 1 stream can be active

    _isStreaming = true;

    await _controller!.startImageStream((CameraImage image) {
      _capturedFrames++;
      _fpsFrameCount++;

      // Compute true Stream FPS
      final now = DateTime.now();
      if (_lastFpsCalcTime != null) {
        final diffMs = now.difference(_lastFpsCalcTime!).inMilliseconds;
        if (diffMs >= 1000) {
          _currentStreamFps = (_fpsFrameCount * 1000.0) / diffMs;
          _fpsFrameCount = 0;
          _lastFpsCalcTime = now;
        }
      } else {
        _lastFpsCalcTime = now;
      }

      // Immediately hand off to frame buffer without awaiting or blocking camera stream
      onFrame(image);
    });
  }

  /// Safely stops the camera image stream.
  Future<void> stopImageStream() async {
    if (_controller != null && _isStreaming) {
      try {
        await _controller!.stopImageStream();
      } catch (_) {}
      _isStreaming = false;
    }
  }

  /// Disposes controller and releases hardware resources safely.
  Future<void> dispose() async {
    await stopImageStream();
    try {
      await _controller?.dispose();
    } catch (_) {}
    _controller = null;
    _isStreaming = false;
  }
}

