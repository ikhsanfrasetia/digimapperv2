import '../models/detected_tree_box.dart';
import '../models/tree_tracker_config.dart';
import 'image_preprocessor.dart';
import 'tree_detector_service.dart';

/// Palm detection adapter.
///
/// The on-device AI model (TensorFlow Lite, `tflite_flutter`) and the model
/// files were removed from DigiMapper to keep the APK small. This class keeps
/// its public API so the rest of the tree-mapping code still compiles, but it
/// never becomes ready and returns no detections.
class PalmTfliteModelAdapter implements TreeDetectorService {
  static const String primaryModelPath = 'assets/models/palm_pilot_ssd_mobilenet_v2_compatible.tflite';
  static const String fallbackModelPath = 'assets/models/palm_pilot_yolov8n_v2_int8.tflite';
  static const String _unavailable =
      'Deteksi AI pohon tidak tersedia di versi DigiMapper ini (model TFLite dihapus).';

  static const List<String> _defaultLabels = ['palm_base', 'palm_trunk'];

  String _modelStatus = 'UNAVAILABLE';

  @override
  bool get isReady => false;

  bool get isModelValid => false;
  bool get isCountingAllowed => false;

  @override
  List<String> get labels => List.unmodifiable(_defaultLabels);

  @override
  String get lastError => _unavailable;

  @override
  String get diagnostics => _unavailable;

  String get modelStatus => _modelStatus;
  String get activeModelPath => '';
  int get lastInferenceLatencyMs => 0;
  int get currentFrameId => 0;
  int get lastRawCount => 0;
  int get lastPalmCount => 0;
  int get lastNonPalmCount => 0;
  double get lastMaxScore => 0.0;
  String get highestClass => 'none';
  String get rawClassesSummary => '';
  String get inputTensorInfo => '';
  String get outputTensorInfo => '';

  @override
  Future<void> initialize({TreeDetectorConfig config = const TreeDetectorConfig()}) async {
    _modelStatus = 'UNAVAILABLE';
  }

  Future<void> runStaticTest() async {}

  @override
  Future<List<DetectedTreeBox>> detectObjects(
    TensorImageBuffer imageBuffer, {
    TreeDetectorConfig? config,
  }) async {
    return const [];
  }

  @override
  void dispose() {
    _modelStatus = 'DISPOSED';
  }
}
