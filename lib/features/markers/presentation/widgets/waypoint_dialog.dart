import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';

/// Result returned when a waypoint is saved successfully via WaypointDialog.
class WaypointSaveResult {
  final int? waypointId;
  final String name;
  final int photoCount;
  final bool isEdit;

  const WaypointSaveResult({
    this.waypointId,
    required this.name,
    required this.photoCount,
    this.isEdit = false,
  });
}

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

  static Future<WaypointSaveResult?> show(
    BuildContext context, {
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    Waypoint? existingWaypoint,
  }) {
    return showDialog<WaypointSaveResult>(
      context: context,
      barrierDismissible: false,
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
  bool _showManualCoordinates = false;

  final List<File> _capturedPhotos = [];
  List<Map<String, dynamic>> _existingPhotos = [];
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    final existing = widget.existingWaypoint;
    _nameController = TextEditingController(
      text: existing?.name ?? 'WP_${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    _descController = TextEditingController(text: existing?.description ?? '');
    _latController = TextEditingController(
      text: (existing?.latitude ?? widget.initialLat).toStringAsFixed(6),
    );
    _lngController = TextEditingController(
      text: (existing?.longitude ?? widget.initialLng).toStringAsFixed(6),
    );
    _selectedCategory = existing != null
        ? MarkerCategory.fromString(existing.category)
        : MarkerCategory.other;

    if (existing != null) {
      _existingPhotos = List<Map<String, dynamic>>.from(existing.photos);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _latController.dispose();
    _lngController.dispose();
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
            content: Text('Kamera / Galeri tidak dapat diakses: $e'),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;

    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());

    if (lat == null || lng == null || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nilai Latitude (-90..90) atau Longitude (-180..180) tidak valid'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    final name = _nameController.text.trim().isEmpty ? 'Waypoint' : _nameController.text.trim();
    final desc = _descController.text.trim().isEmpty ? null : _descController.text.trim();
    final now = DateTime.now();

    setState(() => _isSaving = true);

    try {
      // Process newly captured photos
      final processedNewPhotos = <Map<String, dynamic>>[];
      for (final photoFile in _capturedPhotos) {
        try {
          final photoMeta = await PhotoWatermarkService.processAndSaveWaypointPhoto(
            sourceFile: photoFile,
            waypointId: widget.existingWaypoint?.id ?? now.millisecondsSinceEpoch,
            latitude: lat,
            longitude: lng,
            altitude: widget.initialAlt,
            accuracy: widget.initialAccuracy,
            timestamp: now,
          );
          processedNewPhotos.add(photoMeta);
        } catch (e) {
          debugPrint('Error saving photo for waypoint: $e');
        }
      }

      final allPhotos = [..._existingPhotos, ...processedNewPhotos];
      final customAttrs = Map<String, dynamic>.from(widget.existingWaypoint?.customAttributes ?? {});
      if (allPhotos.isNotEmpty) {
        customAttrs['photos'] = allPhotos;
      } else {
        customAttrs.remove('photos');
      }

      int? savedWaypointId = widget.existingWaypoint?.id;
      final isEdit = widget.existingWaypoint != null;

      if (isEdit) {
        final updated = widget.existingWaypoint!.copyWith(
          name: name,
          description: desc,
          category: _selectedCategory.label,
          latitude: lat,
          longitude: lng,
          updatedAt: now,
          customAttributes: customAttrs,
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
          createdAt: now,
          customAttributes: customAttrs,
        );
        savedWaypointId = await TrackDatabase.instance.insertWaypoint(waypoint);
      }

      if (mounted) {
        Navigator.of(context).pop(
          WaypointSaveResult(
            waypointId: savedWaypointId,
            name: name,
            photoCount: allPhotos.length,
            isEdit: isEdit,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error saving waypoint: $e');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan waypoint: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingWaypoint != null;
    final latVal = double.tryParse(_latController.text) ?? widget.initialLat;
    final lngVal = double.tryParse(_lngController.text) ?? widget.initialLng;

    return SafeArea(
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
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
              child: Icon(
                isEditing ? Icons.edit_location_alt_rounded : Icons.add_location_alt_rounded,
                color: const Color(0xFF10B981),
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                isEditing ? 'Edit Waypoint' : 'Buat Waypoint',
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Coordinate Summary Badge
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.location_on_rounded, size: 15, color: Color(0xFF10B981)),
                        SizedBox(width: 6),
                        Text(
                          'LOKASI TERPILIH',
                          style: TextStyle(
                            color: Color(0xFF10B981),
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${latVal.toStringAsFixed(6)}, ${lngVal.toStringAsFixed(6)}',
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 13.5,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.initialAlt != null || widget.initialAccuracy != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${widget.initialAlt != null ? 'Elevasi: ${widget.initialAlt!.toStringAsFixed(1)}m' : ''} ${widget.initialAccuracy != null ? '• Akurasi: ±${widget.initialAccuracy!.toStringAsFixed(1)}m' : ''}',
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Waypoint Name
              TextField(
                controller: _nameController,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  labelText: 'Nama Waypoint / Titik',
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
                  prefixIcon: const Icon(Icons.label_outline_rounded, size: 18, color: Color(0xFF64748B)),
                ),
              ),
              const SizedBox(height: 12),

              // Category Dropdown
              DropdownButtonFormField<MarkerCategory>(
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
                  prefixIcon: const Icon(Icons.category_outlined, size: 18, color: Color(0xFF64748B)),
                ),
                items: MarkerCategory.values.map((cat) {
                  return DropdownMenuItem(
                    value: cat,
                    child: Row(
                      children: [
                        Icon(cat.icon, color: cat.color, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          cat.label,
                          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (cat) {
                  if (cat != null) setState(() => _selectedCategory = cat);
                },
              ),
              const SizedBox(height: 12),

              // Description
              TextField(
                controller: _descController,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Deskripsi / Catatan Lapangan (Opsional)',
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

              // PHOTOS SECTION
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'FOTO (${_existingPhotos.length + _capturedPhotos.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                      letterSpacing: 0.3,
                    ),
                  ),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined, size: 16),
                        label: const Text('CAMERA', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: const Color(0xFF059669),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton.icon(
                        onPressed: _isSaving ? null : () => _takePhoto(source: ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 16),
                        label: const Text('GALLERY', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: const Color(0xFF0284C7),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (_existingPhotos.isNotEmpty || _capturedPhotos.isNotEmpty) ...[
                const SizedBox(height: 6),
                SizedBox(
                  height: 76,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // 1. Existing Saved Photos
                        ..._existingPhotos.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final photoData = entry.value;
                          final filePath = photoData['file_path'] as String?;
                          final file = filePath != null ? File(filePath) : null;
                          final exists = file != null && file.existsSync();

                          return Container(
                            width: 76,
                            margin: const EdgeInsets.only(right: 8),
                            child: Stack(
                              children: [
                                GestureDetector(
                                  onTap: () {
                                    if (filePath != null) {
                                      PhotoViewerDialog.show(
                                        context,
                                        localFilePath: filePath,
                                      );
                                    }
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 76,
                                      height: 76,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: exists
                                          ? Image.file(file, fit: BoxFit.cover)
                                          : const Center(
                                              child: Icon(Icons.broken_image_outlined, size: 24, color: Color(0xFF94A3B8)),
                                            ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: GestureDetector(
                                    onTap: _isSaving
                                        ? null
                                        : () {
                                            setState(() {
                                              _existingPhotos.removeAt(idx);
                                            });
                                          },
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFEF4444),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.close, size: 12, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        // 2. Newly Captured Photos
                        ..._capturedPhotos.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final file = entry.value;

                          return Container(
                            width: 76,
                            margin: const EdgeInsets.only(right: 8),
                            child: Stack(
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
                                    child: Container(
                                      width: 76,
                                      height: 76,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Image.file(file, fit: BoxFit.cover),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: GestureDetector(
                                    onTap: _isSaving
                                        ? null
                                        : () {
                                            setState(() {
                                              _capturedPhotos.removeAt(idx);
                                            });
                                          },
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFEF4444),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.close, size: 12, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // Optional Manual Coordinate Toggle
              InkWell(
                onTap: () => setState(() => _showManualCoordinates = !_showManualCoordinates),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Row(
                    children: [
                      Icon(
                        _showManualCoordinates ? Icons.expand_less : Icons.expand_more,
                        size: 16,
                        color: const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _showManualCoordinates ? 'Sembunyikan Input Koordinat Manual' : 'Koreksi Koordinat Manual (Opsional)',
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (_showManualCoordinates) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _latController,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w500,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: InputDecoration(
                          labelText: 'Latitude',
                          labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _lngController,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w500,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: InputDecoration(
                          labelText: 'Longitude',
                          labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.pop(context),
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
            onPressed: _isSaving ? null : _save,
            child: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text(
                    'Simpan',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
          ),
        ],
      ),
    );
  }
}
