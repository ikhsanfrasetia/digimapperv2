import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/detected_tree_box.dart';
import '../models/tree_tracker_config.dart';
import 'image_preprocessor.dart';
import 'tree_detector_service.dart';

/// Real TFLite model adapter for palm detection.
///
/// Features:
/// 1. Primary model: `assets/models/palm_pilot_ssd_mobilenet_v2_compatible.tflite`
/// 2. Reads input and output tensors dynamically (supports UINT8 and FLOAT32 inputs)
/// 3. SSD-style 4-tensor decoding [boxes [1,10,4], classes [1,10], scores [1,10], count [1]]
/// 4. Detailed output diagnostics: first 10 predictions + score distribution
/// 5. Executes static image inference test on startup with `assets/test_image.jpg`
/// 6. Decoupled, non-blocking inference for smooth camera preview
class PalmTfliteModelAdapter implements TreeDetectorService {
  static const String primaryModelPath = 'assets/models/palm_pilot_ssd_mobilenet_v2_compatible.tflite';
  static const String fallbackModelPath = 'assets/models/palm_pilot_yolov8n_v2_int8.tflite';
  static const String _labelsPath = 'assets/models/palm_labels.txt';
  static const List<String> _defaultLabels = ['palm_base', 'palm_trunk'];

  Interpreter? _interpreter;
  List<String> _labels = _defaultLabels;
  bool _isReady = false;
  bool _isModelValid = false;
  int _frameCounter = 0;
  String _activeModelPath = primaryModelPath;
  
  String _lastError = '';
  String _diagnostics = '';
  String _modelStatus = 'UNINITIALIZED';
  int _lastInferenceLatencyMs = 0;
  int _lastRawCount = 0;
  int _lastPalmCount = 0;
  int _lastNonPalmCount = 0;
  double _lastMaxScore = 0.0;
  String _highestClass = 'none';
  String _rawClassesSummary = '';
  String _inputTensorInfo = '';
  String _outputTensorInfo = '';

  // Tensor indices mapping for SSD outputs
  int _boxesTensorIdx = -1;
  int _classesTensorIdx = -1;
  int _scoresTensorIdx = -1;
  int _countTensorIdx = -1;

  @override
  bool get isReady => _isReady;

  bool get isModelValid => _isModelValid;
  bool get isCountingAllowed => _isReady && _isModelValid;

  @override
  List<String> get labels => List.unmodifiable(_labels);
  
  @override
  String get lastError => _lastError;

  @override
  String get diagnostics => _diagnostics;

  String get modelStatus => _modelStatus;
  String get activeModelPath => _activeModelPath;
  int get lastInferenceLatencyMs => _lastInferenceLatencyMs;
  int get currentFrameId => _frameCounter;
  int get lastRawCount => _lastRawCount;
  int get lastPalmCount => _lastPalmCount;
  int get lastNonPalmCount => _lastNonPalmCount;
  double get lastMaxScore => _lastMaxScore;
  String get highestClass => _highestClass;
  String get rawClassesSummary => _rawClassesSummary;
  String get inputTensorInfo => _inputTensorInfo;
  String get outputTensorInfo => _outputTensorInfo;

