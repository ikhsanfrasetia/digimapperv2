import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/app_restart.dart';
import '../../../../core/services/user_storage.dart';
import '../../../tracking/data/track_database.dart';
import '../../../tree_mapping/data/tree_mapping_database.dart';

const _green = Color(0xFF10B981);
const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);

/// Blocks the app until "All files access" (Android 11+) / storage permission
/// (Android 7–10) is granted, so data can live in `Download/DigiMapper` and
/// survive uninstalling the app.
class StoragePermissionGate extends StatefulWidget {
  final Widget child;
  const StoragePermissionGate({super.key, required this.child});

  @override
  State<StoragePermissionGate> createState() => _StoragePermissionGateState();
}

class _StoragePermissionGateState extends State<StoragePermissionGate> with WidgetsBindingObserver {
  bool? _granted;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system settings page.
    if (state == AppLifecycleState.resumed && _granted != true) _check();
  }

  Future<void> _check() async {
    final ok = await UserStorage.hasPermission();
    if (mounted) setState(() => _granted = ok);
  }

  Future<void> _request() async {
    setState(() => _requesting = true);
    try {
      await UserStorage.requestPermission();
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_granted == true) return widget.child;
    if (_granted == null) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: CircularProgressIndicator(color: _green)),
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: _green.withValues(alpha: 0.12), shape: BoxShape.circle),
                  child: const Icon(Icons.folder_special_outlined, color: _green, size: 36),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Izinkan akses penyimpanan',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _ink, fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                const Text(
                  'DigiMapper menyimpan data lapangan (track, titik, area, foto, layer impor) '
                  'di folder Download/DigiMapper, supaya data tetap aman walaupun aplikasi '
                  'dihapus atau diinstal ulang.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, height: 1.4),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, size: 18, color: _muted),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Di halaman berikutnya, aktifkan "Izinkan akses untuk mengelola semua file" '
                          'untuk DigiMapper, lalu kembali ke aplikasi.',
                          style: TextStyle(color: _muted, fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _green),
                    onPressed: _requesting ? null : _request,
                    icon: _requesting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_circle_outline),
                    label: const Text('Izinkan Akses File'),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Izin ini wajib. Aplikasi tidak bisa dipakai tanpa izin ini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the signed-in user's own folder (`Download/DigiMapper/users/<uid>`)
/// before the main app is shown:
/// - another account than before -> close databases and rebuild the app with
///   fresh state, so nothing of the previous user stays in memory;
/// - removes data left in private storage by older versions (once);
/// - checks the database and makes a daily backup.
class UserWorkspaceGate extends StatefulWidget {
  final String uid;
  final Widget child;
  const UserWorkspaceGate({super.key, required this.uid, required this.child});

  @override
  State<UserWorkspaceGate> createState() => _UserWorkspaceGateState();
}

enum _WorkspaceState { preparing, ready, damaged, failed }

class _UserWorkspaceGateState extends State<UserWorkspaceGate> {
  _WorkspaceState _state = _WorkspaceState.preparing;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant UserWorkspaceGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      setState(() => _state = _WorkspaceState.preparing);
      _prepare();
    }
  }

  Future<void> _prepare() async {
    try {
      await UserStorage.resolveOrMigrateWorkspace(centralUid: widget.uid);
      final switched = await UserStorage.activate(widget.uid);
      if (switched) {
        await TrackDatabase.closeForUserSwitch();
        await TreeMappingDatabase.closeForUserSwitch();
        // Fresh providers for the new account; the gate runs again after.
        WidgetsBinding.instance.addPostFrameCallback((_) => AppRestart.restart());
        return;
      }

      await UserStorage.removeLegacyInternalData();

      final tracksDb = await TrackDatabase.instance.database;
      final treeDb = await TreeMappingDatabase.instance.database;
      final healthy = await UserStorage.isHealthy(tracksDb) && await UserStorage.isHealthy(treeDb);
      if (!healthy) {
        if (mounted) setState(() => _state = _WorkspaceState.damaged);
        return;
      }

      unawaited(UserStorage.backupDatabase(tracksDb, 'tracks'));
      unawaited(UserStorage.backupDatabase(treeDb, 'tree_mapping'));
      if (mounted) setState(() => _state = _WorkspaceState.ready);
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _WorkspaceState.failed;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _restoreBackup() async {
    setState(() => _state = _WorkspaceState.preparing);
    await TrackDatabase.closeForUserSwitch();
    await TreeMappingDatabase.closeForUserSwitch();
    final a = await UserStorage.restoreLatestBackup('tracks.db');
    final b = await UserStorage.restoreLatestBackup('tree_mapping.db');
    if (!mounted) return;
    if (!a && !b) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada cadangan yang bisa dipulihkan.')),
      );
    }
    await _prepare();
  }

  @override
  Widget build(BuildContext context) {
    switch (_state) {
      case _WorkspaceState.ready:
        return widget.child;
      case _WorkspaceState.preparing:
        return const Scaffold(
          backgroundColor: Colors.white,
          body: Center(child: CircularProgressIndicator(color: _green)),
        );
      case _WorkspaceState.damaged:
        return _message(
          icon: Icons.warning_amber_rounded,
          title: 'Database bermasalah',
          body: 'File database di Download/DigiMapper terdeteksi rusak, misalnya karena '
              'disalin atau dihapus saat aplikasi sedang menulis. Pulihkan dari cadangan '
              'terakhir di folder db/backup?',
          primaryLabel: 'Pulihkan dari cadangan',
          onPrimary: _restoreBackup,
          secondaryLabel: 'Lanjutkan tanpa memulihkan',
          onSecondary: () => setState(() => _state = _WorkspaceState.ready),
        );
      case _WorkspaceState.failed:
        return _message(
          icon: Icons.folder_off_outlined,
          title: 'Folder data tidak bisa dibuka',
          body: 'Pastikan izin akses file untuk DigiMapper masih aktif.\n\n${_error ?? ''}',
          primaryLabel: 'Coba lagi',
          onPrimary: () {
            setState(() => _state = _WorkspaceState.preparing);
            _prepare();
          },
        );
    }
  }

  Widget _message({
    required IconData icon,
    required String title,
    required String body,
    required String primaryLabel,
    required VoidCallback onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 44, color: const Color(0xFFD97706)),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(body, textAlign: TextAlign.center, style: const TextStyle(color: _muted, height: 1.4)),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _green),
                onPressed: onPrimary,
                child: Text(primaryLabel),
              ),
              if (secondaryLabel != null)
                TextButton(onPressed: onSecondary, child: Text(secondaryLabel)),
            ],
          ),
        ),
      ),
    );
  }
}
