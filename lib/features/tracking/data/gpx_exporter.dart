import 'dart:io';
import 'package:path/path.dart' as p;
import '../../../core/services/storage_service.dart';
import '../domain/models/track.dart';
import '../domain/services/track_segmenter.dart';

class GPXExporter {
  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static Future<File> export(Track track, List<TrackPoint> points, {List<TrackEvent> events = const []}) async {
    final buffer = StringBuffer();
    
    // Header
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln('<gpx version="1.1" creator="DigiMapper" xmlns="http://www.topografix.com/GPX/1/1">');
    
    // Metadata
    buffer.writeln('  <metadata>');
    buffer.writeln('    <name>${track.name}</name>');
    buffer.writeln('    <time>${track.startTime.toIso8601String()}</time>');
    buffer.writeln('  </metadata>');
    
    // One <trkseg> per continuous part: the track is split at every Jeda
    // and where GPS was lost, so viewers show a break, not a straight line.
    final split = TrackSegmenter.split(
      points.where((p) => p.isValidCoordinate && !p.isOutlier && !p.isHeartbeat).toList(),
      events: events,
    );

    // Jeda / Lanjut as waypoints (GPX 1.1 puts <wpt> before <trk>).
    var n = 0;
    for (final g in split.pauses) {
      n++;
      final start = g.pause?.start ?? g.from.timestamp;
      final end = g.pause?.end ?? g.to.timestamp;
      buffer.writeln('  <wpt lat="${g.from.latitude}" lon="${g.from.longitude}">'
          '<time>${start.toIso8601String()}</time><name>Jeda $n</name>'
          '<desc>Jeda ${_hm(start)} - ${_hm(end)} (${end.difference(start).inMinutes} mnt)</desc><type>Jeda</type></wpt>');
      buffer.writeln('  <wpt lat="${g.to.latitude}" lon="${g.to.longitude}">'
          '<time>${end.toIso8601String()}</time><name>Lanjut $n</name><type>Lanjut</type></wpt>');
    }

    // Track
    buffer.writeln('  <trk>');
    buffer.writeln('    <name>${track.name}</name>');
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
    // Shared storage (Download/DigiMapper) only accepts FAT-safe names: the
    // ':' in "Jejak 12 Nov 10:14" made the write fail silently.
    final safeName = track.name.replaceAll(RegExp(r'[^\w\-]+'), '_');
    final fileName = '${safeName}_${DateTime.now().millisecondsSinceEpoch}.gpx';
    final file = File(p.join(exportDir, fileName));
    
    await file.writeAsString(buffer.toString());
    return file;
  }
}
