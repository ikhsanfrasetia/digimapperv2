import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/camera_stream_provider.dart';
import '../providers/tree_detector_provider.dart';
import '../providers/tree_tracker_provider.dart';
import '../providers/tree_mapping_providers.dart';
import '../widgets/ai_stats_hud_widget.dart';
import '../widgets/camera_viewfinder_widget.dart';
import '../widgets/detection_overlay_painter.dart';
import '../widgets/tree_mapping_hud.dart';

class LiveTreeDetectionScreen extends ConsumerStatefulWidget {
  const LiveTreeDetectionScreen({super.key});

  @override
  ConsumerState<LiveTreeDetectionScreen> createState() => _LiveTreeDetectionScreenState();
}

class _LiveTreeDetectionScreenState extends ConsumerState<LiveTreeDetectionScreen>
    with WidgetsBindingObserver {
  bool _showRawDebug = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeCameraAndAI();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      ref.read(treeDetectorProvider.notifier).pausePipeline();
      ref.read(cameraStreamServiceProvider).stopImageStream();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCameraAndAI();
    }
  }

  Future<void> _initializeCameraAndAI() async {
    final success = await ref.read(cameraStreamProvider.notifier).initializeCamera();
    if (success && mounted) {
      await ref.read(treeDetectorProvider.notifier).startDetectionPipeline();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cameraState = ref.watch(cameraStreamProvider);
    final detectorState = ref.watch(treeDetectorProvider);
    final trackedTrees = ref.watch(trackedTreesProvider);
    final cameraService = ref.watch(cameraStreamServiceProvider);
    final config = ref.watch(treeTrackerConfigProvider);
    final positionFix = ref.watch(currentPositionFixProvider);
    final leftActive = ref.watch(leftActiveTreeTargetProvider);
    final rightActive = ref.watch(rightActiveTreeTargetProvider);
    final recentCountNotification = ref.watch(recentCountNotificationProvider);
    final sessionState = ref.watch(mappingSessionProvider);

    // Update nearest tree selection and autonomous pass detection
    if (trackedTrees.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final selector = ref.read(treeSideSelectorProvider);
        final currentPos = ref.read(currentPositionFixProvider);
        final sides = selector.selectTrees(trackedTrees, devicePosition: currentPos);
        ref.read(selectedSideTreesProvider.notifier).state = sides;

        final passDetector = ref.read(treePassDetectorProvider);
        final passedEvents = passDetector.updateTargets(
          leftCandidate: sides.left,
          rightCandidate: sides.right,
          devicePosition: currentPos,
          sessionId: 'LIVE_TEST_SESSION',
        );

        ref.read(leftActiveTreeTargetProvider.notifier).state = passDetector.leftActiveTarget;
        ref.read(rightActiveTreeTargetProvider.notifier).state = passDetector.rightActiveTarget;

        for (final event in passedEvents) {
          ref.read(mappingSessionProvider.notifier).onTreePassed(event);
        }
      });
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Camera Viewfinder Layer
          if (cameraState.status == CameraStreamStatus.ready && cameraService.controller != null)
            CameraViewfinderWidget(controller: cameraService.controller!)
          else if (cameraState.status == CameraStreamStatus.initializing ||
              cameraState.status == CameraStreamStatus.uninitialized)
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.tealAccent),
                  SizedBox(height: 16),
                  Text(
                    'Initializing AI Camera Sensor...',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            )
          else if (cameraState.status == CameraStreamStatus.permissionDenied)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.videocam_off, size: 48, color: Colors.amberAccent),
                    const SizedBox(height: 16),
                    const Text(
                      'Camera Permission Required',
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Please grant camera permission to use the real-time AI tree detector.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: _initializeCameraAndAI,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Grant & Retry'),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
                    ),
                  ],
                ),
              ),
            )
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
                    const SizedBox(height: 16),
                    Text(
                      cameraState.errorMessage ?? 'Camera error occurred',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _initializeCameraAndAI,
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
                      child: const Text('Retry Camera'),
                    ),
                  ],
                ),
              ),
            ),

          // 2. Realtime Detection Overlay Layer (Renders Active Targets)
          if (cameraService.isInitialized)
            CustomPaint(
              painter: DetectionOverlayPainter(
                leftTarget: leftActive,
                rightTarget: rightActive,
                trackedObjects: trackedTrees,
                rawBoxes: detectorState.rawDetections,
                showRawDebug: _showRawDebug,
                previewSize: MediaQuery.of(context).size,
              ),
            ),

          // 3. Top Header Bar
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xCC101820),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.nature, color: Colors.tealAccent, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'AI TREE DETECTOR (PHASE 1C.4)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _showRawDebug = !_showRawDebug;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _showRawDebug ? Colors.teal.withValues(alpha: 0.4) : Colors.black54,
                      shape: BoxShape.circle,
                      border: Border.all(color: _showRawDebug ? Colors.tealAccent : Colors.white24),
                    ),
                    child: Icon(
                      Icons.bug_report,
                      color: _showRawDebug ? Colors.tealAccent : Colors.white70,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 4. Bottom Realtime Performance HUD & POKOK TERHITUNG Counter
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 12,
            left: 12,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AiStatsHudWidget(
                  metric: detectorState.metric,
                  activeTrackCount: (leftActive != null ? 1 : 0) + (rightActive != null ? 1 : 0),
                  isEcoMode: config.isEcoMode,
                  onRunStaticTest: () => ref.read(treeDetectorProvider.notifier).runStaticTest(),
                ),
                const SizedBox(height: 8),
                TreeMappingHud(
                  totalCounted: sessionState.confirmedTreeCount,
                  leftCount: sessionState.leftTreeCount,
                  rightCount: sessionState.rightTreeCount,
                  leftTarget: leftActive,
                  rightTarget: rightActive,
                  positionFix: positionFix,
                  recentCountNotification: recentCountNotification,
                  onOpenDebug: () {
                    setState(() {
                      _showRawDebug = !_showRawDebug;
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