  @override
  Future<void> initialize({TreeDetectorConfig config = const TreeDetectorConfig()}) async {
    _modelStatus = 'LOADING';
    _lastError = '';
    _diagnostics = '';
    _isReady = false;
    _isModelValid = false;

    try {
      // 1. Load labels
      try {
        final labelsString = await rootBundle.loadString(_labelsPath);
        _labels = labelsString
            .split('\n')
            .map((line) {
              final idx = line.indexOf(':');
              return idx >= 0 ? line.substring(idx + 1).trim() : line.trim();
            })
            .where((s) => s.isNotEmpty)
            .toList();
      } catch (_) {
        _labels = _defaultLabels;
      }

      // 2. Load primary SSD model first
      bool loaded = await _loadModel(primaryModelPath);
      
      // Fallback to secondary model if primary fails
      if (!loaded) {
        debugPrint('[PalmTflite] Primary SSD model failed. Attempting fallback model: $fallbackModelPath');
        loaded = await _loadModel(fallbackModelPath);
      }

      if (!loaded || _interpreter == null) {
        _modelStatus = 'ERROR';
        _isReady = false;
        _isModelValid = false;
        return;
      }

      // 3. Dynamic Tensor Inspection & Tensor Mapping
      final inTensors = _interpreter!.getInputTensors();
      final outTensors = _interpreter!.getOutputTensors();

      _mapOutputTensors(outTensors);

      // 4. Model Validation Gate (Section 14)
      final hasPalmBase = _labels.any((l) => l.toLowerCase() == 'palm_base');
      final hasPalmTrunk = _labels.any((l) => l.toLowerCase() == 'palm_trunk');
      if (hasPalmBase && hasPalmTrunk && inTensors.isNotEmpty && outTensors.isNotEmpty) {
        _isModelValid = true;
      } else {
        _isModelValid = false;
        debugPrint('[PalmTflite] MODEL VALIDATION FAILED: labels=$_labels. palm_base/palm_trunk missing. TREE COUNTING DISABLED.');
      }

      final sb = StringBuffer();
      sb.writeln('=== MODEL TENSOR AUDIT ===');
      sb.writeln('ACTIVE MODEL: $_activeModelPath');
      sb.writeln('MODEL VALID: $_isModelValid (Counting Allowed: $isCountingAllowed)');
      sb.writeln('LABELS (${_labels.length}): ${_labels.join(", ")}');
      sb.writeln('INPUT TENSORS (${inTensors.length}):');
      for (int i = 0; i < inTensors.length; i++) {
        final t = inTensors[i];
        sb.writeln('  [$i] ${t.name}: shape=${t.shape}, type=${t.type}, scale=${t.params.scale}, zeroPoint=${t.params.zeroPoint}');
      }
      if (inTensors.isNotEmpty) {
        _inputTensorInfo = '${inTensors.first.shape} (${inTensors.first.type})';
      }

      sb.writeln('OUTPUT TENSORS (${outTensors.length}):');
      final outInfoList = <String>[];
      for (int i = 0; i < outTensors.length; i++) {
        final t = outTensors[i];
        String role = 'UNKNOWN';
        if (i == _boxesTensorIdx) {
          role = 'BOXES [1,N,4]';
        } else if (i == _classesTensorIdx) {
          role = 'CLASSES [1,N]';
        } else if (i == _scoresTensorIdx) {
          role = 'SCORES [1,N]';
        } else if (i == _countTensorIdx) {
          role = 'COUNT [1]';
        }
        sb.writeln('  [$i] ${t.name}: shape=${t.shape}, type=${t.type} -> ROLE: $role');
        outInfoList.add('[$i]:$role');
      }
      _outputTensorInfo = outInfoList.join(', ');

      _diagnostics = sb.toString();
      debugPrint('[PalmTflite] $_diagnostics');

      _isReady = true;
      _modelStatus = 'READY';

      // 4. Run static image test with assets/test_image.jpg
      await runStaticTest();
    } catch (e, stack) {
      _lastError = e.toString();
      _modelStatus = 'ERROR';
      debugPrint('[PalmTflite] Initialization error: $e\n$stack');
      _isReady = false;
    }
  }

