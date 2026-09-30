import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../tracking/domain/providers/tracking_providers.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/providers/polygon_marking_provider.dart';
import '../../../gis/domain/providers/geometry_editor_provider.dart';
import '../../../tree_mapping/presentation/providers/tree_mapping_providers.dart';

/// Result returned by safety interlock checks.
class SafetyInterlockResult {
  final bool isBlocked;
  final String? reason;
  final String? activityTitle;

  const SafetyInterlockResult({
    required this.isBlocked,
    this.reason,
    this.activityTitle,
  });

  static const safe = SafetyInterlockResult(isBlocked: false);
}

/// Service that enforces field safety rules before allowing project switching.
class ProjectSafetyInterlock {
  /// Checks whether project switching is currently permitted.
  ///
  /// Returns a [SafetyInterlockResult] indicating whether switching is blocked and why.
  static SafetyInterlockResult check(dynamic ref) {
    // 1. Check Background GPS Tracking
    final trackingStats = ref.read(trackingStatsProvider);
    if (trackingStats.isRecording || trackingStats.isPaused) {
      return const SafetyInterlockResult(
        isBlocked: true,
        activityTitle: 'Perekaman Jalur / Track Aktif',
        reason: 'Perekaman GPS Track sedang berjalan. Hentikan atau simpan track terlebih dahulu sebelum berpindah proyek.',
      );
    }

    // 2. Check Polygon Digitizing & Geodesic Measurement
    final measurement = ref.read(measurementProvider);
    final polygonMarking = ref.read(polygonMarkingProvider);
    if (measurement.isActive || polygonMarking.isActive) {
      return const SafetyInterlockResult(
        isBlocked: true,
        activityTitle: 'Digitasi / Pengukuran Poligon Aktif',
        reason: 'Sesi digitasi atau pengukuran geometri sedang aktif di peta. Simpan atau batalkan pengukuran sebelum berpindah proyek.',
      );
    }

    // 3. Check Post-Save Geometry Editor Session
    final geometryEditor = ref.read(geometryEditorProvider);
    if (geometryEditor.isActive) {
      return const SafetyInterlockResult(
        isBlocked: true,
        activityTitle: 'Edit Geometri Sedang Aktif',
        reason: 'Sesi pengeditan geometri garis/poligon sedang berlangsung di peta. Simpan atau batalkan perubahan sebelum berpindah proyek.',
      );
    }

    // 4. Check AI Tree Mapping Session
    final mappingSession = ref.read(mappingSessionProvider);
    if (mappingSession.status == MappingStatus.active ||
        mappingSession.status == MappingStatus.paused ||
        mappingSession.status == MappingStatus.starting) {
      return const SafetyInterlockResult(
        isBlocked: true,
        activityTitle: 'Sesi Sensus AI Aktif',
        reason: 'Sesi sensus dan deteksi AI pohon kelapa sawit sedang aktif. Selesaikan sesi sensus terlebih dahulu.',
      );
    }

    return SafetyInterlockResult.safe;
  }

  /// Helper method that checks safety interlock and shows an informative alert dialog
  /// if switching is blocked.
  ///
  /// Returns `true` if safe to proceed, `false` if blocked.
  static bool verifyOrShowAlert(BuildContext context, WidgetRef ref) {
    final result = check(ref);
    if (!result.isBlocked) return true;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.amber, width: 1.5),
        ),
        icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 40),
        title: Text(
          result.activityTitle ?? 'Aktivitas Sedang Berlangsung',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
          textAlign: TextAlign.center,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Proyek tidak dapat diganti saat aktivitas lapangan sedang berlangsung.',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: Text(
                result.reason ?? '',
                style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF334155),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    return false;
  }
}
