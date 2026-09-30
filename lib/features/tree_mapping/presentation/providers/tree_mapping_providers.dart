import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/tree_mapping_repository.dart';
import '../../data/tree_mapping_sync_service.dart';
import '../../domain/models/active_tree_target.dart';
import '../../domain/models/position_fix.dart';
import '../../domain/models/tree_mapping_record.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../../domain/models/tree_passed_event.dart';
import '../../domain/models/tree_side_classification.dart';
import '../../domain/services/palm_tflite_model_adapter.dart';
import '../../domain/services/position_fix_provider.dart';
import '../../domain/services/tree_confirmation_service.dart';
import '../../domain/services/tree_pass_detector.dart';
import '../../domain/services/tree_side_selector.dart';
import '../../domain/services/simulated_position_fix_provider.dart';
import '../../../settings/domain/providers/settings_provider.dart';
import '../../../projects/domain/providers/project_providers.dart';

// ==================== SIMULATION ====================
enum TreeMappingMode {
  production,       // Real GNSS, Real AI
  fullSimulation,   // Simulated GNSS, Simulated AI
  realAiSimulation, // Simulated GNSS, Real AI
}

final treeMappingModeProvider = StateProvider<TreeMappingMode>((ref) => TreeMappingMode.production);

// ==================== INFRASTRUCTURE PROVIDERS ====================

final treeMappingRepositoryProvider = Provider<TreeMappingRepository>((ref) {
  return TreeMappingRepository();
});

final treeMappingSyncServiceProvider = Provider<TreeMappingSyncService>((ref) {
  return TreeMappingSyncService();
});

final positionFixProviderInstance = Provider<PositionFixProvider>((ref) {
  final mode = ref.watch(treeMappingModeProvider);
  final isSimulation = mode != TreeMappingMode.production;
  
  final PositionFixProvider provider = isSimulation 
      ? SimulatedPositionFixProvider() 
      : PositionFixProvider();
  
  ref.onDispose(() => provider.dispose());
  return provider;
});

final palmDetectorServiceProvider = Provider<PalmTfliteModelAdapter>((ref) {
  final service = PalmTfliteModelAdapter();
  ref.onDispose(() => service.dispose());
  return service;
});

final treeSideSelectorProvider = Provider<TreeSideSelector>((ref) {
  final settings = ref.watch(settingsProvider);
  return TreeSideSelector(
    maxCountingDistanceMeters: settings.maxTreeCountingDistanceMeters,
  );
});

final treeConfirmationServiceProvider = Provider<TreeConfirmationService>((ref) {
  return TreeConfirmationService();
});

final treePassDetectorProvider = Provider<TreePassDetector>((ref) {
  final settings = ref.watch(settingsProvider);
  return TreePassDetector(
    maxTreeCountingDistanceMeters: settings.maxTreeCountingDistanceMeters,
    sameTreeAssociationRadius: settings.sameTreeAssociationRadius,
  );
});

// ==================== STATE PROVIDERS ====================

final currentPositionFixProvider = StateProvider<PositionFix?>((ref) => null);

final mappingSessionProvider =
    StateNotifierProvider<MappingSessionNotifier, MappingSessionState>((ref) {
  return MappingSessionNotifier(ref);
});

final confirmedTreesListProvider = StateProvider<List<TreeMappingRecord>>((ref) => []);

final syncStatsProvider = StateProvider<({int synced, int pending, int failed})>(
  (ref) => (synced: 0, pending: 0, failed: 0),
);

final selectedSideTreesProvider = StateProvider<({SideCandidate? left, SideCandidate? right})>(
  (ref) => (left: null, right: null),
);

final leftActiveTreeTargetProvider = StateProvider<ActiveTreeTarget?>((ref) => null);
final rightActiveTreeTargetProvider = StateProvider<ActiveTreeTarget?>((ref) => null);
final recentCountNotificationProvider = StateProvider<String?>((ref) => null);

/// Provider for list of tree mapping sessions for the active project.
final treeMappingSessionsProvider = FutureProvider.autoDispose<List<TreeMappingSession>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  final repo = ref.watch(treeMappingRepositoryProvider);
  return await repo.getSessionsByProject(activeProjectId);
});

// ==================== MAPPING SESSION STATE ====================

enum MappingStatus { idle, starting, active, paused, finishing }

class MappingSessionState {
  final MappingStatus status;
  final TreeMappingSession? session;
  final int confirmedTreeCount;
  final int leftTreeCount;
  final int rightTreeCount;
  final double? aiFps;
  final int? inferenceMs;
  final String? errorMessage;

  const MappingSessionState({
    this.status = MappingStatus.idle,
    this.session,
    this.confirmedTreeCount = 0,
    this.leftTreeCount = 0,
    this.rightTreeCount = 0,
    this.aiFps,
    this.inferenceMs,
    this.errorMessage,
  });

  MappingSessionState copyWith({
    MappingStatus? status,
    TreeMappingSession? session,
    int? confirmedTreeCount,
    int? leftTreeCount,
    int? rightTreeCount,
    double? aiFps,
    int? inferenceMs,
    String? errorMessage,
  }) {
    return MappingSessionState(
      status: status ?? this.status,
      session: session ?? this.session,
      confirmedTreeCount: confirmedTreeCount ?? this.confirmedTreeCount,
      leftTreeCount: leftTreeCount ?? this.leftTreeCount,
      rightTreeCount: rightTreeCount ?? this.rightTreeCount,
      aiFps: aiFps ?? this.aiFps,
      inferenceMs: inferenceMs ?? this.inferenceMs,
      errorMessage: errorMessage,
    );
  }
}

