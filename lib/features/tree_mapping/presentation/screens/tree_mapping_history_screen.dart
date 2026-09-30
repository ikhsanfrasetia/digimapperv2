import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../providers/tree_mapping_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'tree_mapping_history_map_screen.dart';

/// Screen listing all past Tree Mapping sessions stored in SQLite.
class TreeMappingHistoryScreen extends ConsumerStatefulWidget {
  const TreeMappingHistoryScreen({super.key});

  @override
  ConsumerState<TreeMappingHistoryScreen> createState() =>
      _TreeMappingHistoryScreenState();
}

class _TreeMappingHistoryScreenState
    extends ConsumerState<TreeMappingHistoryScreen> {
  List<TreeMappingSession> _sessions = [];
  final Map<String, ({int total, int left, int right})> _sessionStats = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _isLoading = true);
    try {
      final repo = ref.read(treeMappingRepositoryProvider);
      final activeProjectId = ref.read(activeProjectIdProvider);
      final sessions = await repo.getSessionsByProject(activeProjectId);
      final statsMap = <String, ({int total, int left, int right})>{};

      for (final s in sessions) {
        final st = await repo.getSessionTreeStats(s.id);
        statsMap[s.id] = st;
      }

      if (mounted) {
        setState(() {
          _sessions = sessions;
          _sessionStats.addAll(statsMap);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat riwayat: $e')),
        );
      }
    }
  }

  Future<void> _deleteSession(TreeMappingSession session) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101C2C),
        title: const Text('Hapus Sesi Sensus?',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'Semua data pokok dan koordinat untuk sesi "${session.id}" akan dihapus permanen dari SQLite.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('BATAL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('HAPUS'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final repo = ref.read(treeMappingRepositoryProvider);
      final activeProjectId = ref.read(activeProjectIdProvider);
      await repo.deleteSessionScoped(session.id, activeProjectId);
      _loadHistory();
    }
  }

  String _formatDate(DateTime dt) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _formatDuration(DateTime start, DateTime? end) {
    if (end == null) return 'Berlangsung';
    final diff = end.difference(start);
    final min = diff.inMinutes;
    final sec = diff.inSeconds % 60;
    if (min > 0) return '$min m $sec s';
    return '$sec detik';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeProjectIdProvider, (_, __) => _loadHistory());

    final totalTreesAllSessions = _sessionStats.values.fold<int>(
      0,
      (sum, s) => sum + s.total,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0A121D),
      appBar: AppBar(
        title: const Text(
          'RIWAYAT SENSUS POKOK',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
        ),
        backgroundColor: const Color(0xFF101C2C),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.tealAccent),
            onPressed: _loadHistory,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.tealAccent),
            )
          : Column(
              children: [
                // 1. Total Summary Stats Banner
                Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF132B45),
                        const Color(0xFF0F1E32),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.tealAccent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _headerStat('TOTAL SESI', '${_sessions.length}', Colors.white),
                      Container(width: 1, height: 36, color: Colors.white12),
                      _headerStat('TOTAL POKOK', '$totalTreesAllSessions', Colors.tealAccent),
                      Container(width: 1, height: 36, color: Colors.white12),
                      _headerStat('STATUS DB', 'SQLite Lokal', Colors.cyanAccent),
                    ],
                  ),
                ),

                // 2. Session List
                Expanded(
                  child: _sessions.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.park_outlined,
                                  color: Colors.white.withValues(alpha: 0.2),
                                  size: 64),
                              const SizedBox(height: 16),
                              const Text(
                                'Belum Ada Riwayat Sesi Sensus',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Mulai sesi sensus baru dari menu Kamera Mapping.',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _sessions.length,
                          itemBuilder: (context, index) {
                            final session = _sessions[index];
                            final stats = _sessionStats[session.id] ??
                                (total: session.treeCount, left: 0, right: 0);

                            return _sessionCard(session, stats);
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _headerStat(String label, String value, Color valueColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _sessionCard(
    TreeMappingSession session,
    ({int total, int left, int right}) stats,
  ) {
    final isCompleted = session.status == MappingSessionStatus.finished;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF111E2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCompleted
              ? Colors.white12
              : Colors.amberAccent.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TreeMappingHistoryMapScreen(
                sessionId: session.id,
                session: session,
              ),
            ),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Date & Status Badge
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.calendar_today,
                          color: Colors.tealAccent, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        _formatDate(session.startedAt),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? Colors.teal.withValues(alpha: 0.2)
                          : Colors.amber.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isCompleted
                            ? Colors.tealAccent.withValues(alpha: 0.5)
                            : Colors.amberAccent.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      isCompleted ? 'SELESAI' : 'DIJEDA',
                      style: TextStyle(
                        color: isCompleted
                            ? Colors.tealAccent
                            : Colors.amberAccent,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Tree Count and Distribution
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Total Trees Count Badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16273B),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.tealAccent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🌴', style: TextStyle(fontSize: 16)),
                        const SizedBox(width: 6),
                        Text(
                          '${stats.total}',
                          style: const TextStyle(
                            color: Colors.tealAccent,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'POKOK',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 14),

                  // Left / Right breakdown & duration
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Kiri: ${stats.left}',
                              style: const TextStyle(
                                color: Colors.cyanAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Text(' | ',
                                style: TextStyle(color: Colors.white24)),
                            Text(
                              'Kanan: ${stats.right}',
                              style: const TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.timer_outlined,
                                color: Colors.white38, size: 12),
                            const SizedBox(width: 4),
                            Text(
                              _formatDuration(
                                  session.startedAt, session.endedAt),
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Actions: Map icon & Delete icon
                  IconButton(
                    icon: const Icon(Icons.map, color: Colors.tealAccent, size: 22),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TreeMappingHistoryMapScreen(
                            sessionId: session.id,
                            session: session,
                          ),
                        ),
                      );
                    },
                    tooltip: 'Lihat di Peta',
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: Colors.redAccent, size: 20),
                    onPressed: () => _deleteSession(session),
                    tooltip: 'Hapus Sesi',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
