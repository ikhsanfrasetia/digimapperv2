import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/polygon_feature.dart';
import '../../domain/models/polygon_marking_state.dart';
import '../../domain/providers/gis_providers.dart';
import '../../domain/providers/polygon_marking_provider.dart';
import '../../../projects/domain/providers/project_providers.dart';

class SavePolygonDialog extends ConsumerStatefulWidget {
  final PolygonMarkingState markingState;
  final VoidCallback? onSaved;

  const SavePolygonDialog({
    super.key,
    required this.markingState,
    this.onSaved,
  });

  static Future<bool?> show(
    BuildContext context, {
    required PolygonMarkingState markingState,
    VoidCallback? onSaved,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => SavePolygonDialog(
        markingState: markingState,
        onSaved: onSaved,
      ),
    );
  }

  @override
  ConsumerState<SavePolygonDialog> createState() => _SavePolygonDialogState();
}

class _SavePolygonDialogState extends ConsumerState<SavePolygonDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _descController;
  String _selectedCategory = 'Batas Blok';
  Color _selectedColor = const Color(0xFF00E676);
  double _opacity = 0.35;
  bool _isSaving = false;

  final List<String> _categories = [
    'Batas Blok',
    'Plot Sensus',
    'Kebun',
    'Area Genangan',
    'Jalan / Koridor',
    'Fasilitas',
    'Survey Khusus',
  ];

  final List<Color> _colorPresets = [
    const Color(0xFF00E676), // Green
    const Color(0xFF00E5FF), // Cyan
    const Color(0xFFFFD600), // Amber
    const Color(0xFFFF5252), // Red
    const Color(0xFFE040FB), // Purple
    const Color(0xFFFF9100), // Orange
  ];

  @override
  void initState() {
    super.initState();
    final areas = ref.read(areasProvider).valueOrNull ?? [];
    final nextNum = (areas.length + 1).toString().padLeft(3, '0');
    _nameController = TextEditingController(text: 'Polygon $nextNum');
    _descController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final points = widget.markingState.points;
      final int alpha = (_opacity * 255).round().clamp(0, 255);
      final int baseRgb = _selectedColor.toARGB32() & 0x00FFFFFF;
      final int fillColorVal = baseRgb | (alpha << 24);
      final int strokeColorVal = baseRgb | (0xFF << 24);

      final activeProjectId = ref.read(activeProjectIdProvider);

      final feature = PolygonFeature.fromPoints(
        projectId: activeProjectId,
        name: _nameController.text.trim(),
        category: _selectedCategory,
        description: _descController.text.trim().isNotEmpty
            ? _descController.text.trim()
            : null,
        points: points,
        fillColorValue: fillColorVal,
        strokeColorValue: strokeColorVal,
        strokeWidth: 2.5,
      );

      await ref.read(areasProvider.notifier).addArea(feature);
      ref.read(polygonMarkingProvider.notifier).cancel();

      if (mounted) {
        widget.onSaved?.call();
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.teal.shade800,
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.tealAccent),
                const SizedBox(width: 8),
                Text('Polygon "${feature.name}" berhasil disimpan!'),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Gagal menyimpan polygon: $e'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.0),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.crop_square, color: Color(0xFF10B981), size: 20),
          ),
          const SizedBox(width: 10),
          const Text(
            'SIMPAN POLYGON',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.bold,
              fontSize: 16,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Summary Badge (Area & Perimeter)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Column(
                      children: [
                        const Text(
                          'LUAS AREA',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.markingState.formattedAreaHa,
                          style: const TextStyle(
                            color: Color(0xFF059669),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                    Container(height: 24, width: 1, color: const Color(0xFFCBD5E1)),
                    Column(
                      children: [
                        const Text(
                          'KELILING',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.markingState.formattedPerimeter,
                          style: const TextStyle(
                            color: Color(0xFFD97706),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                    Container(height: 24, width: 1, color: const Color(0xFFCBD5E1)),
                    Column(
                      children: [
                        const Text(
                          'TITIK',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.markingState.pointCount}',
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Name Field
              TextFormField(
                controller: _nameController,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Nama Polygon',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981)),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Nama polygon wajib diisi';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 12),

              // Category Selector
              DropdownButtonFormField<String>(
                initialValue: _selectedCategory,
                dropdownColor: Colors.white,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Kategori',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981)),
                  ),
                ),
                items: _categories.map((cat) {
                  return DropdownMenuItem(value: cat, child: Text(cat));
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),

              const SizedBox(height: 12),

              // Description Field
              TextFormField(
                controller: _descController,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Deskripsi / Catatan (Opsional)',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981)),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Color Preset Picker
              const Text(
                'Warna Polygon',
                style: TextStyle(color: Color(0xFF475569), fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: _colorPresets.map((col) {
                  final isSelected = _selectedColor.toARGB32() == col.toARGB32();
                  return GestureDetector(
                    onTap: () => setState(() => _selectedColor = col),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? const Color(0xFF0F172A) : Colors.transparent,
                          width: 2.5,
                        ),
                        boxShadow: isSelected
                            ? [BoxShadow(color: col.withValues(alpha: 0.6), blurRadius: 6)]
                            : null,
                      ),
                      child: isSelected
                          ? const Icon(Icons.check, size: 16, color: Colors.white)
                          : null,
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 12),

              // Opacity Slider
              Row(
                children: [
                  const Text('Transparansi', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                  Expanded(
                    child: Slider(
                      value: _opacity,
                      min: 0.1,
                      max: 0.9,
                      divisions: 8,
                      activeColor: _selectedColor,
                      onChanged: (val) => setState(() => _opacity = val),
                    ),
                  ),
                  Text(
                    '${(_opacity * 100).toInt()}%',
                    style: const TextStyle(color: Color(0xFF475569), fontSize: 11, fontFamily: 'monospace'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('BATAL', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
        ),
        ElevatedButton.icon(
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.save, size: 16),
          label: const Text('SIMPAN POLYGON', style: TextStyle(fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ],
    );
  }
}
