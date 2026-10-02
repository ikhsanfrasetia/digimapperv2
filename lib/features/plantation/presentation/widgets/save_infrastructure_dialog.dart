import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../gis/domain/models/line_feature.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/services/gis_calculator.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/providers/markers_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../../tracking/data/track_database.dart';
import '../../domain/models/infrastructure_preset.dart';

/// Form dialog tailored to an [InfrastructurePreset] with dynamic typed fields.
class SaveInfrastructureDialog extends ConsumerStatefulWidget {
  final InfrastructurePreset preset;
  final List<LatLng> points; // For lines (polyline) or point (single coordinate)

  const SaveInfrastructureDialog({
    super.key,
    required this.preset,
    required this.points,
  });

  /// Displays the dialog for saving a line infrastructure feature.
  static Future<void> showSaveLine(
    BuildContext context, {
    required InfrastructurePreset preset,
    required List<LatLng> points,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => SaveInfrastructureDialog(
        preset: preset,
        points: points,
      ),
    );
  }

  /// Displays the dialog for saving a point infrastructure feature.
  static Future<void> showSavePoint(
    BuildContext context, {
    required InfrastructurePreset preset,
    required LatLng position,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => SaveInfrastructureDialog(
        preset: preset,
        points: [position],
      ),
    );
  }

  @override
  ConsumerState<SaveInfrastructureDialog> createState() => _SaveInfrastructureDialogState();
}

class _SaveInfrastructureDialogState extends ConsumerState<SaveInfrastructureDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, dynamic> _fieldValues = {};
  final Map<String, TextEditingController> _controllers = {};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // Initialize field values and text controllers from preset schema
    for (final field in widget.preset.fields) {
      if (field.defaultValue != null) {
        _fieldValues[field.key] = field.defaultValue;
      }
      if (field.type != PresetFieldType.dropdown && field.type != PresetFieldType.boolean) {
        final initialText = field.defaultValue != null ? field.defaultValue.toString() : '';
        _controllers[field.key] = TextEditingController(text: initialText);
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final activeProjectId = ref.read(activeProjectIdProvider);
      final preset = widget.preset;

      // Extract text/number inputs from controllers
      for (final field in preset.fields) {
        if (_controllers.containsKey(field.key)) {
          final text = _controllers[field.key]!.text.trim();
          if (field.type == PresetFieldType.integer) {
            _fieldValues[field.key] = int.tryParse(text) ?? field.defaultValue ?? 0;
          } else if (field.type == PresetFieldType.decimal) {
            _fieldValues[field.key] = double.tryParse(text) ?? field.defaultValue ?? 0.0;
          } else {
            _fieldValues[field.key] = text;
          }
        }
      }

      final taggedAttributes = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: preset.type,
        fieldValues: _fieldValues,
      );

      final codeValue = _fieldValues[PlantationInfrastructureKeys.code]?.toString();
      final nameValue = _fieldValues[PlantationInfrastructureKeys.name]?.toString();
      final featureName = codeValue != null && codeValue.isNotEmpty
          ? (nameValue != null && nameValue.isNotEmpty ? '$codeValue - $nameValue' : codeValue)
          : '${preset.label} ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}';

      if (preset.isLine) {
        // Save as LineFeature
        final line = LineFeature.fromPoints(
          projectId: activeProjectId,
          name: featureName,
          category: preset.label,
          description: preset.description,
          points: widget.points,
          colorValue: preset.colorValue,
          strokeWidth: preset.strokeWidth,
          customAttributes: taggedAttributes,
        );

        await ref.read(linesProvider.notifier).addLine(line);
      } else {
        // Save as Waypoint
        final point = widget.points.first;
        final waypoint = Waypoint(
          projectId: activeProjectId,
          name: featureName,
          category: preset.label,
          description: preset.description,
          latitude: point.latitude,
          longitude: point.longitude,
          createdAt: DateTime.now(),
          customAttributes: taggedAttributes,
        );

        await TrackDatabase.instance.insertWaypoint(waypoint);
        ref.invalidate(waypointsProvider);
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${preset.label} "$featureName" berhasil disimpan'),
            backgroundColor: preset.color,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan ${widget.preset.label}: $e'),
            backgroundColor: Colors.red[800],
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = widget.preset;
    final isLine = preset.isLine;

    final metricSummary = isLine
        ? 'Panjang: ${GisCalculator.formatDistance(GisCalculator.calculatePolylineDistance(widget.points).totalDistance)} (${widget.points.length} titik)'
        : 'Koordinat: ${widget.points.first.latitude.toStringAsFixed(6)}, ${widget.points.first.longitude.toStringAsFixed(6)}';

    return AlertDialog(
      backgroundColor: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: preset.color.withValues(alpha: 0.5), width: 1.2),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: preset.color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(preset.icon, color: preset.color, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preset.label.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                Text(
                  metricSummary,
                  style: TextStyle(color: preset.color, fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final field in preset.fields) ...[
                  _buildFieldWidget(field),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          style: TextButton.styleFrom(
            minimumSize: const Size(80, 44),
            foregroundColor: Colors.white70,
          ),
          child: const Text('BATAL'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _handleSave,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(110, 44),
            backgroundColor: preset.color,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                )
              : const Text('SIMPAN', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildFieldWidget(PresetFieldDefinition field) {
    if (field.type == PresetFieldType.dropdown && field.dropdownOptions != null) {
      final currentValue = _fieldValues[field.key] ?? field.defaultValue ?? field.dropdownOptions!.first;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label,
            style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: currentValue.toString(),
            dropdownColor: const Color(0xFF0F172A),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
            items: field.dropdownOptions!.map((opt) {
              return DropdownMenuItem<String>(
                value: opt,
                child: Text(opt),
              );
            }).toList(),
            onChanged: (val) {
              setState(() {
                _fieldValues[field.key] = val;
              });
            },
          ),
        ],
      );
    }

    final controller = _controllers[field.key];
    final isNumber = field.type == PresetFieldType.integer || field.type == PresetFieldType.decimal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          field.label,
          style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 4),
        TextFormField(
          controller: controller,
          keyboardType: isNumber
              ? (field.type == PresetFieldType.decimal
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number)
              : TextInputType.text,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            hintText: field.hint,
            hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
            suffixText: field.unit,
            suffixStyle: const TextStyle(color: Colors.amberAccent, fontSize: 12),
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          validator: (value) {
            if (field.isRequired && (value == null || value.trim().isEmpty)) {
              return '${field.label} wajib diisi';
            }
            if (isNumber && value != null && value.trim().isNotEmpty) {
              if (field.type == PresetFieldType.decimal && double.tryParse(value) == null) {
                return 'Format angka desimal tidak valid';
              }
              if (field.type == PresetFieldType.integer && int.tryParse(value) == null) {
                return 'Format bilangan bulat tidak valid';
              }
            }
            return null;
          },
        ),
      ],
    );
  }
}
