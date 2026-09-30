import 'package:flutter/material.dart';
import '../../domain/models/tree_mapping_record.dart';

/// Tree information detail panel shown when a tree marker is tapped.
class TreeInfoPanel extends StatelessWidget {
  final TreeMappingRecord record;
  final VoidCallback? onClose;

  const TreeInfoPanel({super.key, required this.record, this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xF0101820),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.park, color: Colors.tealAccent, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    record.trackId,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              if (onClose != null)
                GestureDetector(
                  onTap: onClose,
                  child: const Icon(Icons.close, color: Colors.white54, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _infoRow('Side', record.side.name.toUpperCase()),
          _infoRow('Class', record.detectionClass),
          _infoRow('Confidence', '${(record.confidence * 100).toStringAsFixed(1)}%'),
          _infoRow('Latitude', record.latitude.toStringAsFixed(7)),
          _infoRow('Longitude', record.longitude.toStringAsFixed(7)),
          _infoRow('Accuracy', '${record.accuracy.toStringAsFixed(1)} m'),
          if (record.estimatedDistance != null)
            _infoRow('Distance', '${record.estimatedDistance!.toStringAsFixed(1)} m'),
          if (record.estimatedBearing != null)
            _infoRow('Bearing', '${record.estimatedBearing!.toStringAsFixed(1)}°'),
          _infoRow('Position Source', record.positionSource),
          _infoRow('Fix Quality', record.fixQuality),
          _infoRow('Coord Method', record.coordinateMethod),
          _infoRow('Status', record.status.name.toUpperCase()),
          _infoRow('Sync', record.syncStatus.name.toUpperCase()),
          _infoRow('Observations', '${record.detectionCount}'),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
