import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Settings switch "Perekaman di latar belakang tanpa batasan baterai".
///
/// Optional: the user decides. ON asks Android to exempt DigiMapper from
/// battery optimization; OFF can only be done by the user in Android's own
/// settings (apps cannot revoke it), so the switch opens that page.
class BackgroundRecordingTile extends StatefulWidget {
  const BackgroundRecordingTile({super.key});

  @override
  State<BackgroundRecordingTile> createState() => _BackgroundRecordingTileState();
}

class _BackgroundRecordingTileState extends State<BackgroundRecordingTile> with WidgetsBindingObserver {
  static const _primary = Color(0xFF10B981);
  static const _textPrimary = Color(0xFF0F172A);
  static const _textSecondary = Color(0xFF64748B);

  bool? _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android settings: show the real state.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final granted = await Permission.ignoreBatteryOptimizations.isGranted;
      if (mounted) setState(() => _enabled = granted);
    } catch (_) {
      if (mounted) setState(() => _enabled = false);
    }
  }

  Future<void> _turnOn() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Aktifkan perekaman tanpa batasan baterai?'),
        content: const SingleChildScrollView(
          child: Text(
            'Android tidak akan menidurkan atau menghentikan DigiMapper saat layar mati, '
            'sehingga jejak tidak terputus ("Sinyal GPS hilang") terutama di HP Xiaomi, '
            'Oppo, Realme, Vivo, dan Infinix.\n\n'
            'Pemakaian baterai saat merekam sama dengan biasanya (GPS tetap menyala). '
            'Saat tidak merekam, DigiMapper tidak berjalan di latar belakang.\n\n'
            'Di halaman berikutnya pilih "Izinkan".',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
    await _refresh();
  }

  Future<void> _turnOff() async {
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nonaktifkan dari pengaturan Android'),
        content: const SingleChildScrollView(
          child: Text(
            'Android tidak mengizinkan aplikasi mencabut izin ini sendiri. Buka info aplikasi '
            'DigiMapper → Baterai, lalu pilih "Dioptimalkan".\n\n'
            'Risiko: saat layar mati, Android bisa menghentikan perekaman sehingga jejak '
            'terputus dan tampil sebagai "Sinyal GPS hilang".',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka pengaturan'),
          ),
        ],
      ),
    );
    if (open == true) await openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return const SizedBox.shrink();
    final enabled = _enabled ?? false;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: const BoxDecoration(color: Color(0xFFECFDF5), shape: BoxShape.circle),
        child: const Icon(Icons.battery_charging_full, color: _primary, size: 20),
      ),
      title: const Text(
        'Perekaman di latar belakang tanpa batasan baterai',
        style: TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.bold),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          enabled
              ? 'Aktif. Android tidak akan menghentikan perekaman saat layar mati.'
              : 'Nonaktif (opsional). Di sebagian HP, perekaman bisa terhenti saat layar mati '
                  'sehingga jejak terputus.',
          style: const TextStyle(color: _textSecondary, fontSize: 11, height: 1.3),
        ),
      ),
      trailing: _enabled == null || _busy
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _primary))
          : Switch(
              value: enabled,
              activeThumbColor: _primary,
              onChanged: (v) => v ? _turnOn() : _turnOff(),
            ),
    );
  }
}
