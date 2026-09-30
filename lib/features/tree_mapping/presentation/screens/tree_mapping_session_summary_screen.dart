import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../providers/tree_mapping_providers.dart';
import 'tree_mapping_history_map_screen.dart';

/// Screen displayed upon finishing an AI Tree Mapping session.
class TreeMappingSessionSummaryScreen extends ConsumerStatefulWidget {
  final TreeMappingSession session;
  final int totalCounted;
  final int leftCount;
  final int rightCount;

  const TreeMappingSessionSummaryScreen({
    super.key,
    required this.session,
    required this.totalCounted,
    required this.leftCount,
    required this.rightCount,
  });

  @override
  ConsumerState<TreeMappingSessionSummaryScreen> createState() =>
      _TreeMappingSessionSummaryScreenState();
}

class _TreeMappingSessionSummaryScreenState
    extends ConsumerState<TreeMappingSessionSummaryScreen> {
  int _dbTotal = 0;
  int _dbLeft = 0;
  int _dbRight = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSessionStats();
  }

  Future<void> _loadSessionStats() async {
    try {
      final repo = ref.read(treeMappingRepositoryProvider);
      final stats = await repo.getSessionTreeStats(widget.session.id);
      if (mounted) {
        setState(() {
          _dbTotal = stats.total > 0 ? stats.total : widget.totalCounted;
          _dbLeft = stats.total > 0 ? stats.left : widget.leftCount;
          _dbRight = stats.total > 0 ? stats.right : widget.rightCount;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _dbTotal = widget.totalCounted;
          _dbLeft = widget.leftCount;
          _dbRight = widget.rightCount;
          _isLoading = false;
        });
      }
    }
  }

  String _formatDuration(DateTime start, DateTime? end) {
    final finish = end ?? DateTime.now();
    final diff = finish.difference(start);
    final minutes = diff.inMinutes;
    final seconds = diff.inSeconds % 60;
    if (minutes > 0) {
      return '$minutes m $seconds s';
    }
    return '$seconds detik';
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final total = _dbTotal;
    final left = _dbLeft;
    final right = _dbRight;
    final leftRatio = total > 0 ? left / total : 0.5;

    return Scaffold(
      backgroundColor: const Color(0xFF0A121D),
      appBar: AppBar(
        title: const Text(
          'RINGKASAN SESI SENSUS',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.1,
          ),
        ),
        backgroundColor: const Color(0xFF101C2C),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white70),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.tealAccent),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Success Hero Banner
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFF132B45),
                          const Color(0xFF0F1E32),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.tealAccent.withValues(alpha: 0.3),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.tealAccent.withValues(alpha: 0.1),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.teal.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.tealAccent.withValues(alpha: 0.6),
                            ),
                          ),
                          child: const Icon(
                            Icons.check_circle_outline,
                            color: Colors.tealAccent,
                            size: 48,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'POKOK TERHITUNG',
                          style: TextStyle(
                            color: Colors.tealAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$total',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 56,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1,
                          ),
                        ),
                        const Text(
                          'Pokok Sawit Teridentifikasi & Tersimpan',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 2. Left vs Right Row Distribution
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111E2E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'DISTRIBUSI BARIS POKOK',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    color: Colors.cyanAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'BARIS KIRI: $left',
                                  style: const TextStyle(
                                    color: Colors.cyanAccent,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    color: Colors.amberAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'BARIS KANAN: $right',
                                  style: const TextStyle(
                                    color: Colors.amberAccent,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: leftRatio,
                            backgroundColor: Colors.amberAccent.withValues(alpha: 0.7),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Colors.cyanAccent,
                            ),
                            minHeight: 8,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 3. Session Details Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111E2E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      children: [
                        _detailRow('ID Sesi', session.id),
                        const Divider(color: Colors.white10, height: 20),
                        _detailRow('Waktu Mulai', _formatDate(session.startedAt)),
                        const Divider(color: Colors.white10, height: 20),
                        _detailRow(
                          'Waktu Selesai',
                          session.endedAt != null
                              ? _formatDate(session.endedAt!)
                              : '-',
                        ),
                        const Divider(color: Colors.white10, height: 20),
                        _detailRow(
                          'Total Durasi',
                          _formatDuration(session.startedAt, session.endedAt),
                        ),
                        const Divider(color: Colors.white10, height: 20),
                        _detailRow(
                          'Penyimpanan SQLite',
                          'Tersimpan Permanen (Lokal)',
                          valueColor: Colors.tealAccent,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  // 4. Primary Action: Open History Map
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => TreeMappingHistoryMapScreen(
                            sessionId: session.id,
                            session: session,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.map, size: 22),
                    label: const Text(
                      'LIHAT HASIL DI PETA',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 4,
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 5. Secondary Action: Close
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('KEMBALI KE MENU UTAMA'),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _detailRow(String label, String value, {Color valueColor = Colors.white}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: valueColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
