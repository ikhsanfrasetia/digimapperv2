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
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.near_me, color: Color(0xFF10B981), size: 18),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'NAVIGATE TO COORDINATE',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
                letterSpacing: 0.5,
              ),
            ),
          ),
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
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Target Name',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _latController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Latitude (e.g. 3.5951)',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Longitude (e.g. 98.6722)',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                  const Text('Arrival Radius', style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500)),
                  Text('${_arrivalRadius.toInt()} m', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F172A))),
                ],
              ),
              Slider(
                value: _arrivalRadius,
                min: 5.0,
                max: 50.0,
                divisions: 9,
                label: '${_arrivalRadius.toInt()} m',
                activeColor: const Color(0xFF10B981),
                inactiveColor: const Color(0xFFE2E8F0),
                onChanged: (v) => setState(() => _arrivalRadius = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF64748B),
          ),
          child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.navigation, size: 15),
          label: const Text('START NAVIGATION', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
                backgroundColor: const Color(0xFF10B981),
              ),
            );
          },
        ),
      ],
    );
  }
}
