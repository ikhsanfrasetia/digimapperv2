import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/tree_mapping_record.dart';
import '../providers/tree_mapping_providers.dart';
import '../providers/tree_detector_provider.dart';

class TreeMappingSimulatorScreen extends ConsumerStatefulWidget {
  const TreeMappingSimulatorScreen({super.key});

  @override
  ConsumerState<TreeMappingSimulatorScreen> createState() =>
      _TreeMappingSimulatorScreenState();
}

class _TreeMappingSimulatorScreenState
    extends ConsumerState<TreeMappingSimulatorScreen> {
  @override
  void initState() {
    super.initState();
    // Enable simulation mode on enter
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(treeMappingModeProvider.notifier).state = TreeMappingMode.fullSimulation;
    });
  }

  @override
  void dispose() {
    // Disable simulation mode on exit
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(treeMappingModeProvider.notifier).state = TreeMappingMode.production;
    });
    super.dispose();
  }

  Future<void> _startSession() async {
    await ref.read(mappingSessionProvider.notifier).startSession();
    await ref.read(treeDetectorProvider.notifier).startDetectionPipeline();
  }

  void _pauseSession() {
    ref.read(mappingSessionProvider.notifier).pauseSession();
    ref.read(treeDetectorProvider.notifier).pausePipeline();
  }

  void _resetSession() async {
    _pauseSession();
    await ref.read(mappingSessionProvider.notifier).finishSession();
  }

  @override
  Widget build(BuildContext context) {
    final sessionState = ref.watch(mappingSessionProvider);
    final posFix = ref.watch(currentPositionFixProvider);
    final syncStats = ref.watch(syncStatsProvider);
    final detectorState = ref.watch(treeDetectorProvider);

    int duplicates = 0;
    for (final tree in ref.watch(confirmedTreesListProvider)) {
      if (tree.status == TreeRecordStatus.duplicate) {
        duplicates++;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tree Mapping Simulator'),
        backgroundColor: Colors.amber[900],
      ),
      backgroundColor: Colors.black,
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              color: Colors.amberAccent.withValues(alpha: 0.2),
              child: const Text(
                'SIMULATION MODE\nNO PHYSICAL HARDWARE REQUIRED',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.amberAccent,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            const SizedBox(height: 24),
            
            // Stats Grid
            _buildStatRow('Speed', '${posFix?.speed?.toStringAsFixed(1) ?? '1.0'} m/s'),
            _buildStatRow('Heading', '${posFix?.heading?.toStringAsFixed(0) ?? '45'}°'),
            _buildStatRow('GPS Accuracy', '${posFix?.accuracy.toStringAsFixed(1) ?? '3.0'} m'),
            _buildStatRow('Trees Generated', '${detectorState.rawDetections.length} in frame'),
            const Divider(color: Colors.white24, height: 32),
            
            _buildStatRow('Confirmed', '${sessionState.confirmedTreeCount}'),
            _buildStatRow('Duplicates', '$duplicates'),
            _buildStatRow('Pending Sync', '${syncStats.pending}'),
            
            const Spacer(),
            
            // Controls
            if (sessionState.status == MappingStatus.idle || sessionState.status == MappingStatus.finishing)
              ElevatedButton(
                onPressed: _startSession,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('START', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: sessionState.status == MappingStatus.active ? _pauseSession : _startSession,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: sessionState.status == MappingStatus.active ? Colors.amber : Colors.green,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: Text(sessionState.status == MappingStatus.active ? 'PAUSE' : 'RESUME', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _resetSession,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text('RESET', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 16)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
