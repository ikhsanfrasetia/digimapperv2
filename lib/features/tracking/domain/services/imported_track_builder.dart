import 'dart:io';

import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';

import '../../../map/domain/models/imported_map_layer.dart';
import '../models/track.dart';

/// Turns an imported layer (GPX, or any layer with a line) into a [Track] so
/// it can be shown exactly like a recorded track: orange line, arrows,
/// start/finish, the track buttons and the detail sheet.
///
/// GPX keeps time, elevation and speed when the file has them, so the detail
/// sheet can show duration, speed and the elevation profile. For files
/// without that data the sheet shows only what is available.
class ImportedTrackBuilder {
  /// Whether [layer] can be opened as a track.
  static bool canOpen(ImportedMapLayer layer) =>
      layer.isVector && !layer.hasMissingFile && layer.features.polylines.any((p) => p.points.length >= 2);

  static Future<Track?> fromLayer(ImportedMapLayer layer) async {
    if (!canOpen(layer)) return null;
    final fallbackTime = layer.createdAt;

    if (layer.fileType.toLowerCase() == 'gpx') {
      try {
        final file = File(layer.filePath);
        if (file.existsSync()) {
          final track = _fromGpx(await file.readAsString(), layer, fallbackTime);
          if (track != null) return track;
        }
      } catch (_) {
        // Fall back to the geometry already on the map.
      }
    }

    // Other formats: take the longest line of the layer (joining unrelated
    // lines would draw fake connections).
    final line = layer.features.polylines
        .where((p) => p.points.length >= 2)
        .reduce((a, b) => b.points.length > a.points.length ? b : a);
    final points = [
      for (final p in line.points)
        TrackPoint(latitude: p.latitude, longitude: p.longitude, timestamp: fallbackTime),
    ];
    return Track(
      name: layer.name,
      startTime: fallbackTime,
      points: points,
      isImported: true,
      sourceLayerId: layer.id,
    );
  }

  static Track? _fromGpx(String content, ImportedMapLayer layer, DateTime fallbackTime) {
    final root = XmlDocument.parse(content).rootElement;
    Iterable<XmlElement> children(XmlElement e, String name) =>
        e.children.whereType<XmlElement>().where((c) => c.name.local == name);
    String? text(XmlElement e, String name) {
      final v = children(e, name).firstOrNull?.innerText.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final raw = <XmlElement>[];
    String? trackName;
    for (final trk in children(root, 'trk')) {
      trackName ??= text(trk, 'name');
      for (final seg in children(trk, 'trkseg')) {
        raw.addAll(children(seg, 'trkpt'));
      }
    }
    if (raw.isEmpty) {
      for (final rte in children(root, 'rte')) {
        trackName ??= text(rte, 'name');
        raw.addAll(children(rte, 'rtept'));
      }
    }

    final points = <TrackPoint>[];
    for (final e in raw) {
      final lat = double.tryParse(e.getAttribute('lat') ?? '');
      final lon = double.tryParse(e.getAttribute('lon') ?? '');
      if (lat == null || lon == null || !lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
        continue;
      }
      final ele = double.tryParse(text(e, 'ele') ?? '');
      final time = DateTime.tryParse(text(e, 'time') ?? '')?.toLocal();
      // Speed can be a direct child (GPX 1.0) or inside <extensions>.
      double? speed;
      for (final d in e.descendants.whereType<XmlElement>()) {
        if (d.name.local == 'speed') {
          speed = double.tryParse(d.innerText.trim());
          break;
        }
      }
      points.add(TrackPoint(
        latitude: lat,
        longitude: lon,
        altitude: ele,
        speed: speed,
        timestamp: time ?? fallbackTime,
      ));
    }
    if (points.length < 2) return null;

    // Jeda / Lanjut written by DigiMapper's own GPX export (<wpt><type>).
    final events = <TrackEvent>[];
    for (final w in children(root, 'wpt')) {
      final type = text(w, 'type')?.toLowerCase();
      final time = DateTime.tryParse(text(w, 'time') ?? '')?.toLocal();
      if (time == null) continue;
      if (type == 'jeda') {
        events.add(TrackEvent(trackId: 0, type: TrackEventType.pause, timestamp: time));
      } else if (type == 'lanjut') {
        events.add(TrackEvent(trackId: 0, type: TrackEventType.resume, timestamp: time));
      }
    }

    final hasTime = points.first.timestamp != points.last.timestamp;
    return Track(
      name: trackName ?? layer.name,
      startTime: points.first.timestamp,
      endTime: hasTime ? points.last.timestamp : null,
      duration: hasTime ? points.last.timestamp.difference(points.first.timestamp) : Duration.zero,
      points: points,
      isImported: true,
      sourceLayerId: layer.id,
      events: events,
    );
  }

  /// Plain polyline of a track, used for drawing imported tracks without the
  /// live-GPS cleaning (imported files have no accuracy data and often no time).
  static List<LatLng> rawLine(Track track) => [
        for (final p in track.points)
          if (p.isValidCoordinate) LatLng(p.latitude, p.longitude),
      ];
}