class MappingSessionNotifier extends StateNotifier<MappingSessionState> {
  final Ref ref;
  StreamSubscription<PositionFix>? _positionSub;
  Timer? _notificationClearTimer;

  MappingSessionNotifier(this.ref) : super(const MappingSessionState());

  Future<void> startSession() async {
    state = state.copyWith(status: MappingStatus.starting);

    try {
      final sessionId = 'SESSION-${DateTime.now().millisecondsSinceEpoch}';
      final activeProjectId = ref.read(activeProjectIdProvider);
      final now = DateTime.now();
      final session = TreeMappingSession(
        id: sessionId,
        projectId: activeProjectId,
        startedAt: now,
        createdAt: now,
      );

      // Save session to database
      await ref.read(treeMappingRepositoryProvider).saveSession(session);

      // Start position provider
      final posProvider = ref.read(positionFixProviderInstance);
      await posProvider.start();

      _positionSub = posProvider.fixStream.listen((fix) {
        ref.read(currentPositionFixProvider.notifier).state = fix;
      });

      // Reset pass detector & confirmation service
      ref.read(treePassDetectorProvider).reset();
      ref.read(treeConfirmationServiceProvider).reset();

      // Load existing confirmed trees for duplicate checking (scoped to active project)
      final existingTrees = await ref.read(treeMappingRepositoryProvider).getConfirmedRecordsByProject(activeProjectId);
      ref.read(treePassDetectorProvider).loadExistingTrees(existingTrees);
      ref.read(treeConfirmationServiceProvider).loadExistingTrees(existingTrees);
      ref.read(confirmedTreesListProvider.notifier).state = existingTrees;

      state = state.copyWith(
        status: MappingStatus.active,
        session: session,
        confirmedTreeCount: 0,
        leftTreeCount: 0,
        rightTreeCount: 0,
      );

      debugPrint('[MappingSession] Session started: $sessionId');
    } catch (e) {
      state = state.copyWith(
        status: MappingStatus.idle,
        errorMessage: e.toString(),
      );
    }
  }

  void pauseSession() {
    if (state.status != MappingStatus.active) return;
    state = state.copyWith(status: MappingStatus.paused);
  }

  void resumeSession() {
    if (state.status != MappingStatus.paused) return;
    state = state.copyWith(status: MappingStatus.active);
  }

  Future<void> finishSession() async {
    if (state.session == null) return;

    state = state.copyWith(status: MappingStatus.finishing);

    // Stop position provider
    _positionSub?.cancel();
    ref.read(positionFixProviderInstance).stop();

    // Update session as finished
    final now = DateTime.now();
    final finishedSession = state.session!.copyWith(
      endedAt: now,
      status: MappingSessionStatus.finished,
      treeCount: state.confirmedTreeCount,
    );
    await ref.read(treeMappingRepositoryProvider).updateSession(finishedSession);

    // Update sync stats
    final syncStats = await ref.read(treeMappingSyncServiceProvider).getStats();
    ref.read(syncStatsProvider.notifier).state = syncStats;

    state = const MappingSessionState(status: MappingStatus.idle);

    debugPrint('[MappingSession] Session finished.');
  }

  /// Automatically called when a tree is confirmed and passed.
  Future<void> onTreePassed(TreePassedEvent event) async {
    if (state.session == null) return;

    final now = DateTime.now();
    final record = TreeMappingRecord(
      sessionId: state.session!.id,
      trackId: event.trackId,
      side: event.side,
      latitude: event.latitude,
      longitude: event.longitude,
      accuracy: event.accuracy,
      deviceLatitude: event.deviceLatitude,
      deviceLongitude: event.deviceLongitude,
      deviceHeading: event.deviceHeading,
      estimatedDistance: event.estimatedDistance,
      estimatedBearing: event.estimatedBearing,
      confidence: event.confidence,
      detectionClass: event.detectionClass,
      coordinateMethod: 'CAMERA_RAY_ESTIMATE',
      createdAt: event.timestamp,
      updatedAt: now,
      status: TreeRecordStatus.confirmed,
      positionSource: event.positionSource,
      fixQuality: event.fixQuality,
    );

    final recordId = await ref.read(treeMappingRepositoryProvider).saveConfirmedTree(record);
    final updatedRecord = record.copyWith(id: recordId);

    // Update local list
    final currentTrees = ref.read(confirmedTreesListProvider);
    ref.read(confirmedTreesListProvider.notifier).state = [...currentTrees, updatedRecord];

    final isLeft = event.side == TreeSide.left;
    state = state.copyWith(
      confirmedTreeCount: state.confirmedTreeCount + 1,
      leftTreeCount: isLeft ? state.leftTreeCount + 1 : state.leftTreeCount,
      rightTreeCount: !isLeft ? state.rightTreeCount + 1 : state.rightTreeCount,
    );

    // Show temporary +1 POKOK banner
    ref.read(recentCountNotificationProvider.notifier).state = '+1 POKOK (${event.treeId})';
    _notificationClearTimer?.cancel();
    _notificationClearTimer = Timer(const Duration(milliseconds: 800), () {
      ref.read(recentCountNotificationProvider.notifier).state = null;
    });

    // Update sync stats
    final syncStats = await ref.read(treeMappingSyncServiceProvider).getStats();
    ref.read(syncStatsProvider.notifier).state = syncStats;

    debugPrint('[MappingSession] TREE RECORD PERSISTED: ${event.treeId} (Session Total: ${state.confirmedTreeCount})');
  }

  void updateAiMetrics({double? fps, int? inferenceMs}) {
    state = state.copyWith(aiFps: fps, inferenceMs: inferenceMs);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _notificationClearTimer?.cancel();
    super.dispose();
  }
}
