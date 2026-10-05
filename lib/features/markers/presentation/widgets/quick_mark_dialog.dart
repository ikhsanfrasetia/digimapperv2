import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

/// Result returned when a field marking is saved successfully via QuickMarkDialog.
class QuickMarkSaveResult {
  final int markingId;
  final String title;
  final int photoCount;

  const QuickMarkSaveResult({
    required this.markingId,
    required this.title,
    required this.photoCount,
  });
}

class QuickMarkDialog extends ConsumerStatefulWidget {
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? heading;
  final double? speed;
  final int? trackId;

  const QuickMarkDialog({
    super.key,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.heading,
    this.speed,
    this.trackId,
  });

  static Future<QuickMarkSaveResult?> show(
    BuildContext context, {
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    int? trackId,
  }) {
    return showModalBottomSheet<QuickMarkSaveResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => QuickMarkDialog(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        accuracy: accuracy,
        heading: heading,
        speed: speed,
        trackId: trackId,
      ),
    );
  }

  @override
  ConsumerState<QuickMarkDialog> createState() => _QuickMarkDialogState();
}

class _QuickMarkDialogState extends ConsumerState<QuickMarkDialog> {
  late TextEditingController _titleController;
  late TextEditingController _noteController;
  MarkerCategory _selectedCategory = MarkerCategory.other;
  bool _isSaving = false;
  final List<File> _capturedPhotos = [];
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    final timeStr = DateFormat('HH:mm:ss').format(DateTime.now());
    _titleController = TextEditingController(text: 'Mark $timeStr');
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _takePhoto({ImageSource source = ImageSource.camera}) async {
    if (_isSaving) return;
    try {
      final pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (pickedFile != null && mounted) {
        setState(() {
          _capturedPhotos.add(File(pickedFile.path));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Camera unavailable or permission denied: $e'),
            backgroundColor: Colors.orange[800],
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final title = _titleController.text.trim().isEmpty
          ? '${_selectedCategory.label} ${DateFormat('HH:mm').format(DateTime.now())}'
          : _titleController.text.trim();

      final note = _noteController.text.trim().isEmpty ? null : _noteController.text.trim();
      final now = DateTime.now();
      final activeProjectId = ref.read(activeProjectIdProvider);

      final marking = FieldMarking(
        projectId: activeProjectId,
        trackId: widget.trackId,
        title: title,
        category: _selectedCategory.label,
        note: note,
        latitude: widget.latitude,
        longitude: widget.longitude,
        altitude: widget.altitude,
        accuracy: widget.accuracy,
        heading: widget.heading,
        speed: widget.speed,
        createdAt: now,
      );

      // 1. Insert marking into DB
      final markingId = await TrackDatabase.instance.insertFieldMarking(marking);

      // 2. Process and save associated photos if any
      for (final photoFile in _capturedPhotos) {
        try {
          final processedPhoto = await PhotoWatermarkService.processAndSavePhoto(
            sourceFile: photoFile,
            markingId: markingId,
            latitude: widget.latitude,
            longitude: widget.longitude,
            altitude: widget.altitude,
            accuracy: widget.accuracy,
            heading: widget.heading,
            speed: widget.speed,
            timestamp: now,
          );
          await TrackDatabase.instance.insertFieldMarkingPhoto(processedPhoto);
        } catch (e) {
          debugPrint('Error saving photo for marking $markingId: $e');
        }
      }

      if (mounted) {
        Navigator.of(context).pop(
          QuickMarkSaveResult(
            markingId: markingId,
            title: title,
            photoCount: _capturedPhotos.length,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error saving field marking: $e');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save field mark: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1.0)),
        boxShadow: [
          BoxShadow(
            color: Color(0x180F172A),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 12 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: _selectedCategory.color.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.location_on, color: _selectedCategory.color, size: 18),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.trackId != null ? 'QUICK FIELD MARK' : 'MARK LOCATION',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: Color(0xFF0F172A),
                                letterSpacing: 0.5,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.accuracy != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF10B981), width: 1),
                            ),
                            child: Text(
                              'GPS ±${widget.accuracy!.toStringAsFixed(1)}m',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                            ),
                          ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 20),
                          onPressed: () => Navigator.pop(context),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${widget.latitude.toStringAsFixed(6)}, ${widget.longitude.toStringAsFixed(6)}',
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 12, fontFamily: 'monospace'),
                ),
                const Divider(height: 18, color: Color(0xFFE2E8F0)),
                TextField(
                  controller: _titleController,
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Title / Subject',
                    labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<MarkerCategory>(
                  initialValue: _selectedCategory,
                  dropdownColor: Colors.white,
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Category',
                    labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5)),
                    isDense: true,
                  ),
                  items: MarkerCategory.values.map((cat) {
                    return DropdownMenuItem(
                      value: cat,
                      child: Row(
                        children: [
                          Icon(cat.icon, color: cat.color, size: 18),
                          const SizedBox(width: 10),
                          Text(cat.label, style: const TextStyle(color: Color(0xFF0F172A))),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (cat) {
                    if (cat != null) {
                      setState(() => _selectedCategory = cat);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Field Note / Observation (Optional)',
                    labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    hintText: 'Enter observation details, condition...',
                    hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5)),
                    alignLabelWithHint: true,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),

                // PHOTOS SECTION
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'PHOTOS (${_capturedPhotos.length})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, size: 16),
                          label: const Text('CAMERA', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: const Color(0xFF059669),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.gallery),
                          icon: const Icon(Icons.photo_library, size: 16),
                          label: const Text('GALLERY', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: const Color(0xFF0284C7),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (_capturedPhotos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 80,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _capturedPhotos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final file = _capturedPhotos[index];
                        return Stack(
                          children: [
                            GestureDetector(
                              onTap: () {
                                PhotoViewerDialog.show(
                                  context,
                                  localFilePath: file.path,
                                );
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.file(
                                    file,
                                    width: 80,
                                    height: 80,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: GestureDetector(
                                onTap: _isSaving
                                    ? null
                                    : () {
                                        setState(() {
                                          _capturedPhotos.removeAt(index);
                                        });
                                      },
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Color(0xCC0F172A),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(
                      _isSaving ? 'SAVING...' : 'SAVE MARKING',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

