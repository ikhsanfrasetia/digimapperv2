import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'storage_service.dart';
import '../../features/markers/domain/models/field_marking_photo.dart';

class PhotoWatermarkService {
  /// Converts decimal degrees to Degree Minute Second string (e.g., 3°45'12.1"S)
  static String formatDmsLatitude(double lat) {
    final hemi = lat >= 0 ? 'N' : 'S';
    final absVal = lat.abs();
    final deg = absVal.floor();
    final minFloat = (absVal - deg) * 60;
    final min = minFloat.floor();
    final sec = (minFloat - min) * 60;
    return '$deg°$min\'${sec.toStringAsFixed(1)}"$hemi';
  }

  static String formatDmsLongitude(double lng) {
    final hemi = lng >= 0 ? 'E' : 'W';
    final absVal = lng.abs();
    final deg = absVal.floor();
    final minFloat = (absVal - deg) * 60;
    final min = minFloat.floor();
    final sec = (minFloat - min) * 60;
    return '$deg°$min\'${sec.toStringAsFixed(1)}"$hemi';
  }

  static String formatTimestamp(DateTime dt) {
    return DateFormat('dd MMM yyyy • HH:mm:ss').format(dt);
  }

  /// Builds watermark text lines
  static List<String> buildWatermarkLines({
    required DateTime timestamp,
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
  }) {
    final lines = <String>[];
    lines.add(formatTimestamp(timestamp));
    lines.add('${formatDmsLatitude(latitude)}  ${formatDmsLongitude(longitude)}');
    
    final metaParts = <String>[];
    if (accuracy != null && accuracy > 0) {
      metaParts.add('Accuracy ±${accuracy.toStringAsFixed(1)} m');
    }
    if (altitude != null && altitude > -500) {
      metaParts.add('Alt ${altitude.toStringAsFixed(1)} m');
    }
    if (metaParts.isNotEmpty) {
      lines.add(metaParts.join(' | '));
    }
    return lines;
  }

  /// Draws a semi-transparent overlay banner with timestamp and GPS info on image bytes
  static Future<Uint8List> applyWatermarkToBytes({
    required Uint8List imageBytes,
    required DateTime timestamp,
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
  }) async {
    final codec = await ui.instantiateImageCodec(imageBytes);
    final frame = await codec.getNextFrame();
    final originalImage = frame.image;
    final width = originalImage.width.toDouble();
    final height = originalImage.height.toDouble();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    // 1. Draw original image
    final paint = Paint();
    canvas.drawImage(originalImage, Offset.zero, paint);

    // 2. Compute dynamic scale based on image dimensions
    final baseScale = (width / 1000.0).clamp(0.6, 4.0);
    final fontSize = 20.0 * baseScale;
    final padding = 16.0 * baseScale;
    final lineSpacing = 6.0 * baseScale;

    final lines = buildWatermarkLines(
      timestamp: timestamp,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      accuracy: accuracy,
    );

    // 3. Layout text lines to compute required overlay banner height
    final textPainters = <TextPainter>[];
    double totalTextHeight = 0;
    double maxTextWidth = 0;

    for (int i = 0; i < lines.length; i++) {
      final isHeader = i == 0;
      final tp = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(
            color: Colors.white,
            fontSize: isHeader ? fontSize * 1.1 : fontSize,
            fontWeight: isHeader ? FontWeight.bold : FontWeight.w500,
            shadows: const [
              Shadow(
                color: Colors.black87,
                blurRadius: 4,
                offset: Offset(1, 1),
              ),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      tp.layout(maxWidth: width - (padding * 4));
      textPainters.add(tp);
      totalTextHeight += tp.height + (i > 0 ? lineSpacing : 0);
      if (tp.width > maxTextWidth) maxTextWidth = tp.width;
    }

    final bannerHeight = totalTextHeight + (padding * 2);
    final bannerRect = Rect.fromLTWH(0, height - bannerHeight, width, bannerHeight);

    // 4. Draw semi-transparent gradient background for optimal contrast
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, height - bannerHeight),
        Offset(0, height),
        [
          const Color(0x66000000),
          const Color(0xCC000000),
        ],
      );
    canvas.drawRect(bannerRect, bgPaint);

    // Accent line above banner
    final accentPaint = Paint()
      ..color = const Color(0xFF2E7D32).withValues(alpha: 0.8)
      ..strokeWidth = 3.0 * baseScale;
    canvas.drawLine(
      Offset(0, height - bannerHeight),
      Offset(width, height - bannerHeight),
      accentPaint,
    );

    // 5. Paint text lines onto canvas
    double currentY = height - bannerHeight + padding;
    for (final tp in textPainters) {
      tp.paint(canvas, Offset(padding * 1.5, currentY));
      currentY += tp.height + lineSpacing;
    }

    // 6. Complete and render to PNG image bytes
    final picture = recorder.endRecording();
    final finalImage = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await finalImage.toByteData(format: ui.ImageByteFormat.png);

    return byteData!.buffer.asUint8List();
  }

