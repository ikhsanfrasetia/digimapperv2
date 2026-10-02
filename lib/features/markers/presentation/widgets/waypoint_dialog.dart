import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';

class WaypointDialog extends ConsumerStatefulWidget {
  final double initialLat;
  final double initialLng;
  final double? initialAlt;
  final double? initialAccuracy;
  final Waypoint? existingWaypoint;

  const WaypointDialog({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.initialAlt,
    this.initialAccuracy,
    this.existingWaypoint,
  });

  static Future<void> show(
    BuildContext context, {
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    Waypoint? existingWaypoint,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => WaypointDialog(
        initialLat: latitude,
        initialLng: longitude,
        initialAlt: altitude,
        initialAccuracy: accuracy,
        existingWaypoint: existingWaypoint,
      ),
    );
  }

  @override
  ConsumerState<WaypointDialog> createState() => _WaypointDialogState();
}

class _WaypointDialogState extends ConsumerState<WaypointDialog> {
  late TextEditingController _nameController;
  late TextEditingController _descController;
  late TextEditingController _latController;
  late TextEditingController _lngController;
  late MarkerCategory _selectedCategory;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingWaypoint;
    _nameController = TextEditingController(text: existing?.name ?? 'WP_${DateTime.now().millisecondsSinceEpoch % 10000}');
    _descController = TextEditingController(text: existing?.description ?? '');
    _latController = TextEditingController(text: (existing?.latitude ?? widget.initialLat).toStringAsFixed(6));
    _lngController = TextEditingController(text: (existing?.longitude ?? widget.initialLng).toStringAsFixed(6));
    _selectedCategory = existing != null
        ? MarkerCategory.fromString(existing.category)
        : MarkerCategory.other;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());

    if (lat == null || lng == null || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid latitude (-90..90) or longitude (-180..180)')),
      );
      return;
    }

    final name = _nameController.text.trim().isEmpty ? 'Waypoint' : _nameController.text.trim();
    final desc = _descController.text.trim().isEmpty ? null : _descController.text.trim();

    setState(() => _isSaving = true);

    if (widget.existingWaypoint != null) {
      final updated = widget.existingWaypoint!.copyWith(
        name: name,
        description: desc,
        category: _selectedCategory.label,
        latitude: lat,
        longitude: lng,
        updatedAt: DateTime.now(),
      );
      await TrackDatabase.instance.updateWaypoint(updated);
    } else {
      final activeProjectId = ref.read(activeProjectIdProvider);
      final waypoint = Waypoint(
        projectId: activeProjectId,
        name: name,
        description: desc,
        category: _selectedCategory.label,
        latitude: lat,
        longitude: lng,
        altitude: widget.initialAlt,
        accuracy: widget.initialAccuracy,
        createdAt: DateTime.now(),
      );
      await TrackDatabase.instance.insertWaypoint(waypoint);
    }

    ref.invalidate(waypointsProvider);

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Waypoint "$name" saved'),
          backgroundColor: Colors.green[800],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existingWaypoint != null ? 'Edit Waypoint' : 'Create Waypoint'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Waypoint Name',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MarkerCategory>(
              initialValue: _selectedCategory,
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: MarkerCategory.values.map((cat) {
                return DropdownMenuItem(
                  value: cat,
                  child: Row(
                    children: [
                      Icon(cat.icon, color: cat.color, size: 18),
                      const SizedBox(width: 8),
                      Text(cat.label),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (cat) {
                if (cat != null) setState(() => _selectedCategory = cat);
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _latController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'Latitude',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _lngController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'Longitude',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description (Optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
