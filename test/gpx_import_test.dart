import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/services/vector_import_service.dart';

void main() {
  test('GPX 1.1 imports waypoint, route, and track segments separately', () {
    const gpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="DigiMapper" xmlns="http://www.topografix.com/GPX/1/1">
  <wpt lat="3.50" lon="98.60"><name>Base</name></wpt>
  <rte><name>Route A</name><rtept lat="3.51" lon="98.61"/><rtept lat="3.52" lon="98.62"/></rte>
  <trk><name>Survey</name>
    <trkseg><trkpt lat="3.53" lon="98.63"><ele>12</ele><time>2026-11-05T00:00:00Z</time></trkpt><trkpt lat="3.54" lon="98.64"/></trkseg>
    <trkseg><trkpt lat="3.60" lon="98.70"/><trkpt lat="3.61" lon="98.71"/></trkseg>
  </trk>
</gpx>''';

    final features = VectorImportService.parseGpxContent(gpx);
    expect(features.markers, hasLength(1));
    expect(features.polylines, hasLength(3));
    expect(features.polylines[1].points.last.latitude, 3.54);
    expect(features.polylines[2].points.first.latitude, 3.60);
    final bounds = ImportedMapLayer.computeBoundsFromFeatures(features)!;
    expect(bounds.southWest.latitude, 3.50);
    expect(bounds.northEast.longitude, 98.71);
  });

  test('GPX 1.0 prefixed XML skips invalid positions without bridging tracks', () {
    const gpx = '''<g:gpx xmlns:g="http://www.topografix.com/GPX/1/0" version="1.0">
      <g:wpt lat="-6.1" lon="106.8"><g:name>Pos</g:name></g:wpt>
      <g:wpt lat="95" lon="106.8"/>
      <g:trk><g:trkseg>
        <g:trkpt lat="-6.1" lon="106.8"/><g:trkpt lat="-6.2" lon="106.9"/>
        <g:trkpt lat="NaN" lon="106.9"/>
        <g:trkpt lat="-6.3" lon="107.0"/><g:trkpt lat="-6.4" lon="107.1"/>
      </g:trkseg></g:trk>
    </g:gpx>''';

    final features = VectorImportService.parseGpxContent(gpx);
    expect(features.markers, hasLength(1));
    expect(features.polylines, hasLength(2));
    expect(features.polylines.first.points.last.latitude, -6.2);
    expect(features.polylines.last.points.first.latitude, -6.3);
  });

  test('GPX rejects wrong root and files without valid geometry', () {
    expect(
      () => VectorImportService.parseGpxContent('<kml/>'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => VectorImportService.parseGpxContent('<gpx><wpt lat="91" lon="98"/></gpx>'),
      throwsA(isA<FormatException>()),
    );
  });
}
