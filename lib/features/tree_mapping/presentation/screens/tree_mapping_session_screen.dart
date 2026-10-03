import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../domain/models/tree_mapping_record.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../../domain/models/tree_side_classification.dart';
import '../../domain/models/position_fix.dart';
import '../../domain/services/camera_stream_service.dart';
import '../providers/camera_stream_provider.dart';
import '../providers/tree_detector_provider.dart';
import '../providers/tree_tracker_provider.dart';
import '../providers/tree_mapping_providers.dart';
import '../widgets/ai_stats_hud_widget.dart';
import '../widgets/camera_viewfinder_widget.dart';
import '../widgets/detection_overlay_painter.dart';
import '../widgets/tree_mapping_hud.dart';
import '../widgets/tree_mapping_mini_map_widget.dart';
import '../../../gnss/domain/providers/gnss_providers.dart';
import '../../../gnss/domain/models/gnss_status_data.dart';
import 'tree_mapping_history_screen.dart';
import 'tree_mapping_session_summary_screen.dart';
import '../../../map/presentation/widgets/fallback_tile_provider.dart';

enum SessionViewMode { camera, split, liveMap }

/// Phase 1C.5 — Complete Persistent Tree Mapping, Live Map, and History Integration.
class TreeMappingSessionScreen extends ConsumerStatefulWidget {
  const TreeMappingSessionScreen({super.key});

  @override
  ConsumerState<TreeMappingSessionScreen> createState() =>
      _TreeMappingSessionScreenState();
}

