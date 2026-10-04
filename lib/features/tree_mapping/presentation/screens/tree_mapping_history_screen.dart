import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../providers/tree_mapping_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'tree_mapping_history_map_screen.dart';

/// Screen listing all past Tree Mapping sessions stored in SQLite.
class TreeMappingHistoryScreen extends ConsumerStatefulWidget {
  const TreeMappingHistoryScreen({super.key});

  static const Color _bgCanvas = Color(0xFFF8FAFC);
  static const Color _surfaceCard = Colors.white;
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _primaryEmerald = Color(0xFF10B981);
  static const Color _softEmerald = Color(0xFFECFDF5);
  static const Color _darkEmerald = Color(0xFF047857);
  static const Color _dangerRed = Color(0xFFEF4444);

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
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Hapus Sesi Sensus?',
          style: TextStyle(color: TreeMappingHistoryScreen._textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Text(
          'Semua data pokok dan koordinat untuk sesi "${session.id}" akan dihapus permanen dari SQLite.',
          style: const TextStyle(color: TreeMappingHistoryScreen._textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('BATAL', style: TextStyle(color: TreeMappingHistoryScreen._textSecondary, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: TreeMappingHistoryScreen._dangerRed,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('HAPUS', style: TextStyle(fontWeight: FontWeight.bold)),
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
    ref.listen(activeProjectIdProvider, (_, _) => _loadHistory());

    final totalTreesAllSessions = _sessionStats.values.fold<int>(
      0,
      (sum, s) => sum + s.total,
    );

    return Scaffold(
      backgroundColor: TreeMappingHistoryScreen._bgCanvas,
      appBar: AppBar(
        title: const Text(
          'RIWAYAT SENSUS POKOK',
          style: TextStyle(
            color: TreeMappingHistoryScreen._textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        shape: const Border(
          bottom: BorderSide(color: TreeMappingHistoryScreen._borderSlate, width: 1),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: TreeMappingHistoryScreen._textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: TreeMappingHistoryScreen._textSecondary),
            onPressed: _loadHistory,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: TreeMappingHistoryScreen._primaryEmerald),
            )
          : Column(
              children: [
                // 1. Total Summary Stats Banner
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: TreeMappingHistoryScreen._surfaceCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: TreeMappingHistoryScreen._borderSlate),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x04000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _headerStat('TOTAL SESI', '${_sessions.length}', TreeMappingHistoryScreen._textPrimary),
                      Container(width: 1, height: 32, color: TreeMappingHistoryScreen._borderSlate),
                      _headerStat('TOTAL POKOK', '$totalTreesAllSessions', TreeMappingHistoryScreen._darkEmerald),
                      Container(width: 1, height: 32, color: TreeMappingHistoryScreen._borderSlate),
                      _headerStat('STATUS DB', 'SQLite Lokal', const Color(0xFF0284C7)),
                    ],
                  ),
                ),

                // 2. Session List
                Expanded(
                  child: _sessions.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.park_outlined, color: Color(0xFF94A3B8), size: 48),
                              SizedBox(height: 12),
                              Text(
                                'Belum Ada Riwayat Sesi Sensus',
                                style: TextStyle(
                                  color: TreeMappingHistoryScreen._textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Mulai sesi sensus baru dari menu Kamera Mapping.',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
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
            color: TreeMappingHistoryScreen._textSecondary,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 17,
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
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: TreeMappingHistoryScreen._surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCompleted
              ? TreeMappingHistoryScreen._borderSlate
              : const Color(0xFFF59E0B).withValues(alpha: 0.4),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x04000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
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
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                          color: TreeMappingHistoryScreen._primaryEmerald, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        _formatDate(session.startedAt),
                        style: const TextStyle(
                          color: TreeMappingHistoryScreen._textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? TreeMappingHistoryScreen._softEmerald
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isCompleted
                            ? TreeMappingHistoryScreen._primaryEmerald
                            : const Color(0xFFF59E0B),
                      ),
                    ),
                    child: Text(
                      isCompleted ? 'SELESAI' : 'DIJEDA',
                      style: TextStyle(
                        color: isCompleted
                            ? TreeMappingHistoryScreen._darkEmerald
                            : const Color(0xFFD97706),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // Tree Count and Distribution
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Total Trees Count Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: TreeMappingHistoryScreen._borderSlate),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🌴', style: TextStyle(fontSize: 14)),
                        const SizedBox(width: 5),
                        Text(
                          '${stats.total}',
                          style: const TextStyle(
                            color: TreeMappingHistoryScreen._darkEmerald,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'POKOK',
                          style: TextStyle(
                            color: TreeMappingHistoryScreen._textSecondary,
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 12),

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
                                color: Color(0xFF0284C7),
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Text(' • ', style: TextStyle(color: TreeMappingHistoryScreen._borderSlate)),
                            Text(
                              'Kanan: ${stats.right}',
                              style: const TextStyle(
                                color: Color(0xFFD97706),
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.timer_outlined, color: TreeMappingHistoryScreen._textSecondary, size: 12),
                            const SizedBox(width: 4),
                            Text(
                              _formatDuration(session.startedAt, session.endedAt),
                              style: const TextStyle(
                                color: TreeMappingHistoryScreen._textSecondary,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Actions: Map icon & Delete icon
                  IconButton(
                    icon: const Icon(Icons.map_outlined, color: TreeMappingHistoryScreen._primaryEmerald, size: 20),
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
                    icon: const Icon(Icons.delete_outline, color: TreeMappingHistoryScreen._dangerRed, size: 20),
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
