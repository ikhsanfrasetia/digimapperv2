import 'dart:convert';
import 'package:flutter/services.dart';

class ModelAssetData {
  final Uint8List modelBytes;
  final List<String> labels;
  final Map<String, dynamic> metadata;

  const ModelAssetData({
    required this.modelBytes,
    required this.labels,
    required this.metadata,
  });
}

/// Responsible for locating and loading AI model assets and labels offline.
class ModelAssetLoader {
  static const String defaultModelPath = 'assets/models/generic_detector.tflite';
  static const String defaultLabelsPath = 'assets/models/generic_labels.txt';
  static const String defaultMetadataPath = 'assets/models/model_metadata.json';

  /// Loads model binary bytes, labels list, and metadata completely offline.
  static Future<ModelAssetData> loadModelAssets({
    String modelPath = defaultModelPath,
    String labelsPath = defaultLabelsPath,
    String metadataPath = defaultMetadataPath,
  }) async {
    // 1. Load model bytes
    final ByteData byteData = await rootBundle.load(modelPath);
    final Uint8List modelBytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );

    // 2. Load labels
    List<String> labels = [];
    try {
      final labelsString = await rootBundle.loadString(labelsPath);
      labels = const LineSplitter().convert(labelsString).map((line) {
        final colonIdx = line.indexOf(':');
        if (colonIdx != -1 && colonIdx + 1 < line.length) {
          return line.substring(colonIdx + 1).trim();
        }
        return line.trim();
      }).where((s) => s.isNotEmpty).toList();
    } catch (_) {
      labels = ['tree', 'trunk', 'plant', 'person', 'vehicle', 'obstacle'];
    }

    // 3. Load metadata
    Map<String, dynamic> metadata = {};
    try {
      final metaString = await rootBundle.loadString(metadataPath);
      metadata = jsonDecode(metaString) as Map<String, dynamic>;
    } catch (_) {
      metadata = {
        'model_name': 'generic_detector',
        'task': 'object_detection',
      };
    }

    return ModelAssetData(
      modelBytes: modelBytes,
      labels: labels,
      metadata: metadata,
    );
  }
}