  void _mapOutputTensors(List<Tensor> outTensors) {
    _boxesTensorIdx = -1;
    _classesTensorIdx = -1;
    _scoresTensorIdx = -1;
    _countTensorIdx = -1;

    if (outTensors.length == 1) {
      // Single tensor model (e.g. YOLOv8)
      _boxesTensorIdx = 0;
      return;
    }

    // Pass 1: Identify by Tensor Shape
    for (int i = 0; i < outTensors.length; i++) {
      final t = outTensors[i];
      final shape = t.shape;

      if ((shape.length == 3 && shape.last == 4) || (shape.length == 2 && shape[1] == 4)) {
        _boxesTensorIdx = i;
      } else if (shape.length == 1 && shape[0] == 1) {
        _countTensorIdx = i;
      }
    }

    // Pass 2: Distinguish 2D [1, N] tensors (Classes vs Scores)
    final twoDimIndices = <int>[];
    for (int i = 0; i < outTensors.length; i++) {
      if (i != _boxesTensorIdx && i != _countTensorIdx) {
        twoDimIndices.add(i);
      }
    }

    for (final i in twoDimIndices) {
      final name = outTensors[i].name.toLowerCase();
      if (name.contains('score') || name.contains('conf') || name.contains('probability')) {
        _scoresTensorIdx = i;
      } else if (name.contains('class') || name.contains('label') || name.contains('category')) {
        _classesTensorIdx = i;
      }
    }

    // Fallback assignment among 2D tensors based on standard SSD TFLite convention:
    if (_classesTensorIdx == -1 && twoDimIndices.isNotEmpty) {
      _classesTensorIdx = twoDimIndices.firstWhere((idx) => idx != _scoresTensorIdx, orElse: () => twoDimIndices.first);
    }
    if (_scoresTensorIdx == -1 && twoDimIndices.isNotEmpty) {
      _scoresTensorIdx = twoDimIndices.firstWhere((idx) => idx != _classesTensorIdx, orElse: () => twoDimIndices.last);
    }

    // Absolute fallback
    if (_boxesTensorIdx == -1) _boxesTensorIdx = 0;
    if (_classesTensorIdx == -1) _classesTensorIdx = 1;
    if (_scoresTensorIdx == -1) _scoresTensorIdx = 2;
    if (_countTensorIdx == -1) _countTensorIdx = 3;
  }

  Future<bool> _loadModel(String assetPath) async {
    _modelStatus = 'LOADING_ASSET';
    debugPrint('[PalmTflite] Loading asset: $assetPath');

    Uint8List modelBytes;
    try {
      final ByteData rawAssetFile = await rootBundle.load(assetPath);
      modelBytes = rawAssetFile.buffer.asUint8List();
    } catch (e) {
      _lastError = 'Unable to load asset $assetPath: $e';
      debugPrint('[PalmTflite] Asset load error: $e');
      return false;
    }

    if (modelBytes.isEmpty) {
      _lastError = 'Asset $assetPath is empty';
      return false;
    }

    // Verify FlatBuffer signature: bytes 4..8 must be TFL3 (or bytes 0..4 for legacy)
    final bool hasTfl3AtOffset4 = modelBytes.length >= 8 &&
        modelBytes[4] == 0x54 && modelBytes[5] == 0x46 &&
        modelBytes[6] == 0x4C && modelBytes[7] == 0x33;
    
    final bool hasTfl3AtOffset0 = modelBytes.length >= 4 &&
        modelBytes[0] == 0x54 && modelBytes[1] == 0x46 &&
        modelBytes[2] == 0x4C && modelBytes[3] == 0x33;

    debugPrint('[PalmTflite] Asset size: ${modelBytes.length} bytes | '
        'TFL3@4: $hasTfl3AtOffset4 | TFL3@0: $hasTfl3AtOffset0');

    // Create interpreter from buffer
    _modelStatus = 'CREATING_INTERPRETER';
    try {
      _interpreter = Interpreter.fromBuffer(modelBytes);
      _activeModelPath = assetPath;
      _modelStatus = 'INTERPRETER_CREATED';
      debugPrint('[PalmTflite] Interpreter.fromBuffer SUCCESS for $assetPath');
      return true;
    } catch (e) {
      debugPrint('[PalmTflite] Interpreter.fromBuffer failed for $assetPath: $e');
      
      // Fallback: try Interpreter.fromAsset
      try {
        _interpreter = await Interpreter.fromAsset(assetPath);
        _activeModelPath = assetPath;
        _modelStatus = 'INTERPRETER_CREATED';
        debugPrint('[PalmTflite] Interpreter.fromAsset SUCCESS for $assetPath');
        return true;
      } catch (e2) {
        final errorMsg = 'Interpreter creation failed for $assetPath.\n'
            'fromBuffer: $e\n'
            'fromAsset: $e2';
        _lastError = errorMsg;
        debugPrint('[PalmTflite] $errorMsg');
        return false;
      }
    }
  }

