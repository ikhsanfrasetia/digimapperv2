import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/settings_provider.dart';
import '../../../auth/domain/providers/auth_providers.dart';
import '../../../sync/domain/providers/sync_providers.dart';
import '../../../sync/presentation/screens/mobile_packages_screen.dart';
import '../../../sync/presentation/screens/sync_conflicts_screen.dart';
import '../widgets/background_recording_tile.dart';

class SettingsScreen extends ConsumerWidget {
  @visibleForTesting
  final bool? showServerUrlOverride;

  const SettingsScreen({super.key, this.showServerUrlOverride});

  static const Color _bgCanvas = Color(0xFFF8FAFC);
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _primaryEmerald = Color(0xFF10B981);
  static const Color _dangerRed = Color(0xFFEF4444);

  static String _formatDate(DateTime? dt) {
    if (dt == null) return '-';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
    ];
    final day = dt.day.toString().padLeft(2, '0');
    final month = months[dt.month - 1];
    final year = dt.year;
    return '$day $month $year';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      backgroundColor: _bgCanvas,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: const [
                  Text(
                    'Pengaturan',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Kelola aplikasi, GNSS, dan akun DigiMapper untuk pengalaman pemetaan yang lebih baik.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),

            // SECTION 1: AKUN & LISENSI DIGIMAPPER
            const _SectionHeader(title: 'AKUN & LISENSI DIGIMAPPER'),
            Consumer(
              builder: (context, ref, _) {
                final authUser = ref.watch(authStateProvider).valueOrNull;
                final workspace = ref.watch(currentWorkspaceProvider).valueOrNull;
                final license = ref.watch(currentLicenseProvider).valueOrNull;
                final showServerUrl = showServerUrlOverride ?? kDebugMode;
                final apiConfig =
                    showServerUrl ? ref.watch(apiConfigProvider) : null;
                ref.watch(installationIdProvider);

                final email = authUser?.email ?? 'Tidak terhubung';
                final displayName = (authUser?.displayName.isNotEmpty == true)
                    ? authUser!.displayName
                    : email;
                final isVerified = authUser?.emailVerified ?? false;

                final isLicenseValid = license != null && license.isValid;
                final licenseType = (license?.type.isNotEmpty == true) ? license!.type : 'TRIAL';
                final remainingDaysText = isLicenseValid
                    ? '${license.remainingDays} hari tersisa'
                    : 'Belum Ada Lisensi Aktif';
                final expiryText = isLicenseValid
                    ? 'Berlaku sampai ${_formatDate(license.expiresAt)}'
                    : 'Lisensi tidak aktif atau belum diaktivasi';

                return Column(
                  children: [
                    // Hero License Card
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _borderSlate),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white,
                            isLicenseValid ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
                          ],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x08000000),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: isLicenseValid ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.verified_user_outlined,
                              color: isLicenseValid ? _primaryEmerald : const Color(0xFFD97706),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  licenseType,
                                  style: const TextStyle(
                                    color: _textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  remainingDaysText,
                                  style: TextStyle(
                                    color: isLicenseValid ? _textPrimary : const Color(0xFFD97706),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  expiryText,
                                  style: const TextStyle(
                                    color: _textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isLicenseValid ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              isLicenseValid ? 'AKTIF' : 'NON-AKTIF',
                              style: TextStyle(
                                color: isLicenseValid ? _primaryEmerald : const Color(0xFFD97706),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // User & Device Group Card
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _borderSlate),
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.person_outline, color: _textSecondary, size: 20),
                            ),
                            title: const Text(
                              'Akun Pengguna',
                              style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (authUser != null && displayName != email) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    displayName,
                                    style: const TextStyle(color: _textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  authUser != null
                                      ? '$email • ${authUser.accountType}'
                                      : email,
                                  style: const TextStyle(color: _textSecondary, fontSize: 12),
                                ),
                                if (workspace != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Workspace: ${workspace.customerName}',
                                    style: const TextStyle(color: _textSecondary, fontSize: 11.5),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  isVerified ? 'Email Terverifikasi' : 'Email Belum Terverifikasi',
                                  style: TextStyle(
                                    color: isVerified ? _primaryEmerald : const Color(0xFFD97706),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (showServerUrl && apiConfig != null) ...[
                            const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                            ListTile(
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF1F5F9),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.dns_outlined, color: _textSecondary, size: 20),
                              ),
                              title: const Text(
                                'Server Central API',
                                style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                apiConfig.baseUrl,
                                style: const TextStyle(color: _textSecondary, fontSize: 11.5),
                              ),
                            ),
                          ],
                          const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                          ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.phone_android_outlined, color: _textSecondary, size: 20),
                            ),
                            title: const Text(
                              'Perangkat',
                              style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                const Text('Perangkat Android', style: TextStyle(color: _textSecondary, fontSize: 12)),
                                const SizedBox(height: 2),
                                Text(
                                  isLicenseValid ? 'Terhubung ke lisensi' : 'Belum terhubung ke lisensi aktif',
                                  style: TextStyle(
                                    color: isLicenseValid ? _primaryEmerald : _textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),

            // SECTION 1B: SINKRONISASI & PAKET PETA OFFLINE
            const _SectionHeader(title: 'SINKRONISASI & PAKET PETA'),
            Consumer(
              builder: (context, ref, _) {
                final syncSummary = ref.watch(syncSummaryProvider);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _borderSlate),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _primaryEmerald.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.sync, color: _primaryEmerald, size: 20),
                        ),
                        title: const Text(
                          'Sinkronisasi Survei',
                          style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          syncSummary.isSyncing
                              ? 'Sedang menyinkronkan...'
                              : '${syncSummary.pendingCount} pending • ${syncSummary.conflictCount} konflik',
                          style: const TextStyle(color: _textSecondary, fontSize: 12),
                        ),
                        trailing: ElevatedButton(
                          onPressed: syncSummary.isSyncing
                              ? null
                              : () async {
                                  final res = await ref.read(syncSummaryProvider.notifier).syncNow();
                                  if (!context.mounted) return;
                                  final err = ref.read(syncSummaryProvider).lastError;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        res != null
                                            ? 'Sync selesai (${res.pushedCount} push, ${res.pulledCount} pull).'
                                            : (err ?? 'Sinkronisasi gagal.'),
                                      ),
                                      backgroundColor: res != null ? _primaryEmerald : _dangerRed,
                                    ),
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _primaryEmerald,
                            foregroundColor: Colors.white,
                            elevation: 0,
                          ),
                          child: const Text('Sync', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: syncSummary.conflictCount > 0
                                ? const Color(0xFFFEF3C7)
                                : const Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.warning_amber_rounded,
                            color: syncSummary.conflictCount > 0
                                ? const Color(0xFFD97706)
                                : _textSecondary,
                            size: 20,
                          ),
                        ),
                        title: const Text(
                          'Resolusi Konflik Data',
                          style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          syncSummary.conflictCount > 0
                              ? '${syncSummary.conflictCount} konflik perlu ditinjau'
                              : 'Tidak ada konflik terbuka',
                          style: const TextStyle(color: _textSecondary, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: _textSecondary),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const SyncConflictsScreen()),
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: const BoxDecoration(
                            color: Color(0xFFE0F2FE),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.layers_outlined, color: Color(0xFF0369A1), size: 20),
                        ),
                        title: const Text(
                          'Paket Peta Offline Organisasi',
                          style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text(
                          'Unduh & pasang paket GIS (.mbtiles / .geojson) dari Portal Web',
                          style: TextStyle(color: _textSecondary, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: _textSecondary),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const MobilePackagesScreen()),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            // SECTION 2: PELACAKAN & AKURASI GNSS
            const _SectionHeader(title: 'PELACAKAN & AKURASI GNSS'),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _borderSlate),
              ),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFECFDF5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.gps_fixed, color: _primaryEmerald, size: 20),
                    ),
                    title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Batas Akurasi Minimum',
                            style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${settings.minAccuracy.toStringAsFixed(1)} meter',
                          style: const TextStyle(color: _textPrimary, fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Akurasi minimum posisi GNSS yang diterima sebagai valid.',
                        style: TextStyle(color: _textSecondary, fontSize: 11, height: 1.3),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Color(0xFFCBD5E1), size: 18),
                    onTap: () => _showEditDialog(
                      context,
                      ref,
                      'Akurasi Minimum (meter)',
                      settings.minAccuracy,
                      (val) => ref.read(settingsProvider.notifier).setMinAccuracy(val),
                      isDouble: true,
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFECFDF5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.linear_scale, color: _primaryEmerald, size: 20),
                    ),
                    title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Filter Jarak Pergerakan',
                            style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${settings.distanceFilter} meter',
                          style: const TextStyle(color: _textPrimary, fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Jarak minimum pergerakan yang dianggap sebagai perubahan posisi.',
                        style: TextStyle(color: _textSecondary, fontSize: 11, height: 1.3),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Color(0xFFCBD5E1), size: 18),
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
                  const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFECFDF5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.track_changes, color: _primaryEmerald, size: 20),
                    ),
                    title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Toleransi Deviasi Jalur',
                            style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${settings.deviation.toStringAsFixed(1)} meter',
                          style: const TextStyle(color: _textPrimary, fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Batas penyimpangan posisi dari jalur/lintasan yang direncanakan.',
                        style: TextStyle(color: _textSecondary, fontSize: 11, height: 1.3),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Color(0xFFCBD5E1), size: 18),
                    onTap: () => _showEditDialog(
                      context,
                      ref,
                      'Toleransi Deviasi (meter)',
                      settings.deviation,
                      (val) => ref.read(settingsProvider.notifier).setDeviation(val),
                      isDouble: true,
                    ),
                  ),
                  if (Platform.isAndroid) ...[
                    const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                    // Optional: the user chooses; never asked automatically.
                    const BackgroundRecordingTile(),
                  ],
                ],
              ),
            ),

            // SECTION 3: TENTANG APLIKASI
            const _SectionHeader(title: 'TENTANG APLIKASI'),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _borderSlate),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/branding/digimapper_icon.png',
                        width: 36,
                        height: 36,
                        errorBuilder: (context, error, stackTrace) => Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.map, color: _primaryEmerald, size: 20),
                        ),
                      ),
                    ),
                    title: const Text(
                      'DigiMapper',
                      style: TextStyle(color: _textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Offline Mobile GIS & Field Mapping',
                      style: TextStyle(color: _textSecondary, fontSize: 11.5),
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 16, endIndent: 16),
                  const ListTile(
                    title: Text('Pengembang', style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('PT. IndoWebhost Kreasi', style: TextStyle(color: _textSecondary, fontSize: 11.5)),
                  ),
                ],
              ),
            ),

            // LOGOUT BUTTON
            Consumer(
              builder: (context, ref, _) {
                final authUser = ref.watch(authStateProvider).valueOrNull;
                if (authUser == null) return const SizedBox.shrink();

                return Container(
                  margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.logout, color: _dangerRed, size: 20),
                    title: const Text(
                      'Keluar dari Akun (Logout)',
                      style: TextStyle(
                        color: _dangerRed,
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: _dangerRed, size: 18),
                    onTap: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          title: const Text(
                            'Konfirmasi Keluar',
                            style: TextStyle(color: _textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          content: const Text(
                            'Apakah Anda yakin ingin keluar dari akun DigiMapper?',
                            style: TextStyle(color: _textSecondary, fontSize: 13.5),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('Batal', style: TextStyle(color: _textSecondary)),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _dangerRed,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('Keluar', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      );

                      if (confirm == true) {
                        await ref.read(authRepositoryProvider).signOut();
                      }
                    },
                  ),
                );
              },
            ),
          ],
        ),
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
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Ubah $title',
          style: const TextStyle(color: _textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: _textPrimary, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: 'Nilai (meter)',
            labelStyle: const TextStyle(color: _primaryEmerald),
            suffixText: 'm',
            suffixStyle: const TextStyle(color: _textSecondary),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderSlate),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderSlate),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _primaryEmerald, width: 2),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('BATAL', style: TextStyle(color: _textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryEmerald,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              final val = double.tryParse(controller.text);
              if (val != null) {
                onSave(val);
                Navigator.pop(context);
              }
            },
            child: const Text('SIMPAN', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF64748B),
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          fontSize: 11.5,
        ),
      ),
    );
  }
}

