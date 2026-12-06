import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/providers/sync_providers.dart';

class SyncConflictsScreen extends ConsumerStatefulWidget {
  const SyncConflictsScreen({super.key});

  @override
  ConsumerState<SyncConflictsScreen> createState() =>
      _SyncConflictsScreenState();
}

class _SyncConflictsScreenState extends ConsumerState<SyncConflictsScreen> {
  final Set<String> _resolvingIds = {};

  static const Color _bgPage = Color(0xFFF8FAFC);
  static const Color _surface = Colors.white;
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _emerald = Color(0xFF10B981);
  static const Color _amber = Color(0xFFF59E0B);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(openConflictsProvider.notifier).refresh(fetchRemote: true);
    });
  }

  Future<void> _resolve(SyncConflict conflict, String resolution) async {
    if (_resolvingIds.contains(conflict.id)) return;
    setState(() => _resolvingIds.add(conflict.id));
    final ok = await ref
        .read(openConflictsProvider.notifier)
        .resolveConflict(conflict, resolution);
    if (!mounted) return;
    setState(() => _resolvingIds.remove(conflict.id));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (resolution == 'KEEP_SERVER'
                    ? 'Konflik diselesaikan dengan data Server.'
                    : 'Data lokal dipertahankan dan dijadwalkan ulang untuk sync.')
              : 'Gagal menyelesaikan konflik. Periksa koneksi jaringan.',
        ),
        backgroundColor: ok ? _emerald : const Color(0xFFEF4444),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conflictsAsync = ref.watch(openConflictsProvider);

    return Scaffold(
      backgroundColor: _bgPage,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        title: const Text(
          'Resolusi Konflik Sync',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat ulang dari server',
            icon: const Icon(Icons.refresh, color: _textPrimary),
            onPressed: () => ref
                .read(openConflictsProvider.notifier)
                .refresh(fetchRemote: true),
          ),
        ],
      ),
      body: conflictsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, size: 48, color: _textSecondary),
                const SizedBox(height: 12),
                Text(
                  'Gagal memuat konflik: $err',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => ref
                      .read(openConflictsProvider.notifier)
                      .refresh(fetchRemote: true),
                  child: const Text('Coba Lagi'),
                ),
              ],
            ),
          ),
        ),
        data: (conflicts) {
          if (conflicts.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 56,
                      color: _emerald,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Tidak ada konflik data',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Seluruh data survei lokal dan server sudah selaras.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _textSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: conflicts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final c = conflicts[index];
              final busy = _resolvingIds.contains(c.id);
              return _ConflictCard(
                conflict: c,
                isResolving: busy,
                onKeepClient: () => _resolve(c, 'KEEP_CLIENT'),
                onKeepServer: () => _resolve(c, 'KEEP_SERVER'),
              );
            },
          );
        },
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  final SyncConflict conflict;
  final bool isResolving;
  final VoidCallback onKeepClient;
  final VoidCallback onKeepServer;

  const _ConflictCard({
    required this.conflict,
    required this.isResolving,
    required this.onKeepClient,
    required this.onKeepServer,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _SyncConflictsScreenState._amber.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _SyncConflictsScreenState._amber.withValues(
                    alpha: 0.12,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  conflict.entityKind,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conflict.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _SyncConflictsScreenState._textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (conflict.reason != null && conflict.reason!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              conflict.reason!,
              style: const TextStyle(
                fontSize: 12,
                color: _SyncConflictsScreenState._textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _PayloadPreviewBox(
                  title:
                      'Lokal (v${conflict.clientVersion ?? 0})',
                  payload: conflict.clientPayload,
                  tint: const Color(0xFF0EA5E9),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PayloadPreviewBox(
                  title:
                      'Server (v${conflict.serverVersion ?? '?'})',
                  payload: conflict.serverPayload,
                  tint: _SyncConflictsScreenState._emerald,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isResolving ? null : onKeepClient,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0369A1),
                    side: const BorderSide(color: Color(0xFFBAE6FD)),
                  ),
                  child: const Text('Pertahankan Lokal'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: isResolving ? null : onKeepServer,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _SyncConflictsScreenState._emerald,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: isResolving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Gunakan Server'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PayloadPreviewBox extends StatelessWidget {
  final String title;
  final Map<String, dynamic> payload;
  final Color tint;

  const _PayloadPreviewBox({
    required this.title,
    required this.payload,
    required this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final name = payload['name']?.toString() ?? '-';
    final category = payload['category']?.toString() ?? '-';
    final notes = payload['notes']?.toString() ?? payload['description']?.toString();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _SyncConflictsScreenState._bgPage,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _SyncConflictsScreenState._borderSlate),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: tint,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Nama: $name',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _SyncConflictsScreenState._textPrimary,
            ),
          ),
          Text(
            'Kategori: $category',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: _SyncConflictsScreenState._textSecondary,
            ),
          ),
          if (notes != null && notes.isNotEmpty)
            Text(
              'Catatan: $notes',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: _SyncConflictsScreenState._textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