  /// Critical Static Image Test using `assets/test_image.jpg`
  Future<void> runStaticTest() async {
    if (!_isReady || _interpreter == null) {
      debugPrint('STATIC TEST: BLOCKED - MODEL NOT READY ($_modelStatus)');
      _diagnostics += '\nSTATIC TEST: BLOCKED - MODEL NOT READY';
      return;
    }
    
    try {
      debugPrint('[PalmTflite] Running Static Test on assets/test_image.jpg ...');
      final ByteData data = await rootBundle.load('assets/test_image.jpg');
      final Uint8List bytes = data.buffer.asUint8List();
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image image = frame.image;
      
      final ByteData? rgbaData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) {
        debugPrint('STATIC TEST: FAIL - Failed to get RGBA bytes from test image');
        return;
      }
      
      final Uint8List rgbaBytes = rgbaData.buffer.asUint8List();
      final Uint8List rgbBytes = Uint8List(image.width * image.height * 3);
      
      for (int i = 0, j = 0; i < rgbaBytes.length; i += 4, j += 3) {
        rgbBytes[j] = rgbaBytes[i];     // R
        rgbBytes[j+1] = rgbaBytes[i+1]; // G
        rgbBytes[j+2] = rgbaBytes[i+2]; // B
      }
      
      final buffer = TensorImageBuffer(
        rgbBytes: rgbBytes,
        width: image.width,
        height: image.height,
      );
      
      // Run inference at diagnostic threshold 0.05
      final detections = await detectObjects(buffer, config: const TreeDetectorConfig(confidenceThreshold: 0.05));
      
      final inTensors = _interpreter!.getInputTensors();
      final outTensors = _interpreter!.getOutputTensors();

      final staticSb = StringBuffer();
      staticSb.writeln('=== STATIC IMAGE TEST REPORT ===');
      staticSb.writeln('Image: assets/test_image.jpg (${image.width}x${image.height})');
      staticSb.writeln('Input Shape: ${inTensors.isNotEmpty ? inTensors.first.shape : "[]"}');
      staticSb.writeln('Input DType: ${inTensors.isNotEmpty ? inTensors.first.type : "UNKNOWN"}');
      staticSb.writeln('Output Tensors (${outTensors.length}): ${outTensors.map((t) => "${t.name}${t.shape}").join(", ")}');
      staticSb.writeln('Inference Latency: ${_lastInferenceLatencyMs} ms');
      staticSb.writeln('Max Score: ${_lastMaxScore.toStringAsFixed(4)}');
      staticSb.writeln('Raw Candidates (>=0.05): $_lastRawCount');
      staticSb.writeln('Final Detections (after NMS): ${detections.length}');
      if (detections.isEmpty) {
        staticSb.writeln('RESULT: MODEL OUTPUT DOES NOT CONTAIN VALID PALM DETECTIONS ABOVE 0.05');
      } else {
        for (int i = 0; i < detections.length; i++) {
          final d = detections[i];
          staticSb.writeln('  DET[$i]: ${d.className} (${(d.confidence * 100).toStringAsFixed(1)}%) box=[ymin=${d.boundingBox.ymin.toStringAsFixed(3)}, xmin=${d.boundingBox.xmin.toStringAsFixed(3)}, ymax=${d.boundingBox.ymax.toStringAsFixed(3)}, xmax=${d.boundingBox.xmax.toStringAsFixed(3)}]');
        }
        staticSb.writeln('RESULT: PASS (Valid palm detections produced)');
      }

      debugPrint(staticSb.toString());
      _diagnostics += '\n\n${staticSb.toString()}';
    } catch (e, stack) {
      debugPrint('STATIC TEST: FAIL ($e)\n$stack');
      _diagnostics += '\nSTATIC TEST: FAIL ($e)';
    }
  }

  @override
  Future<List<DetectedTreeBox>> detectObjects(
    TensorImageBuffer imageBuffer, {
    TreeDetectorConfig? config,
  }) async {
    if (!_isReady || _interpreter == null) return [];

    _frameCounter++;
    final threshold = config?.confidenceThreshold ?? 0.05;
    final now = DateTime.now();

    try {
      final inputTensors = _interpreter!.getInputTensors();
      final outputTensors = _interpreter!.getOutputTensors();

      if (inputTensors.isEmpty || outputTensors.isEmpty) return [];

      final inTensor = inputTensors.first;
      final inputShape = inTensor.shape;

      // Determine input dimensions (NHWC: [1, H, W, 3])
      final int inputH = inputShape.length >= 3 ? inputShape[1] : 320;
      final int inputW = inputShape.length >= 4 ? inputShape[2] : 320;

      // Prepare input tensor: handles UINT8 vs FLOAT32 normalization & resizing
      final input = _prepareInput(imageBuffer, inputH, inputW, inTensor);

      // Measure exact inference duration
      final stopwatch = Stopwatch()..start();

      List<DetectedTreeBox> results = [];

      if (outputTensors.length == 1) {
        // Single output tensor (e.g. YOLOv8 [1, 6, 2100])
        final outTensor = outputTensors.first;
        final outputShape = outTensor.shape;
        final output = _allocateSingleOutput(outputShape, outTensor);

        _interpreter!.run(input, output);
        stopwatch.stop();
        _lastInferenceLatencyMs = stopwatch.elapsedMilliseconds;

        results = _parseSingleOutput(output, outputShape, threshold, now, outTensor);
      } else {
        // Multiple output tensors (SSD MobileNet: boxes, classes, scores, count)
        final outputs = _allocateMultiOutputs(outputTensors);

        _interpreter!.runForMultipleInputs([input], outputs);
        stopwatch.stop();
        _lastInferenceLatencyMs = stopwatch.elapsedMilliseconds;

        results = _parseMultiOutput(outputs, outputTensors, threshold, now);
      }

      return results;
    } catch (e) {
      _lastError = 'Inference failed: $e';
      debugPrint('[PalmTflite] Inference error: $e');
      rethrow;
    }
  }

  Object _prepareInput(TensorImageBuffer imageBuffer, int targetH, int targetW, Tensor inTensor) {
    final int origW = imageBuffer.width;
    final int origH = imageBuffer.height;
    final Uint8List rgb = imageBuffer.rgbBytes;

    final bool isFloat = inTensor.type == TensorType.float32;
    final double scale = inTensor.params.scale > 0 ? inTensor.params.scale : 1.0;
    final int zeroPoint = inTensor.params.zeroPoint;

    if (isFloat) {
      // Shape: [1, targetH, targetW, 3] as Float32List
      final list = List.generate(
        1,
        (_) => List.generate(
          targetH,
          (y) {
            final int srcY = (y * origH ~/ targetH).clamp(0, origH - 1);
            final int rowOffset = srcY * origW;
            return List.generate(
              targetW,
              (x) {
                final int srcX = (x * origW ~/ targetW).clamp(0, origW - 1);
                final int idx = (rowOffset + srcX) * 3;
                return [
                  rgb[idx] / 255.0,
                  rgb[idx + 1] / 255.0,
                  rgb[idx + 2] / 255.0,
                ];
              },
              growable: false,
            );
          },
          growable: false,
        ),
        growable: false,
      );
      return list;
    } else {
      // UINT8 / INT8 Quantized Input
      final list = List.generate(
        1,
        (_) => List.generate(
          targetH,
          (y) {
            final int srcY = (y * origH ~/ targetH).clamp(0, origH - 1);
            final int rowOffset = srcY * origW;
            return List.generate(
              targetW,
              (x) {
                final int srcX = (x * origW ~/ targetW).clamp(0, origW - 1);
                final int idx = (rowOffset + srcX) * 3;
                if (inTensor.type == TensorType.int8) {
                  return [
                    ((rgb[idx] / 255.0) / scale + zeroPoint).round().clamp(-128, 127),
                    ((rgb[idx + 1] / 255.0) / scale + zeroPoint).round().clamp(-128, 127),
                    ((rgb[idx + 2] / 255.0) / scale + zeroPoint).round().clamp(-128, 127),
                  ];
                } else {
                  // Standard UINT8 [0..255]
                  return [rgb[idx], rgb[idx + 1], rgb[idx + 2]];
                }
              },
              growable: false,
            );
          },
          growable: false,
        ),
        growable: false,
      );
      return list;
    }
  }

  Map<int, Object> _allocateMultiOutputs(List<Tensor> outTensors) {
    final outputs = <int, Object>{};
    for (int i = 0; i < outTensors.length; i++) {
      final t = outTensors[i];
      if (i == _boxesTensorIdx) {
        final numBoxes = t.shape.length >= 2 && t.shape[1] > 0 ? t.shape[1] : 10;
        outputs[i] = List.generate(1, (_) => List.generate(numBoxes, (_) => List<double>.filled(4, 0.0)));
      } else if (i == _countTensorIdx) {
        outputs[i] = List<double>.filled(1, 0.0);
      } else {
        // Classes or Scores (2D [1, N])
        final numElements = t.shape.length >= 2 && t.shape[1] > 0 ? t.shape[1] : 10;
        outputs[i] = List.generate(1, (_) => List<double>.filled(numElements, 0.0));
      }
    }
    return outputs;
  }

  Object _allocateSingleOutput(List<int> shape, Tensor tensor) {
    if (shape.isEmpty) return [0.0];

    dynamic allocateDim(List<int> dims) {
      if (dims.length == 1) {
        if (tensor.type == TensorType.float32) {
          return List<double>.filled(dims[0], 0.0);
        } else if (tensor.type == TensorType.int8 || tensor.type == TensorType.uint8) {
          return List<int>.filled(dims[0], 0);
        } else {
          return List<num>.filled(dims[0], 0);
        }
      }
      return List.generate(dims[0], (_) => allocateDim(dims.sublist(1)));
    }

    return allocateDim(shape);
  }

  List<DetectedTreeBox> _parseSingleOutput(
    Object rawOutput,
    List<int> shape,
    double threshold,
    DateTime now,
    Tensor outTensor,
  ) {
    final List<DetectedTreeBox> detections = [];
    if (shape.length < 3) return detections;

    final double scale = outTensor.params.scale > 0 ? outTensor.params.scale : 1.0;
    final int zeroPoint = outTensor.params.zeroPoint;
    final bool isQuantized = outTensor.type == TensorType.int8 || outTensor.type == TensorType.uint8;

    double dequant(dynamic val) {
      if (val is double) return val;
      if (val is num) {
        return isQuantized ? (val - zeroPoint) * scale : val.toDouble();
      }
      return 0.0;
    }

    final output3D = rawOutput as List;
    if (output3D.isEmpty) return detections;
    final matrix = output3D[0] as List;

    int candidateCount = 0;
    double maxScoreSeen = 0.0;

    if (shape[1] == 6 || shape[1] < shape[2]) {
      // Shape: [1, 6, 2100]
      final int numAttributes = matrix.length;
      final int numCandidates = (matrix[0] as List).length;

      for (int i = 0; i < numCandidates; i++) {
        final double score0 = dequant(matrix[4][i]);
        final double score1 = numAttributes > 5 ? dequant(matrix[5][i]) : 0.0;
        final double maxScore = score0 > score1 ? score0 : score1;
        final int classId = score0 > score1 ? 0 : 1;

        if (maxScore > maxScoreSeen) maxScoreSeen = maxScore;

        if (maxScore >= threshold) {
          candidateCount++;
          final double cx = dequant(matrix[0][i]);
          final double cy = dequant(matrix[1][i]);
          final double w = dequant(matrix[2][i]);
          final double h = dequant(matrix[3][i]);

          final double normX = (cx - w / 2).clamp(0.0, 1.0);
          final double normY = (cy - h / 2).clamp(0.0, 1.0);
          final double normW = w.clamp(0.0, 1.0 - normX);
          final double normH = h.clamp(0.0, 1.0 - normY);

          final String className = classId < _labels.length ? _labels[classId] : 'palm_base';

          detections.add(DetectedTreeBox(
            classId: classId,
            className: className,
            confidence: maxScore,
            boundingBox: NormalizedBoundingBox(
              xmin: normX,
              ymin: normY,
              xmax: (normX + normW).clamp(0.0, 1.0),
              ymax: (normY + normH).clamp(0.0, 1.0),
            ),
            timestamp: now,
          ));
        }
      }
    }

    _lastRawCount = candidateCount;
    _lastMaxScore = maxScoreSeen;
    return _applyNms(detections, 0.45);
  }

  /// Decodes SSD MobileNet 4-tensor output with full diagnostics & score distribution logging
  List<DetectedTreeBox> _parseMultiOutput(
    Map<int, Object> outputs,
    List<Tensor> outTensors,
    double threshold,
    DateTime now,
  ) {
    final List<DetectedTreeBox> detections = [];
    try {
      final boxesObj = outputs[_boxesTensorIdx];
      var classesObj = outputs[_classesTensorIdx];
      var scoresObj = outputs[_scoresTensorIdx];
      final countObj = outputs[_countTensorIdx];

      if (boxesObj == null || classesObj == null || scoresObj == null) {
        debugPrint('[PalmTflite] Missing SSD output tensors in results map');
        return [];
      }

      final boxes = (boxesObj as List)[0] as List;
      var classes = (classesObj as List)[0] as List;
      var scores = (scoresObj as List)[0] as List;

      // Auto-detect swapped Classes vs Scores (Safeguard)
      if (scores.isNotEmpty && classes.isNotEmpty) {
        final double score0 = (scores[0] as num).toDouble();
        final double class0 = (classes[0] as num).toDouble();
        // If score is an exact integer (0.0, 1.0) but class is a decimal confidence (e.g. 0.73)
        if ((score0 == 0.0 || score0 == 1.0) && (class0 > 0.0 && class0 < 1.0 && class0 != 0.0 && class0 != 1.0)) {
          final temp = classes;
          classes = scores;
          scores = temp;
        }
      }
      
      int count = 10;
      if (countObj is List && countObj.isNotEmpty) {
        final countVal = countObj[0];
        count = countVal is num ? countVal.toInt() : boxes.length;
      }
      count = count.clamp(0, min(boxes.length, scores.length));

      // Output Diagnostics Logging
      final diagSb = StringBuffer();
      diagSb.writeln('=== SSD OUTPUT DIAGNOSTICS (num_detections=$count) ===');
      
      double maxScore = 0.0;
      int highestClassId = 0;
      double scoreSum = 0.0;
      int rawCandidateCount = 0;
      int palmCandidateCount = 0;
      final classScoreMap = <int, double>{};

      final int maxInspect = min(10, min(boxes.length, scores.length));
      for (int i = 0; i < maxInspect; i++) {
        final score = (scores[i] as num).toDouble();
        final classId = (classes[i] as num).toInt();
        final box = boxes[i] as List;
        final double ymin = (box[0] as num).toDouble();
        final double xmin = (box[1] as num).toDouble();
        final double ymax = (box[2] as num).toDouble();
        final double xmax = (box[3] as num).toDouble();

        diagSb.writeln('DET[$i]: class=$classId score=${score.toStringAsFixed(4)} box=[ymin=${ymin.toStringAsFixed(3)}, xmin=${xmin.toStringAsFixed(3)}, ymax=${ymax.toStringAsFixed(3)}, xmax=${xmax.toStringAsFixed(3)}]');

        if (score > maxScore) {
          maxScore = score;
          highestClassId = classId;
        }
        scoreSum += score;
        if (score >= 0.05) {
          rawCandidateCount++;
          if (!classScoreMap.containsKey(classId) || score > classScoreMap[classId]!) {
            classScoreMap[classId] = score;
          }
        }

        // Filter candidate by threshold
        if (score >= threshold) {
          final String className = classId < _labels.length ? _labels[classId] : (classId == 0 ? 'palm_base' : 'palm_trunk');
          final bool isPalm = classId == 0 || classId == 1 || className.contains('palm');
          if (isPalm) {
            palmCandidateCount++;
          }

          detections.add(DetectedTreeBox(
            classId: classId,
            className: className,
            confidence: score,
            boundingBox: NormalizedBoundingBox(
              xmin: xmin.clamp(0.0, 1.0),
              ymin: ymin.clamp(0.0, 1.0),
              xmax: xmax.clamp(0.0, 1.0),
              ymax: ymax.clamp(0.0, 1.0),
            ),
            timestamp: now,
          ));
        }
      }

      final double avgScore = maxInspect > 0 ? scoreSum / maxInspect : 0.0;
      diagSb.writeln('--- SCORE DISTRIBUTION ---');
      diagSb.writeln('  maxScore: ${maxScore.toStringAsFixed(4)} (class=$highestClassId)');
      diagSb.writeln('  averageScore: ${avgScore.toStringAsFixed(4)}');
      diagSb.writeln('  rawCandidates(>=0.05): $rawCandidateCount | palmCandidates: $palmCandidateCount');

      _lastMaxScore = maxScore;
      _lastRawCount = rawCandidateCount;
      _lastPalmCount = palmCandidateCount;
      _lastNonPalmCount = (rawCandidateCount - palmCandidateCount).clamp(0, rawCandidateCount);
      _highestClass = highestClassId < _labels.length ? _labels[highestClassId] : 'class_$highestClassId';
      _rawClassesSummary = classScoreMap.entries
          .map((e) => 'c${e.key}:${(e.value * 100).toStringAsFixed(0)}%')
          .join(', ');

      if (_frameCounter % 15 == 1) {
        debugPrint(diagSb.toString());
      }
    } catch (e, stack) {
      debugPrint('[PalmTflite] Error parsing SSD multi-tensor output: $e\n$stack');
    }

    return _applyNms(detections, 0.45);
  }

  List<DetectedTreeBox> _applyNms(List<DetectedTreeBox> boxes, double iouThreshold) {
    if (boxes.length <= 1) return boxes;
    boxes.sort((a, b) => b.confidence.compareTo(a.confidence));

    final List<DetectedTreeBox> selected = [];
    final List<bool> suppressed = List<bool>.filled(boxes.length, false);

    for (int i = 0; i < boxes.length; i++) {
      if (suppressed[i]) continue;
      selected.add(boxes[i]);

      for (int j = i + 1; j < boxes.length; j++) {
        if (suppressed[j]) continue;
        if (boxes[i].boundingBox.computeIoU(boxes[j].boundingBox) > iouThreshold) {
          suppressed[j] = true;
        }
      }
    }
    return selected;
  }

  @override
  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _isReady = false;
    _modelStatus = 'DISPOSED';
  }
}
