import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';

class CoordinateNavigationDialog extends ConsumerStatefulWidget {
  final LatLng? initialLocation;

  const CoordinateNavigationDialog({super.key, this.initialLocation});

  static Future<void> show(BuildContext context, {LatLng? initialLocation}) async {
    await showDialog(
      context: context,
      builder: (ctx) => CoordinateNavigationDialog(initialLocation: initialLocation),
    );
  }

  @override
  ConsumerState<CoordinateNavigationDialog> createState() => _CoordinateNavigationDialogState();
}

class _CoordinateNavigationDialogState extends ConsumerState<CoordinateNavigationDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _latController;
  late TextEditingController _lonController;
  late TextEditingController _titleController;
  double _arrivalRadius = 10.0;

  @override
  void initState() {
    super.initState();
    _latController = TextEditingController(
      text: widget.initialLocation != null ? widget.initialLocation!.latitude.toStringAsFixed(6) : '',
    );
    _lonController = TextEditingController(
      text: widget.initialLocation != null ? widget.initialLocation!.longitude.toStringAsFixed(6) : '',
    );
    _titleController = TextEditingController(text: 'Coordinate Target');
  }

  @override
  void dispose() {
    _latController.dispose();
    _lonController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.near_me, color: Colors.tealAccent, size: 22),
          SizedBox(width: 8),
          Text('NAVIGATE TO COORDINATE', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ],
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Target Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _latController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(
                  labelText: 'Latitude (e.g. 3.5951)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'Enter latitude';
                  final lat = double.tryParse(val.trim());
                  if (lat == null || lat < -90.0 || lat > 90.0) return 'Invalid latitude (-90 to 90)';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _lonController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(
                  labelText: 'Longitude (e.g. 98.6722)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'Enter longitude';
                  final lon = double.tryParse(val.trim());
                  if (lon == null || lon < -180.0 || lon > 180.0) return 'Invalid longitude (-180 to 180)';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Arrival Radius', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  Text('${_arrivalRadius.toInt()} m', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ],
              ),
              Slider(
                value: _arrivalRadius,
                min: 5.0,
                max: 50.0,
                divisions: 9,
                label: '${_arrivalRadius.toInt()} m',
                onChanged: (v) => setState(() => _arrivalRadius = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.navigation, size: 16),
          label: const Text('START NAVIGATION'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;

            final lat = double.parse(_latController.text.trim());
            final lon = double.parse(_lonController.text.trim());
            final title = _titleController.text.trim().isEmpty ? 'Coordinate Target' : _titleController.text.trim();

            final target = NavigationTarget.fromCoordinate(
              LatLng(lat, lon),
              title: title,
            );

            ref.read(navigationSessionProvider.notifier).startNavigation(
              target,
              arrivalRadius: _arrivalRadius,
            );

            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Navigating to "$title" (${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)})'),
                backgroundColor: Colors.teal,
              ),
            );
          },
        ),
      ],
    );
  }
}
