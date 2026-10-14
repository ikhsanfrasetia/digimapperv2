import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/services/palm_tflite_model_adapter.dart';

/// TensorFlow Lite was removed from DigiMapper to keep the APK small.
/// The palm adapter must stay safely disabled.
void main() {
  group('Phase 1C.3 - TFLite removed', () {
    test('Palm adapter is never ready and returns no detections', () async {
      final adapter = PalmTfliteModelAdapter();
      await adapter.initialize();
      expect(adapter.isReady, isFalse);
      expect(adapter.isCountingAllowed, isFalse);
      expect(adapter.modelStatus, 'UNAVAILABLE');
      adapter.dispose();
    });
  });
}
