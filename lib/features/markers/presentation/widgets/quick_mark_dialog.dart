import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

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

  static Future<void> show(
    BuildContext context, {
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    int? trackId,
  }) {
    return showModalBottomSheet(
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
    try {
      final pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (pickedFile != null) {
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

    ref.invalidate(fieldMarkingsProvider);

    if (mounted) {
      Navigator.pop(context);
      final photoCountText = _capturedPhotos.isNotEmpty
          ? ' with ${_capturedPhotos.length} photo${_capturedPhotos.length > 1 ? "s" : ""}'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Field Mark "$title" saved$photoCountText'),
          duration: const Duration(seconds: 2),
          backgroundColor: Colors.green[800],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 12 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey[600],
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
                          Icon(Icons.location_on, color: _selectedCategory.color, size: 24),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.trackId != null ? 'QUICK FIELD MARK' : 'MARK LOCATION',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.accuracy != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'GPS ±${widget.accuracy!.toStringAsFixed(1)}m',
                          style: const TextStyle(fontSize: 12, color: Colors.greenAccent),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${widget.latitude.toStringAsFixed(5)}, ${widget.longitude.toStringAsFixed(5)}',
                  style: TextStyle(color: Colors.grey[400], fontSize: 13),
                ),
                const Divider(height: 20),
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title / Subject',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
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
                          Icon(cat.icon, color: cat.color, size: 20),
                          const SizedBox(width: 10),
                          Text(cat.label),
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
                const SizedBox(height: 14),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Field Note / Observation (Optional)',
                    hintText: 'Enter observation details, condition...',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),

                // PHOTOS SECTION
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'PHOTOS (${_capturedPhotos.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[400],
                      ),
                    ),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: const Text('CAMERA', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: Colors.tealAccent,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.gallery),
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: const Text('GALLERY', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: Colors.lightBlueAccent,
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
                            Positioned(
                              top: 2,
                              right: 2,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _capturedPhotos.removeAt(index);
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Colors.black87,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close, size: 16, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: const Icon(Icons.check),
                    label: Text(
                      _isSaving ? 'SAVING...' : 'SAVE MARKING',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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