class _TreeMappingSessionScreenState
    extends ConsumerState<TreeMappingSessionScreen> with WidgetsBindingObserver {
  TreeMappingRecord? _selectedTree;
  bool _showRawDebug = false;
  SessionViewMode _viewMode = SessionViewMode.camera;
  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final sessionState = ref.read(mappingSessionProvider);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (sessionState.status == MappingStatus.active) {
        ref.read(treeDetectorProvider.notifier).pausePipeline();
        ref.read(cameraStreamServiceProvider).stopImageStream();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (sessionState.status == MappingStatus.active) {
        _initializeCameraAndAI();
      }
    }
  }

  Future<void> _initializeCameraAndAI() async {
    final success =
        await ref.read(cameraStreamProvider.notifier).initializeCamera();
    if (success && mounted) {
      await ref.read(treeDetectorProvider.notifier).startDetectionPipeline();
    }
  }

  Future<void> _startSession() async {
    await ref.read(mappingSessionProvider.notifier).startSession();
    await _initializeCameraAndAI();
  }

  void _pauseSession() {
    ref.read(mappingSessionProvider.notifier).pauseSession();
    ref.read(treeDetectorProvider.notifier).pausePipeline();
    ref.read(cameraStreamServiceProvider).stopImageStream();
  }

  void _resumeSession() {
    ref.read(mappingSessionProvider.notifier).resumeSession();
    _initializeCameraAndAI();
  }

  Future<void> _finishSession() async {
    final currentSession = ref.read(mappingSessionProvider).session;
    final totalCounted = ref.read(mappingSessionProvider).confirmedTreeCount;
    final leftCount = ref.read(mappingSessionProvider).leftTreeCount;
    final rightCount = ref.read(mappingSessionProvider).rightTreeCount;

    ref.read(treeDetectorProvider.notifier).pausePipeline();
    ref.read(cameraStreamServiceProvider).stopImageStream();
    await ref.read(mappingSessionProvider.notifier).finishSession();

    if (mounted) {
      if (currentSession != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TreeMappingSessionSummaryScreen(
              session: currentSession.copyWith(
                endedAt: DateTime.now(),
                treeCount: totalCounted,
                status: MappingSessionStatus.finished,
              ),
              totalCounted: totalCounted,
              leftCount: leftCount,
              rightCount: rightCount,
            ),
          ),
        );
      } else {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionState = ref.watch(mappingSessionProvider);
    final cameraState = ref.watch(cameraStreamProvider);
    final cameraService = ref.watch(cameraStreamServiceProvider);
    final positionFix = ref.watch(currentPositionFixProvider);
    final recentCountNotification = ref.watch(recentCountNotificationProvider);
    final confirmedTrees = ref.watch(confirmedTreesListProvider);
    final gnssData = ref.watch(gnssStatusProvider).valueOrNull;

    // Autonomous target updates driven by listener rather than build side-effects
    ref.listen(trackedTreesProvider, (previous, next) {
      final currentSessionState = ref.read(mappingSessionProvider);
      if (currentSessionState.status == MappingStatus.active && next.isNotEmpty) {
        final selector = ref.read(treeSideSelectorProvider);
        final currentPos = ref.read(currentPositionFixProvider);
        final sides = selector.selectTrees(next, devicePosition: currentPos);
        ref.read(selectedSideTreesProvider.notifier).state = sides;

        final passDetector = ref.read(treePassDetectorProvider);
        final session = currentSessionState.session;

        if (session != null) {
          final passedEvents = passDetector.updateTargets(
            leftCandidate: sides.left,
            rightCandidate: sides.right,
            devicePosition: currentPos,
            sessionId: session.id,
          );

          // Update active target providers for UI rendering
          ref.read(leftActiveTreeTargetProvider.notifier).state = passDetector.leftActiveTarget;
          ref.read(rightActiveTreeTargetProvider.notifier).state = passDetector.rightActiveTarget;

          // Dispatch automatic pass events
          for (final event in passedEvents) {
            ref.read(mappingSessionProvider.notifier).onTreePassed(event);
          }
        }

        // Update AI metrics
        final metric = ref.read(treeDetectorProvider).metric;
        ref.read(mappingSessionProvider.notifier).updateAiMetrics(
              fps: metric.aiFps,
              inferenceMs: metric.inferenceTimeMs.toInt(),
            );
      }
    });

    final userLatLng = positionFix != null
        ? LatLng(positionFix.latitude, positionFix.longitude)
        : (confirmedTrees.isNotEmpty
            ? LatLng(confirmedTrees.last.latitude, confirmedTrees.last.longitude)
            : const LatLng(3.5951, 98.6722));

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: sessionState.status == MappingStatus.active ||
                sessionState.status == MappingStatus.paused
            ? (_viewMode == SessionViewMode.camera
                ? _buildCameraModeLayout(
                    cameraState: cameraState,
                    cameraService: cameraService,
                    sessionState: sessionState,
                    positionFix: positionFix,
                    gnssData: gnssData,
                    recentCountNotification: recentCountNotification,
                  )
                : Column(
                    children: [
                      // 1. Top Header Bar (Mode Selector + Actions)
                      _buildHeaderBar(sessionState),
                      const SizedBox(height: 8),

                      // 2. Main Content Area Based on Mode
                      Expanded(
                        child: _viewMode == SessionViewMode.split
                            ? Column(
                                children: [
                                  // Top Half: Camera Viewport
                                  Expanded(
                                    flex: 5,
                                    child: _buildPortraitCameraViewport(
                                      cameraState,
                                      cameraService,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  // Bottom Half: Live Map View
                                  Expanded(
                                    flex: 5,
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(horizontal: 16),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.3)),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: _buildLiveMapView(userLatLng, positionFix?.heading, confirmedTrees),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: _buildActionButtons(sessionState),
                                  ),
                                ],
                              )
                            : Stack(
                                children: [
                                  _buildLiveMapView(userLatLng, positionFix?.heading, confirmedTrees),
                                  Positioned(
                                    bottom: 12,
                                    left: 16,
                                    right: 16,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Consumer(
                                          builder: (context, ref, _) {
                                            final leftActive = ref.watch(leftActiveTreeTargetProvider);
                                            final rightActive = ref.watch(rightActiveTreeTargetProvider);
                                            return TreeMappingHud(
                                              totalCounted: sessionState.confirmedTreeCount,
                                              leftCount: sessionState.leftTreeCount,
                                              rightCount: sessionState.rightTreeCount,
                                              leftTarget: leftActive,
                                              rightTarget: rightActive,
                                              positionFix: positionFix,
                                              recentCountNotification: recentCountNotification,
                                              onOpenDebug: () => setState(() => _showRawDebug = !_showRawDebug),
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 12),
                                        _buildActionButtons(sessionState),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ))
            : _buildIdleScreen(),
      ),
    );
  }

  Widget _buildCameraModeLayout({
    required CameraStreamState cameraState,
    required CameraStreamService cameraService,
    required MappingSessionState sessionState,
    required PositionFix? positionFix,
    required GnssStatusData? gnssData,
    required String? recentCountNotification,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Fullscreen Portrait Camera Viewfinder (Completely isolated native texture layer)
        if (cameraState.status == CameraStreamStatus.ready &&
            cameraService.controller != null)
          CameraViewfinderWidget(controller: cameraService.controller!)
        else
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.tealAccent),
                SizedBox(height: 12),
                Text('Starting Camera Viewport...',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),

        // 2. Detection & Tracking Overlay (Isolated Consumer, synchronized with previewSize)
        if (cameraService.isInitialized)
          Consumer(
            builder: (context, ref, _) {
              final detectorState = ref.watch(treeDetectorProvider);
              final trackedTrees = ref.watch(trackedTreesProvider);
              final leftActive = ref.watch(leftActiveTreeTargetProvider);
              final rightActive = ref.watch(rightActiveTreeTargetProvider);
              final rawPreviewSize = cameraService.controller?.value.previewSize;
              final displayPreviewSize = rawPreviewSize != null
                  ? Size(rawPreviewSize.height, rawPreviewSize.width)
                  : Size.zero;

              return CustomPaint(
                painter: DetectionOverlayPainter(
                  leftTarget: leftActive,
                  rightTarget: rightActive,
                  trackedObjects: trackedTrees,
                  rawBoxes: detectorState.rawDetections,
                  showRawDebug: _showRawDebug,
                  previewSize: displayPreviewSize,
                ),
              );
            },
          ),

        // 3. Compact Fixed Mini Map Overlay (Permanently anchored at top-left, no jumping)
        const Positioned(
          top: 56,
          left: 16,
          child: TreeMappingMiniMapWidget(
            width: 78,
            height: 96,
          ),
        ),

        // 4. Floating Header Bar (Top Navigation & Mode Switcher)
        Positioned(
          top: 4,
          left: 0,
          right: 0,
          child: _buildHeaderBar(sessionState),
        ),

        // 5. Floating Bottom Controls & HUD Overlay (Overlaid on camera preview)
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.only(top: 14, bottom: 10),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0xCC080E16),
                  Color(0xF5080E16),
                ],
                stops: [0.0, 0.28, 1.0],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // AI Performance Telemetry HUD (Isolated Consumer)
                Consumer(
                  builder: (context, ref, _) {
                    final detectorState = ref.watch(treeDetectorProvider);
                    final leftActive = ref.watch(leftActiveTreeTargetProvider);
                    final rightActive = ref.watch(rightActiveTreeTargetProvider);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: AiStatsHudWidget(
                        metric: detectorState.metric,
                        activeTrackCount:
                            (leftActive != null ? 1 : 0) + (rightActive != null ? 1 : 0),
                        rawObjCount: detectorState.rawDetections.length,
                        showRawDebug: _showRawDebug,
                        positionFix: positionFix,
                        gnssData: gnssData,
                        onRunStaticTest: () =>
                            ref.read(treeDetectorProvider.notifier).runStaticTest(),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 6),

                // Tree Mapping HUD (Counted Palm Trees, Targets & GPS)
                Consumer(
                  builder: (context, ref, _) {
                    final leftActive = ref.watch(leftActiveTreeTargetProvider);
                    final rightActive = ref.watch(rightActiveTreeTargetProvider);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TreeMappingHud(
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
                    );
                  },
                ),
                const SizedBox(height: 8),

                // Action Buttons (PAUSE / RESUME / FINISH)
                _buildActionButtons(sessionState),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderBar(MappingSessionState sessionState) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () {
              if (sessionState.status == MappingStatus.active ||
                  sessionState.status == MappingStatus.paused) {
                _showExitConfirmation();
              } else {
                Navigator.of(context).pop();
              }
            },
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xDD101820),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
              child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
            ),
          ),

          // View Mode Switcher
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xDD101820),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: Colors.tealAccent.withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _modeButton(
                  icon: Icons.camera_alt,
                  label: 'CAM',
                  isSelected: _viewMode == SessionViewMode.camera,
                  onTap: () => setState(() => _viewMode = SessionViewMode.camera),
                ),
                _modeButton(
                  icon: Icons.vertical_split,
                  label: 'SPLIT',
                  isSelected: _viewMode == SessionViewMode.split,
                  onTap: () => setState(() => _viewMode = SessionViewMode.split),
                ),
                _modeButton(
                  icon: Icons.map,
                  label: 'MAP',
                  isSelected: _viewMode == SessionViewMode.liveMap,
                  onTap: () => setState(() => _viewMode = SessionViewMode.liveMap),
                ),
              ],
            ),
          ),

          // Right actions: History list & Debug toggle
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const TreeMappingHistoryScreen(),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xDD101820),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.5)),
                  ),
                  child: const Icon(Icons.history,
                      color: Colors.tealAccent, size: 20),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _showRawDebug = !_showRawDebug;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _showRawDebug ? Colors.teal.withValues(alpha: 0.4) : const Color(0xDD101820),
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
        ],
      ),
    );
  }

  Widget _buildPortraitCameraViewport(
    CameraStreamState cameraState,
    CameraStreamService cameraService,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1824),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.tealAccent.withValues(alpha: 0.4),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Camera Viewfinder (Base Layer in Full Portrait)
            if (cameraState.status == CameraStreamStatus.ready &&
                cameraService.controller != null)
              CameraViewfinderWidget(controller: cameraService.controller!)
            else
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.tealAccent),
                    SizedBox(height: 12),
                    Text('Starting Camera Viewport...',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),

            // 2. Mini Map Overlay (Fixed position, non-moving)
            const Positioned(
              top: 10,
              left: 10,
              child: TreeMappingMiniMapWidget(
                width: 78,
                height: 96,
              ),
            ),

            // 3. Detection & Tracking Overlay (Isolated Consumer, synchronized with previewSize)
            if (cameraService.isInitialized)
              Consumer(
                builder: (context, ref, _) {
                  final detectorState = ref.watch(treeDetectorProvider);
                  final trackedTrees = ref.watch(trackedTreesProvider);
                  final leftActive = ref.watch(leftActiveTreeTargetProvider);
                  final rightActive = ref.watch(rightActiveTreeTargetProvider);
                  final rawPreviewSize = cameraService.controller?.value.previewSize;
                  final displayPreviewSize = rawPreviewSize != null
                      ? Size(rawPreviewSize.height, rawPreviewSize.width)
                      : Size.zero;

                  return CustomPaint(
                    painter: DetectionOverlayPainter(
                      leftTarget: leftActive,
                      rightTarget: rightActive,
                      trackedObjects: trackedTrees,
                      rawBoxes: detectorState.rawDetections,
                      showRawDebug: _showRawDebug,
                      previewSize: displayPreviewSize,
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(MappingSessionState sessionState) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (sessionState.status == MappingStatus.active) ...[
          _actionButton(
            icon: Icons.pause,
            label: 'PAUSE',
            color: Colors.amberAccent,
            onTap: _pauseSession,
          ),
          const SizedBox(width: 16),
          _actionButton(
            icon: Icons.stop,
            label: 'FINISH',
            color: Colors.redAccent,
            onTap: () => _showFinishConfirmation(),
          ),
        ] else if (sessionState.status == MappingStatus.paused) ...[
          _actionButton(
            icon: Icons.play_arrow,
            label: 'RESUME',
            color: Colors.greenAccent,
            onTap: _resumeSession,
          ),
          const SizedBox(width: 16),
          _actionButton(
            icon: Icons.stop,
            label: 'FINISH',
            color: Colors.redAccent,
            onTap: () => _showFinishConfirmation(),
          ),
        ],
      ],
    );
  }

  Widget _buildLiveMapView(
    LatLng userLatLng,
    double? heading,
    List<TreeMappingRecord> confirmedTrees,
  ) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: userLatLng,
        initialZoom: 18.5,
        maxZoom: 22.0,
        minZoom: 3.0,
        onTap: (_, _) {
          if (_selectedTree != null) {
            setState(() => _selectedTree = null);
          }
        },
      ),
      children: [
        TileLayer(
          tileProvider: FallbackTileProvider(
            sourceId: 'osm',
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgent: FallbackTileProvider.canonicalUserAgent,
          ),
          maxZoom: 22,
        ),
        MarkerLayer(
          markers: [
            // User Live GPS Position
            Marker(
              point: userLatLng,
              width: 32,
              height: 32,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.blueAccent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blueAccent.withValues(alpha: 0.5),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: const Icon(Icons.navigation, color: Colors.white, size: 16),
              ),
            ),
            // Live Counted Tree Markers
            ...confirmedTrees.map((tree) {
              final isLeft = tree.side == TreeSide.left;
              final markerColor = isLeft ? Colors.cyanAccent : Colors.amberAccent;
              final isSelected = _selectedTree?.id == tree.id;

              return Marker(
                point: LatLng(tree.latitude, tree.longitude),
                width: 48,
                height: 48,
                child: GestureDetector(
                  onTap: () {
                    setState(() => _selectedTree = tree);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xDD0A121D),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isSelected ? Colors.white : markerColor,
                          ),
                        ),
                        child: Text(
                          tree.trackId,
                          style: TextStyle(
                            color: markerColor,
                            fontSize: 7.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Icon(Icons.location_on, color: markerColor, size: 16),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ],
    );
  }

  Widget _buildIdleScreen() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0A1628), Color(0xFF0F1E32)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.park, color: Colors.tealAccent, size: 64),
            const SizedBox(height: 16),
            const Text(
              'AI TREE MAPPING',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Phase 1C.5 — Autonomous Mapping & Live Map',
              style: TextStyle(color: Colors.tealAccent, fontSize: 13),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _startSession,
              icon: const Icon(Icons.play_arrow, size: 28),
              label: const Text('START SESSION',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TreeMappingHistoryScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.history, color: Colors.tealAccent),
              label: const Text('RIWAYAT SENSUS POKOK',
                  style: TextStyle(color: Colors.white70)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.white24),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeButton({
    required IconData icon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? Colors.teal : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: isSelected ? Colors.white : Colors.white60),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.white60,
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xDD101820),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showExitConfirmation() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: const Text('Exit Mapping Session?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'Your active session will be paused. You can resume it later.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _pauseSession();
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
            child: const Text('PAUSE & EXIT'),
          ),
        ],
      ),
    );
  }

  void _showFinishConfirmation() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: const Text('Selesaikan Sesi Sensus?',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'Total pohon terhitung: ${ref.read(mappingSessionProvider).confirmedTreeCount}\n\n'
          'Semua rekaman telah tersimpan permanen di SQLite lokal dan siap dilihat di peta.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('BATAL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _finishSession();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('SELESAIKAN'),
          ),
        ],
      ),
    );
  }
}