  /// Processes a captured photo file: saves original and watermarked versions to app storage
  static Future<FieldMarkingPhoto> processAndSavePhoto({
    required File sourceFile,
    required int markingId,
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    required DateTime timestamp,
  }) async {
    final markingDir = await StorageService.getPhotosDirectoryForMarking(markingId);
    final timestampMillis = timestamp.millisecondsSinceEpoch;
    
    final originalFileName = 'orig_$timestampMillis.jpg';
    final overlayFileName = 'photo_$timestampMillis.png';

    final originalPath = p.join(markingDir, originalFileName);
    final overlayPath = p.join(markingDir, overlayFileName);

    // 1. Copy original file to app storage archive
    await sourceFile.copy(originalPath);

    // 2. Read bytes and apply overlay
    final rawBytes = await sourceFile.readAsBytes();
    Uint8List processedBytes;
    bool hasOverlay = true;

    try {
      processedBytes = await applyWatermarkToBytes(
        imageBytes: rawBytes,
        timestamp: timestamp,
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        accuracy: accuracy,
      );
    } catch (e) {
      // Fallback if canvas rendering fails: use raw bytes without crashing
      processedBytes = rawBytes;
      hasOverlay = false;
    }

    // 3. Save watermarked photo
    final overlayFile = File(overlayPath);
    await overlayFile.writeAsBytes(processedBytes);

    return FieldMarkingPhoto(
      markingId: markingId,
      filePath: overlayPath,
      originalFilePath: originalPath,
      createdAt: timestamp,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      accuracy: accuracy,
      heading: heading,
      speed: speed,
      hasTimestampOverlay: hasOverlay,
    );
  }

  /// Processes a captured photo file for a Waypoint, storing to waypoint-specific storage
  /// and returning a serializable metadata map for `Waypoint.customAttributes['photos']`.
  static Future<Map<String, dynamic>> processAndSaveWaypointPhoto({
    required File sourceFile,
    required int waypointId,
    required double latitude,
    required double longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    required DateTime timestamp,
  }) async {
    final waypointDir = await StorageService.getPhotosDirectoryForWaypoint(waypointId);
    final timestampMillis = timestamp.millisecondsSinceEpoch;
    
    final originalFileName = 'orig_$timestampMillis.jpg';
    final overlayFileName = 'photo_$timestampMillis.png';

    final originalPath = p.join(waypointDir, originalFileName);
    final overlayPath = p.join(waypointDir, overlayFileName);

    // 1. Copy original file to app storage archive
    await sourceFile.copy(originalPath);

    // 2. Read bytes and apply overlay
    final rawBytes = await sourceFile.readAsBytes();
    Uint8List processedBytes;
    bool hasOverlay = true;

    try {
      processedBytes = await applyWatermarkToBytes(
        imageBytes: rawBytes,
        timestamp: timestamp,
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        accuracy: accuracy,
      );
    } catch (e) {
      processedBytes = rawBytes;
      hasOverlay = false;
    }

    // 3. Save watermarked photo
    final overlayFile = File(overlayPath);
    await overlayFile.writeAsBytes(processedBytes);

    return {
      'file_path': overlayPath,
      'original_file_path': originalPath,
      'created_at': timestamp.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'heading': heading,
      'speed': speed,
      'has_timestamp_overlay': hasOverlay ? 1 : 0,
    };
  }
}
