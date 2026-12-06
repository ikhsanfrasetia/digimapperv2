import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Compact status pill shown on survey cards (`TITIK`, `GARIS`, `AREA`, `TRACK`).
class SyncStatusBadge extends StatelessWidget {
  final String syncStatus;
  final DateTime? syncedAt;

  const SyncStatusBadge({
    super.key,
    required this.syncStatus,
    this.syncedAt,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = syncStatus.trim().toLowerCase();

    if (normalized == 'conflict') {
      return _buildPill(
        background: const Color(0xFFFEF2F2),
        border: const Color(0xFFFCA5A5),
        foreground: const Color(0xFFDC2626),
        icon: Icons.warning_amber_rounded,
        label: 'Konflik',
        bold: true,
      );
    }

    if (normalized == 'synced') {
      final timeLabel = syncedAt != null
          ? 'Sync · ${DateFormat('dd/MM HH:mm').format(syncedAt!.toLocal())}'
          : 'Tersinkron';
      return _buildPill(
        background: const Color(0xFFECFDF5),
        border: const Color(0xFFA7F3D0),
        foreground: const Color(0xFF047857),
        icon: Icons.check_circle_outline,
        label: timeLabel,
        bold: true,
      );
    }

    return _buildPill(
      background: const Color(0xFFFFFBEB),
      border: const Color(0xFFFDE68A),
      foreground: const Color(0xFFB45309),
      dotColor: const Color(0xFFD97706),
      label: 'Belum sync',
      bold: false,
    );
  }

  Widget _buildPill({
    required Color background,
    required Color border,
    required Color foreground,
    IconData? icon,
    Color? dotColor,
    required String label,
    required bool bold,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: foreground),
            const SizedBox(width: 3),
          ] else if (dotColor != null) ...[
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.15,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
