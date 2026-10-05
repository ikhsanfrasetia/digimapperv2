import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';

class PhotoViewerDialog extends StatelessWidget {
  final FieldMarkingPhoto? photo;
  final String? localFilePath;
  final VoidCallback? onDelete;

  const PhotoViewerDialog({
    super.key,
    this.photo,
    this.localFilePath,
    this.onDelete,
  });

  static Future<bool?> show(
    BuildContext context, {
    FieldMarkingPhoto? photo,
    String? localFilePath,
    VoidCallback? onDelete,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => PhotoViewerDialog(
          photo: photo,
          localFilePath: localFilePath,
          onDelete: onDelete,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = photo?.filePath ?? localFilePath;
    final file = path != null ? File(path) : null;
    final fileExists = file != null && file.existsSync();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(
          photo != null
              ? DateFormat('dd MMM yyyy HH:mm').format(photo!.createdAt)
              : 'Photo Preview',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          if (onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () {
                onDelete!();
                Navigator.of(context).pop(true);
              },
            ),
        ],
      ),
      body: Stack(
        children: [
          Center(
            child: fileExists
                ? InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 4.0,
                    child: Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.broken_image, size: 64, color: Colors.grey),
                          SizedBox(height: 8),
                          Text('Unable to load photo', style: TextStyle(color: Colors.white70)),
                        ],
                      ),
                    ),
                  )
                : const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.image_not_supported, size: 64, color: Colors.grey),
                      SizedBox(height: 8),
                      Text('Photo file not found on device storage', style: TextStyle(color: Colors.white70)),
                    ],
                  ),
          ),
          if (photo != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${PhotoWatermarkService.formatDmsLatitude(photo!.latitude)}   ${PhotoWatermarkService.formatDmsLongitude(photo!.longitude)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Accuracy: ${photo!.accuracy != null ? "±${photo!.accuracy!.toStringAsFixed(1)} m" : "N/A"}  |  Altitude: ${photo!.altitude != null ? "${photo!.altitude!.toStringAsFixed(1)} m" : "N/A"}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
