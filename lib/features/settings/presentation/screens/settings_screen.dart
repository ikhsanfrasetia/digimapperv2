import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/settings_provider.dart';
import '../../../map/domain/providers/basemap_provider.dart';
import '../../../auth/domain/providers/auth_providers.dart';
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final basemap = ref.watch(basemapProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101C2C),
        title: const Text('PENGATURAN', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const _SectionHeader(title: 'PELACAKAN & AKURASI GNSS'),
          ListTile(
            leading: const Icon(Icons.gps_fixed, color: Colors.amberAccent),
            title: const Text('Batas Akurasi Minimum (Threshold)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text('${settings.minAccuracy.toStringAsFixed(1)} meter (Abaikan titik jika error > threshold)', style: const TextStyle(color: Colors.white60, fontSize: 11)),
            trailing: const Icon(Icons.edit, size: 16, color: Colors.tealAccent),
            onTap: () => _showEditDialog(
              context,
              ref,
              'Akurasi Minimum (meter)',
              settings.minAccuracy,
              (val) => ref.read(settingsProvider.notifier).setMinAccuracy(val),
              isDouble: true,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.linear_scale, color: Colors.amberAccent),
            title: const Text('Filter Jarak Pergerakan (Distance Filter)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text('${settings.distanceFilter} meter (Abaikan pergerakan lebih kecil dari filter)', style: const TextStyle(color: Colors.white60, fontSize: 11)),
            trailing: const Icon(Icons.edit, size: 16, color: Colors.tealAccent),
            onTap: () => _showEditDialog(
              context,
              ref,
              'Filter Jarak (meter)',
              settings.distanceFilter.toDouble(),
              (val) => ref
                  .read(settingsProvider.notifier)
                  .setDistanceFilter(val.toInt()),
              isDouble: false,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.track_changes, color: Colors.amberAccent),
            title: const Text('Toleransi Deviasi Jalur', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text('${settings.deviation.toStringAsFixed(1)} meter (Ambang batas outlier)', style: const TextStyle(color: Colors.white60, fontSize: 11)),
            trailing: const Icon(Icons.edit, size: 16, color: Colors.tealAccent),
            onTap: () => _showEditDialog(
              context,
              ref,
              'Toleransi Deviasi (meter)',
              settings.deviation,
              (val) => ref.read(settingsProvider.notifier).setDeviation(val),
              isDouble: true,
            ),
          ),
          const Divider(color: Colors.white12, height: 24),
          const _SectionHeader(title: 'PETA & PENYIMPANAN'),
          ListTile(
            leading: const Icon(Icons.storage_outlined, color: Colors.lightBlueAccent),
            title: const Text('Hapus Cache Tile Peta', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text(
              'Penyimpanan Cache Saat Ini: ${basemap.formattedCacheSize} (${basemap.cachedTileCount} tile)',
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            trailing: const Icon(Icons.delete_sweep, color: Colors.orangeAccent, size: 18),
            onTap: () => _confirmClearCache(context, ref),
          ),
          const Divider(color: Colors.white12, height: 24),
          const _SectionHeader(title: 'AKUN & LISENSI DIGIMAPPER'),
          Consumer(
            builder: (context, ref, _) {
              final authUser = ref.watch(authStateProvider).value;
              final license = ref.watch(currentLicenseProvider).value;
              final installId = ref.watch(installationIdProvider).value;

              final email = authUser?.email ?? 'Tidak terhubung';
              final isVerified = authUser?.emailVerified ?? false;

              String licenseText = 'Belum Ada Lisensi Aktif';
              Color licenseColor = Colors.orangeAccent;
              if (license != null && license.isValid) {
                licenseText = 'TRIAL (AKTIF — ${license.remainingDays} Hari Tersisa)';
                licenseColor = const Color(0xFF10B981);
              }

              final maskedDevId = (installId != null && installId.length > 8)
                  ? 'dev_${installId.substring(0, 8)}...'
                  : 'dev_unknown';

              return Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined, color: Colors.tealAccent),
                    title: Text(email, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
                    subtitle: Text(
                      isVerified ? 'Email Terverifikasi' : 'Email Belum Terverifikasi',
                      style: TextStyle(
                        color: isVerified ? const Color(0xFF10B981) : Colors.amberAccent,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.verified_user_outlined, color: Colors.tealAccent),
                    title: const Text('Status Lisensi', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                    subtitle: Text(
                      licenseText,
                      style: TextStyle(color: licenseColor, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.phonelink_setup_outlined, color: Colors.tealAccent),
                    title: const Text('Identitas Perangkat (ID)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                    subtitle: Text(
                      maskedDevId,
                      style: const TextStyle(color: Colors.white60, fontSize: 11, fontFamily: 'monospace'),
                    ),
                  ),
                  if (authUser != null)
                    ListTile(
                      leading: const Icon(Icons.logout, color: Color(0xFFEF4444)),
                      title: const Text('Keluar dari Akun (Logout)', style: TextStyle(color: Color(0xFFEF4444), fontSize: 13.5, fontWeight: FontWeight.w600)),
                      onTap: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            backgroundColor: const Color(0xFF1E293B),
                            title: const Text('Konfirmasi Keluar', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                            content: const Text('Apakah Anda yakin ingin keluar dari akun DigiMapper?', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('Batal', style: TextStyle(color: Color(0xFF94A3B8))),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: const Text('Keluar', style: TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        );

                        if (confirm == true) {
                          await ref.read(authRepositoryProvider).signOut();
                        }
                      },
                    ),
                ],
              );
            },
          ),
          const Divider(color: Colors.white12, height: 24),
          const _SectionHeader(title: 'TENTANG APLIKASI'),
          ListTile(
            leading: Image.asset(
              'assets/branding/digimapper_icon.png',
              width: 32,
              height: 32,
            ),
            title: const Text('DigiMapper', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
            subtitle: const Text('Offline Mobile GIS & Field Mapping', style: TextStyle(color: Colors.white60, fontSize: 11)),
          ),
          const ListTile(
            title: Text('Versi Aplikasi', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text('1.0.0 (DigiMapper Release)', style: TextStyle(color: Color(0xFF84CC16), fontSize: 11)),
          ),
          const ListTile(
            title: Text('Pengembang', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: Text('PT. IndoWebhost Kreasi', style: TextStyle(color: Colors.white60, fontSize: 11)),
          ),
        ],
      ),
    );
  }

  void _showEditDialog(
    BuildContext context,
    WidgetRef ref,
    String title,
    double initialValue,
    Function(double) onSave, {
    required bool isDouble,
  }) {
    final controller = TextEditingController(
      text: isDouble
          ? initialValue.toStringAsFixed(1)
          : initialValue.toInt().toString(),
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: Text('Ubah $title', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: 'Nilai (meter)',
            labelStyle: const TextStyle(color: Colors.tealAccent),
            suffixText: 'm',
            suffixStyle: const TextStyle(color: Colors.white70),
            filled: true,
            fillColor: const Color(0xFF141F2C),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('BATAL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
            onPressed: () {
              final val = double.tryParse(controller.text);
              if (val != null) {
                onSave(val);
                Navigator.pop(context);
              }
            },
            child: const Text('SIMPAN'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearCache(BuildContext context, WidgetRef ref) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B2838),
        title: const Row(
          children: [
            Icon(Icons.cached, color: Colors.orangeAccent),
            SizedBox(width: 8),
            Text('Hapus Cache Tile Peta?', style: TextStyle(color: Colors.white, fontSize: 16)),
          ],
        ),
        content: const Text(
          'Semua tile peta online yang tersimpan secara lokal akan dihapus.\n\nFile Peta Offline (MBTiles) dan data GIS/proyek TIDAK akan terhapus.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orangeAccent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Cache', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await ref.read(basemapProvider.notifier).clearTileCache();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.teal.shade800,
              content: const Text('Cache tile peta berhasil dibersihkan'),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red.shade800,
              content: Text('Gagal menghapus cache: $e'),
            ),
          );
        }
      }
    }
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.0,
          fontSize: 11,
        ),
      ),
    );
  }
}
