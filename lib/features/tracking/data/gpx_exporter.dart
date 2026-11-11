import 'dart:io';
import 'package:path/path.dart' as p;
import '../../../core/services/storage_service.dart';
import '../domain/models/track.dart';
import '../domain/services/track_segmenter.dart';

class GPXExporter {
  static Future<File> export(Track track, List<TrackPoint> points) async {
    final buffer = StringBuffer();
    
    // Header
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln('<gpx version="1.1" creator="DigiMapper" xmlns="http://www.topografix.com/GPX/1/1">');
    
    // Metadata
    buffer.writeln('  <metadata>');
    buffer.writeln('    <name>${track.name}</name>');
    buffer.writeln('    <time>${track.startTime.toIso8601String()}</time>');
    buffer.writeln('  </metadata>');
    
    // Track
    buffer.writeln('  <trk>');
    buffer.writeln('    <name>${track.name}</name>');
    // One <trkseg> per continuous part: where GPS was lost the track is
    // split, so viewers show a break instead of a fake straight line.
    final split = TrackSegmenter.split(
      points.where((p) => p.isValidCoordinate && !p.isOutlier).toList(),
    );
    for (final segment in split.segments) {
      buffer.writeln('    <trkseg>');
      for (final point in segment) {
        buffer.write('      <trkpt lat="${point.latitude}" lon="${point.longitude}">');
        if (point.altitude != null) {
          buffer.write('<ele>${point.altitude}</ele>');
        }
        buffer.write('<time>${point.timestamp.toIso8601String()}</time>');
        buffer.writeln('</trkpt>');
      }
      buffer.writeln('    </trkseg>');
    }
    buffer.writeln('  </trk>');
    buffer.writeln('</gpx>');
    
    // Save to file
    final exportDir = await StorageService.getExportsDirectory();
    final fileName = '${track.name.replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}.gpx';
    final file = File(p.join(exportDir, fileName));
    
    await file.writeAsString(buffer.toString());
    return file;
  }
}
