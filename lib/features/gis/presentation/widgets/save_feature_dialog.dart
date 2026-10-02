import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../domain/models/line_feature.dart';
import '../../domain/models/polygon_feature.dart';
import '../../domain/providers/gis_providers.dart';
import '../../domain/services/gis_calculator.dart';
import '../../../projects/domain/providers/project_providers.dart';

class SaveFeatureDialog extends ConsumerStatefulWidget {
  final bool isLine; // true for Line, false for Polygon/Area
  final List<LatLng> points;

  const SaveFeatureDialog({
    super.key,
    required this.isLine,
    required this.points,
  });

  static Future<void> showSaveLine(BuildContext context, List<LatLng> points) async {
    await showDialog(
      context: context,
      builder: (ctx) => SaveFeatureDialog(isLine: true, points: points),
    );
  }

  static Future<void> showSaveArea(BuildContext context, List<LatLng> points) async {
    await showDialog(
      context: context,
      builder: (ctx) => SaveFeatureDialog(isLine: false, points: points),
    );
  }

  @override
  ConsumerState<SaveFeatureDialog> createState() => _SaveFeatureDialogState();
}

class _SaveFeatureDialogState extends ConsumerState<SaveFeatureDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _descController;
  String _selectedCategory = 'General';
  int _selectedColorValue = 0xFF2196F3;

  final List<String> _categories = [
    'General',
    'Boundary',
    'Road / Path',
    'Waterway',
    'Plantation Block',
    'Survey Zone',
    'Infrastructure',
  ];

  final List<int> _colors = [
    0xFF2196F3, // Blue
    0xFF4CAF50, // Green
    0xFFFF9800, // Orange
    0xFFE91E63, // Pink
    0xFF9C27B0, // Purple
    0xFF00BCD4, // Cyan
    0xFFFFEB3B, // Yellow
    0xFFF44336, // Red
  ];

  @override
  void initState() {
    super.initState();
    final defaultTitle = widget.isLine
        ? 'Survey Line ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}'
        : 'Survey Area ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    _nameController = TextEditingController(text: defaultTitle);
    _descController = TextEditingController();
    _selectedColorValue = widget.isLine ? 0xFF2196F3 : 0xFF4CAF50;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLine = widget.isLine;
    final metricSummary = isLine
        ? 'Total Length: ${GisCalculator.formatDistance(GisCalculator.calculatePolylineDistance(widget.points).totalDistance)}'
        : 'Area: ${GisCalculator.formatArea(GisCalculator.calculatePolygonAreaAndPerimeter(widget.points).areaSquareMeters, unit: 'ha')}';

    return AlertDialog(
      title: Text(
        isLine ? 'SAVE AS LINE FEATURE' : 'SAVE AS AREA FEATURE',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isLine ? Colors.blue.withValues(alpha: 0.15) : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  metricSummary,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isLine ? Colors.lightBlueAccent : Colors.greenAccent,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Feature Name *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Please enter a name' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descController,
                decoration: const InputDecoration(
                  labelText: 'Description / Notes',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              const Text('Display Color', style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: _colors.map((c) {
                  final isSelected = _selectedColorValue == c;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedColorValue = c),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: isSelected ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: isLine ? Colors.blueAccent : Colors.green,
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            if (!_formKey.currentState!.validate()) return;

            final name = _nameController.text.trim();
            final desc = _descController.text.trim().isNotEmpty ? _descController.text.trim() : null;

            final activeProjectId = ref.read(activeProjectIdProvider);

            if (isLine) {
              final line = LineFeature.fromPoints(
                projectId: activeProjectId,
                name: name,
                category: _selectedCategory,
                description: desc,
                points: widget.points,
                colorValue: _selectedColorValue,
              );
              await ref.read(linesProvider.notifier).addLine(line);
            } else {
              final area = PolygonFeature.fromPoints(
                projectId: activeProjectId,
                name: name,
                category: _selectedCategory,
                description: desc,
                points: widget.points,
                fillColorValue: (_selectedColorValue & 0x00FFFFFF) | 0x33000000,
                strokeColorValue: _selectedColorValue,
              );
              await ref.read(areasProvider.notifier).addArea(area);
            }

            // Close measurement and dialog
            ref.read(measurementProvider.notifier).stop();
            if (context.mounted) {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('${isLine ? "Line" : "Area"} "$name" saved to GIS database'),
                  backgroundColor: Colors.teal,
                ),
              );
            }
          },
          child: const Text('Save Feature'),
        ),
      ],
    );
  }
}
