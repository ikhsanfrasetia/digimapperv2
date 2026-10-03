import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/offline_download_job.dart';
import '../../domain/providers/map_download_provider.dart';

class DownloadProgressSheet extends ConsumerWidget {
  const DownloadProgressSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const DownloadProgressSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(mapDownloadProvider);
    final notifier = ref.read(mapDownloadProvider.notifier);

    if (job == null) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Color(0xFF141F2C),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_outlined, color: Colors.white38, size: 40),
            const SizedBox(height: 12),
            const Text('Tidak ada unduhan peta yang sedang berjalan.', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    }

    final isDownloading = job.status == OfflineDownloadStatus.downloading;
    final isPaused = job.status == OfflineDownloadStatus.paused;
    final isCompleted = job.status == OfflineDownloadStatus.completed;
    final isFailed = job.status == OfflineDownloadStatus.failed;
    final isCancelled = job.status == OfflineDownloadStatus.cancelled;

    Color statusColor = Colors.lightBlueAccent;
    String statusLabel = 'Mengunduh Tile...';
    IconData statusIcon = Icons.downloading;

    if (isPaused) {
      statusColor = Colors.amberAccent;
      statusLabel = 'Di-Pause Sementara';
      statusIcon = Icons.pause_circle_outline;
    } else if (isCompleted) {
      statusColor = Colors.greenAccent;
      statusLabel = 'Unduhan Selesai 100%';
      statusIcon = Icons.check_circle_outline;
    } else if (isFailed) {
      statusColor = Colors.redAccent;
      statusLabel = 'Unduhan Gagal';
      statusIcon = Icons.error_outline;
    } else if (isCancelled) {
      statusColor = Colors.grey;
      statusLabel = 'Dibatalkan';
      statusIcon = Icons.cancel_outlined;
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      decoration: const BoxDecoration(
        color: Color(0xFF141F2C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[600],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header with Map Name & Status
            Row(
              children: [
                Icon(statusIcon, color: statusColor, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.name,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${job.source.name} • Zoom ${job.minZoom}-${job.maxZoom}',
                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Progress Bar
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: job.totalTiles > 0 ? (job.progressPercentage / 100.0).clamp(0.0, 1.0) : 0.0,
                minHeight: 10,
                backgroundColor: const Color(0xFF0D141D),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 8),

            // Percentage and Tile Count Summary
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${job.progressPercentage.toStringAsFixed(1)}% Selesai',
                  style: TextStyle(color: statusColor, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                Text(
                  '${job.downloadedTiles} / ${job.totalTiles} tile',
                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Metrics Grid Box
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0D141D),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildMetricItem(
                    label: 'Berhasil',
                    value: '${job.downloadedTiles}',
                    valueColor: Colors.greenAccent,
                    icon: Icons.check,
                  ),
                  Container(width: 1, height: 28, color: Colors.white12),
                  _buildMetricItem(
                    label: 'Gagal / Lewat',
                    value: '${job.failedTiles}',
                    valueColor: job.failedTiles > 0 ? Colors.orangeAccent : Colors.white60,
                    icon: Icons.error_outline,
                  ),
                  Container(width: 1, height: 28, color: Colors.white12),
                  _buildMetricItem(
                    label: 'Ukuran File',
                    value: job.formattedDownloadedSize,
                    valueColor: Colors.lightBlueAccent,
                    icon: Icons.sd_storage_outlined,
                  ),
                ],
              ),
            ),

            if (job.errorMessage != null && isFailed) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.redAccent, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        job.errorMessage!,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),

            // Action Buttons
            Row(
              children: [
                if (isDownloading) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.amberAccent,
                        side: const BorderSide(color: Colors.amberAccent),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () => notifier.pauseDownload(),
                      icon: const Icon(Icons.pause, size: 18),
                      label: const Text('Pause', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () => _confirmCancel(context, notifier),
                      icon: const Icon(Icons.cancel, size: 18),
                      label: const Text('Batal', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ] else if (isPaused) ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () => notifier.resumeDownload(),
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: const Text('Lanjutkan', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () => _confirmCancel(context, notifier),
                      icon: const Icon(Icons.cancel, size: 18),
                      label: const Text('Batal', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ] else ...[
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCompleted ? Colors.teal.shade700 : const Color(0xFF223142),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        isCompleted ? 'Selesai & Tutup' : 'Tutup',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

  Widget _buildMetricItem({
    required String label,
    required String value,
    required Color valueColor,
    required IconData icon,
  }) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: Colors.white38),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(color: valueColor, fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Future<void> _confirmCancel(BuildContext context, MapDownloadNotifier notifier) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141F2C),
        title: const Text('Batalkan Unduhan?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'File parsial akan dibersihkan dan unduhan dihentikan.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Tidak'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Batalkan', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      notifier.cancelDownload();
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }
}
