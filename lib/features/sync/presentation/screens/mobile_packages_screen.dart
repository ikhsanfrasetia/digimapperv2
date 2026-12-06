import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/providers/sync_providers.dart';

class MobilePackagesScreen extends ConsumerStatefulWidget {
  const MobilePackagesScreen({super.key});

  @override
  ConsumerState<MobilePackagesScreen> createState() =>
      _MobilePackagesScreenState();
}

class _MobilePackagesScreenState extends ConsumerState<MobilePackagesScreen> {
  static const Color _bgPage = Color(0xFFF8FAFC);
  static const Color _surface = Colors.white;
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _emerald = Color(0xFF10B981);

  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshPackages(silentError: true);
    });
  }

  Future<void> _refreshPackages({bool silentError = false}) async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await ref.read(mobilePackagesProvider.notifier).refreshRemote();
    } catch (e) {
      if (mounted && !silentError) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memuat daftar paket peta: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _downloadPackage(MobilePackage pkg) async {
    try {
      final installed = await ref
          .read(mobilePackagesProvider.notifier)
          .downloadAndInstall(pkg);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket "${installed.name}" siap dipakai offline '
            '(${installed.extractedPaths.length} file terpasang).',
          ),
          backgroundColor: _emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengunduh "${pkg.name}": $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final packagesAsync = ref.watch(mobilePackagesProvider);

    return Scaffold(
      backgroundColor: _bgPage,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        title: const Text(
          'Paket Peta Offline Organisasi',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: 'Segarkan daftar paket',
              icon: const Icon(Icons.refresh, color: _textPrimary),
              onPressed: () => _refreshPackages(),
            ),
        ],
      ),
      body: packagesAsync.when(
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
                  'Tidak dapat memuat paket peta:\n$err',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => _refreshPackages(),
                  child: const Text('Coba Lagi'),
                ),
              ],
            ),
          ),
        ),
        data: (packages) {
          if (packages.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.layers_outlined,
                      size: 56,
                      color: Color(0xFF94A3B8),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Belum ada paket peta dipublikasikan',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Admin organisasi dapat memublikasikan MBTiles, GeoJSON, atau GeoPDF dari Customer Portal Web.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: () => _refreshPackages(),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Periksa Server'),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () => _refreshPackages(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: packages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final pkg = packages[index];
                final progress = ref.watch(
                  packageDownloadProgressProvider(pkg.id),
                );
                return _PackageCard(
                  pkg: pkg,
                  downloadProgress: progress,
                  onDownload: () => _downloadPackage(pkg),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _PackageCard extends StatelessWidget {
  final MobilePackage pkg;
  final double? downloadProgress;
  final VoidCallback onDownload;

  const _PackageCard({
    required this.pkg,
    required this.downloadProgress,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final isDownloading =
        pkg.status == 'downloading' || downloadProgress != null;
    final isReady = pkg.isDownloaded && pkg.status == 'ready';
    final needsUpdate = pkg.status == 'update_available';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _MobilePackagesScreenState._surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isReady
              ? _MobilePackagesScreenState._emerald.withValues(alpha: 0.45)
              : _MobilePackagesScreenState._borderSlate,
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
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  pkg.packageType,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0369A1),
                  ),
                ),
              ),
              if (pkg.version != null && pkg.version!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  'v${pkg.version}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: _MobilePackagesScreenState._textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                pkg.formattedSize,
                style: const TextStyle(
                  fontSize: 11,
                  color: _MobilePackagesScreenState._textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            pkg.name,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _MobilePackagesScreenState._textPrimary,
            ),
          ),
          if (pkg.description != null && pkg.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              pkg.description!,
              style: const TextStyle(
                fontSize: 12,
                color: _MobilePackagesScreenState._textSecondary,
              ),
            ),
          ],
          if (isDownloading) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: downloadProgress,
              backgroundColor: _MobilePackagesScreenState._borderSlate,
              color: _MobilePackagesScreenState._emerald,
            ),
            const SizedBox(height: 4),
            Text(
              downloadProgress != null
                  ? 'Mengunduh ${(downloadProgress! * 100).toStringAsFixed(0)}%...'
                  : 'Mengunduh & memverifikasi checksum...',
              style: const TextStyle(
                fontSize: 11,
                color: _MobilePackagesScreenState._textSecondary,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (isReady)
                  const Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        size: 16,
                        color: _MobilePackagesScreenState._emerald,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Terpasang Offline',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF047857),
                        ),
                      ),
                    ],
                  )
                else if (needsUpdate)
                  const Row(
                    children: [
                      Icon(
                        Icons.system_update_alt,
                        size: 16,
                        color: Color(0xFFF59E0B),
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Pembaruan Tersedia',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ],
                  )
                else if (pkg.status == 'error')
                  const Text(
                    'Unduhan terakhir gagal',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFFEF4444),
                    ),
                  )
                else
                  const Text(
                    'Siap diunduh',
                    style: TextStyle(
                      fontSize: 12,
                      color: _MobilePackagesScreenState._textSecondary,
                    ),
                  ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: onDownload,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isReady
                        ? const Color(0xFFF1F5F9)
                        : _MobilePackagesScreenState._emerald,
                    foregroundColor: isReady
                        ? _MobilePackagesScreenState._textPrimary
                        : Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  icon: Icon(
                    isReady
                        ? Icons.sync
                        : (needsUpdate ? Icons.update : Icons.download),
                    size: 16,
                  ),
                  label: Text(
                    isReady
                        ? 'Pasang Ulang'
                        : (needsUpdate ? 'Perbarui' : 'Unduh & Pasang'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
