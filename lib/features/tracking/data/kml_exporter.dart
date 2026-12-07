import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import '../../../core/services/storage_service.dart';
import '../domain/models/track.dart';
import '../domain/services/track_segmenter.dart';

class KMLExporter {
  static Future<File> export(Track track, List<TrackPoint> points, {bool isKmz = false, List<TrackEvent> events = const []}) async {
    final buffer = StringBuffer();
    
    // Header
    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buffer.writeln('<kml xmlns="http://www.opengis.net/kml/2.2">');
    buffer.writeln('  <Document>');
    buffer.writeln('    <name>${track.name}</name>');
    buffer.writeln('    <description>Recorded with DigiMapper</description>');
    
    // Style for the line
    buffer.writeln('    <Style id="trackStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>ff00ff00</color>'); // Green
    buffer.writeln('        <width>4</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('    </Style>');
    buffer.writeln('    <Style id="pauseStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>cc0b9ef5</color>'); // amber
    buffer.writeln('        <width>2</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('      <IconStyle><color>ff0b9ef5</color></IconStyle>');
    buffer.writeln('    </Style>');
    buffer.writeln('    <Style id="gapStyle">');
    buffer.writeln('      <LineStyle>');
    buffer.writeln('        <color>99b8a394</color>'); // translucent grey
    buffer.writeln('        <width>2</width>');
    buffer.writeln('      </LineStyle>');
    buffer.writeln('    </Style>');

    final split = TrackSegmenter.split(
      points.where((p) => p.isValidCoordinate && !p.isOutlier && !p.isHeartbeat).toList(),
      events: events,
    );
    final parts = split.segments.where((s) => s.length >= 2).toList();

    // Placemark (one LineString per continuous part)
    buffer.writeln('    <Placemark>');
    buffer.writeln('      <name>${track.name}</name>');
    buffer.writeln('      <styleUrl>#trackStyle</styleUrl>');
    buffer.writeln('      <MultiGeometry>');
    for (final part in parts) {
      buffer.writeln('      <LineString>');
      buffer.writeln('        <extrude>1</extrude>');
      buffer.writeln('        <tessellate>1</tessellate>');
      buffer.writeln('        <altitudeMode>absolute</altitudeMode>');
      buffer.writeln('        <coordinates>');
      for (final point in part) {
        buffer.write('          ${point.longitude},${point.latitude},${point.altitude ?? 0}\n');
      }
      buffer.writeln('        </coordinates>');
      buffer.writeln('      </LineString>');
    }
    buffer.writeln('      </MultiGeometry>');
    buffer.writeln('    </Placemark>');

    // Jeda / Lanjut: amber line between them plus a point for each.
    var n = 0;
    for (final g in split.pauses) {
      n++;
      final start = g.pause?.start ?? g.from.timestamp;
      final end = g.pause?.end ?? g.to.timestamp;
      final label = 'Jeda $n: ${start.toIso8601String()} – ${end.toIso8601String()} (${end.difference(start).inMinutes} mnt)';
      buffer.writeln('    <Placemark><name>Jeda $n</name><description>$label</description><styleUrl>#pauseStyle</styleUrl>');
      buffer.writeln('      <TimeStamp><when>${start.toIso8601String()}</when></TimeStamp>');
      buffer.writeln('      <Point><coordinates>${g.from.longitude},${g.from.latitude},0</coordinates></Point></Placemark>');
      buffer.writeln('    <Placemark><name>Lanjut $n</name><styleUrl>#pauseStyle</styleUrl>');
      buffer.writeln('      <TimeStamp><when>${end.toIso8601String()}</when></TimeStamp>');
      buffer.writeln('      <Point><coordinates>${g.to.longitude},${g.to.latitude},0</coordinates></Point></Placemark>');
      buffer.writeln('    <Placemark><name>Jeda $n</name><description>$label</description><styleUrl>#pauseStyle</styleUrl>');
      buffer.writeln('      <LineString><tessellate>1</tessellate><coordinates>');
      buffer.writeln('        ${g.from.longitude},${g.from.latitude},0 ${g.to.longitude},${g.to.latitude},0');
      buffer.writeln('      </coordinates></LineString></Placemark>');
    }

    // Where GPS was lost: a grey "Sinyal GPS hilang" line per gap.
    for (final gap in split.signalGaps) {
      buffer.writeln('    <Placemark>');
      buffer.writeln('      <name>Sinyal GPS hilang</name>');
      buffer.writeln('      <description>${gap.from.timestamp.toIso8601String()} – ${gap.to.timestamp.toIso8601String()} '
          '(${gap.duration.inSeconds} detik, ${gap.distanceMeters.round()} m)</description>');
      buffer.writeln('      <styleUrl>#gapStyle</styleUrl>');
      buffer.writeln('      <LineString><tessellate>1</tessellate><coordinates>');
      buffer.writeln('        ${gap.from.longitude},${gap.from.latitude},0 ${gap.to.longitude},${gap.to.latitude},0');
      buffer.writeln('      </coordinates></LineString>');
      buffer.writeln('    </Placemark>');
    }
    
    buffer.writeln('  </Document>');
    buffer.writeln('</kml>');
    
    final kmlContent = buffer.toString();
    final exportDir = await StorageService.getExportsDirectory();
    // Shared storage (Download/DigiMapper) only accepts FAT-safe names
    // (no ':' etc.), otherwise writing the file fails.
    final baseName = track.name.replaceAll(RegExp(r'[^\w\-]+'), '_');
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    if (isKmz) {
      final archive = Archive();
      final kmlBytes = utf8.encode(kmlContent);
      archive.addFile(ArchiveFile('doc.kml', kmlBytes.length, kmlBytes));
      
      final zipBytes = ZipEncoder().encode(archive);
      if (zipBytes == null) throw Exception('Failed to encode KMZ');
      
      final fileName = '${baseName}_$timestamp.kmz';
      final file = File(p.join(exportDir, fileName));
      await file.writeAsBytes(zipBytes);
      return file;
    } else {
      final fileName = '${baseName}_$timestamp.kml';
      final file = File(p.join(exportDir, fileName));
      await file.writeAsString(kmlContent);
      return file;
    }
  }
}
