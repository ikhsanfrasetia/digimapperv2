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
  bool _isSaving = false;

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
    final now = DateTime.now();
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final defaultTitle = widget.isLine
        ? 'Garis Ukur $timeStr'
        : 'Area Ukur $timeStr';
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
        ? 'Total Panjang: ${GisCalculator.formatDistance(GisCalculator.calculatePolylineDistance(widget.points).totalDistance)}'
        : 'Luas Area: ${GisCalculator.formatArea(GisCalculator.calculatePolygonAreaAndPerimeter(widget.points).areaSquareMeters, unit: 'ha')}';

    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      title: Text(
        isLine ? 'SIMPAN SEBAGAI GARIS' : 'SIMPAN SEBAGAI AREA',
        style: const TextStyle(
          color: Color(0xFF0F172A),
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Metric Summary Badge
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isLine ? const Color(0xFFE0F2FE) : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isLine ? const Color(0xFFBAE6FD) : const Color(0xFFA7F3D0),
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isLine ? Icons.timeline_rounded : Icons.crop_square_rounded,
                      size: 16,
                      color: isLine ? const Color(0xFF0369A1) : const Color(0xFF047857),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        metricSummary,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: isLine ? const Color(0xFF0369A1) : const Color(0xFF047857),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Feature Name
              TextFormField(
                controller: _nameController,
                enabled: !_isSaving,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  labelText: 'Nama Fitur *',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  hintText: isLine ? 'Contoh: Batas Blok A' : 'Contoh: Blok Kebun 01',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                  errorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFEF4444)),
                  ),
                  isDense: true,
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Nama fitur wajib diisi' : null,
              ),
              const SizedBox(height: 12),

              // Category Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedCategory,
                dropdownColor: Colors.white,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  labelText: 'Kategori',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                ),
                items: _categories
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(c, style: const TextStyle(color: Color(0xFF0F172A))),
                        ))
                    .toList(),
                onChanged: _isSaving
                    ? null
                    : (val) {
                        if (val != null) setState(() => _selectedCategory = val);
                      },
              ),
              const SizedBox(height: 12),

              // Description
              TextFormField(
                controller: _descController,
                enabled: !_isSaving,
                maxLines: 2,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  labelText: 'Deskripsi / Catatan',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  hintText: 'Tambahkan catatan opsional...',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                ),
              ),
              const SizedBox(height: 14),

              // Color Picker
              const Text(
                'Warna Tampilan',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _colors.map((c) {
                  final isSelected = _selectedColorValue == c;
                  return GestureDetector(
                    onTap: _isSaving ? null : () => setState(() => _selectedColorValue = c),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                          width: isSelected ? 2.5 : 1,
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                          ),
                          child: isSelected
                              ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                              : null,
                        ),
                      ),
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
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF64748B),
          ),
          child: const Text(
            'Batal',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: _isSaving
              ? null
              : () async {
                  if (!_formKey.currentState!.validate()) return;

                  setState(() {
                    _isSaving = true;
                  });

                  final name = _nameController.text.trim();
                  final desc = _descController.text.trim().isNotEmpty ? _descController.text.trim() : null;
                  final activeProjectId = ref.read(activeProjectIdProvider);

                  try {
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
                          content: Text('${isLine ? "Garis" : "Area"} "$name" berhasil disimpan ke database GIS'),
                          backgroundColor: const Color(0xFF059669),
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        _isSaving = false;
                      });
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Gagal menyimpan fitur: $e'),
                          backgroundColor: const Color(0xFFEF4444),
                        ),
                      );
                    }
                  }
                },
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Simpan Fitur',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
        ),
      ],
    );
  }
}
