import 'dart:async';
import '../models/detected_tree_box.dart';
import '../models/tree_tracker_config.dart';
import 'image_preprocessor.dart';
import 'tree_detector_service.dart';

/// Simulates tree detections along the simulated path without running real AI.
///
/// Generates deterministic mock trees alternately on left and right,
/// simulating them coming into view (growing larger) and leaving view.
class SimulatedTreeDetectorAdapter implements TreeDetectorService {
  final List<String> _labels = ['palm_base', 'palm_trunk'];
  bool _isReady = false;
  int _frameCounter = 0;
  
  // Simulation state
  int _leftTreeCounter = 0;
  int _rightTreeCounter = 0;
  
  // Active trees in view
  final List<_SimulatedTree> _activeTrees = [];

  @override
  bool get isReady => _isReady;

  @override
  List<String> get labels => List.unmodifiable(_labels);

  @override
  String get lastError => '';

  @override
  String get diagnostics => '';

  @override
  Future<void> initialize({TreeDetectorConfig config = const TreeDetectorConfig()}) async {
    _isReady = true;
    _frameCounter = 0;
    _leftTreeCounter = 0;
    _rightTreeCounter = 0;
    _activeTrees.clear();
  }

  @override
  Future<List<DetectedTreeBox>> detectObjects(
    TensorImageBuffer imageBuffer, {
    TreeDetectorConfig? config,
  }) async {
    if (!_isReady) return [];
    
    _frameCounter++;
    final now = DateTime.now();

    // Randomly spawn new trees (simulate plantation density)
    if (_frameCounter % 15 == 0) {
      // Spawn left tree
      _leftTreeCounter++;
      _activeTrees.add(_SimulatedTree(
        id: 'L${_leftTreeCounter.toString().padLeft(3, '0')}',
        isLeft: true,
        classId: 0, // palm_base
        spawnFrame: _frameCounter,
      ));
    }
    
    if (_frameCounter % 18 == 0) {
      // Spawn right tree
      _rightTreeCounter++;
      _activeTrees.add(_SimulatedTree(
        id: 'R${_rightTreeCounter.toString().padLeft(3, '0')}',
        isLeft: false,
        classId: 0, // palm_base
        spawnFrame: _frameCounter,
      ));
    }

    final List<DetectedTreeBox> results = [];
    
    // Update and filter active trees
    for (int i = _activeTrees.length - 1; i >= 0; i--) {
      final tree = _activeTrees[i];
      final age = _frameCounter - tree.spawnFrame;
      
      // Trees stay in view for ~20 frames (simulating walking past them)
      if (age > 20) {
        _activeTrees.removeAt(i);
        continue;
      }
      
      // Simulate movement: starts small near center, grows and moves out to the edge
      final double progress = age / 20.0; // 0.0 to 1.0
      
      // Box size grows as we get closer
      final double size = 0.1 + (progress * 0.4); // 0.1 to 0.5
      
      // X position moves from center towards edge
      double cx;
      if (tree.isLeft) {
        cx = 0.4 - (progress * 0.3); // Moves left: 0.4 -> 0.1
      } else {
        cx = 0.6 + (progress * 0.3); // Moves right: 0.6 -> 0.9
      }
      
      // Y position moves down slightly
      final double cy = 0.5 + (progress * 0.2); // 0.5 -> 0.7
      
      final double xmin = (cx - size / 2).clamp(0.0, 1.0);
      final double ymin = (cy - size / 2).clamp(0.0, 1.0);
      final double xmax = (cx + size / 2).clamp(0.0, 1.0);
      final double ymax = (cy + size / 2).clamp(0.0, 1.0);
      
      // Confidence fluctuates but stays reasonably high
      final double confidence = 0.7 + ((_frameCounter % 5) * 0.05);

      results.add(DetectedTreeBox(
        classId: tree.classId,
        className: _labels[tree.classId],
        confidence: confidence,
        boundingBox: NormalizedBoundingBox(
          xmin: xmin,
          ymin: ymin,
          xmax: xmax,
          ymax: ymax,
        ),
        timestamp: now,
      ));
    }

    return results;
  }

  @override
  void dispose() {
    _isReady = false;
    _activeTrees.clear();
  }
}

class _SimulatedTree {
  final String id;
  final bool isLeft;
  final int classId;
  final int spawnFrame;

  _SimulatedTree({
    required this.id,
    required this.isLeft,
    required this.classId,
    required this.spawnFrame,
  });
}
