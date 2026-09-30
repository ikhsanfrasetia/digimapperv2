import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/map/domain/services/vector_import_service.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('VectorImportService KML Parsing', () {
    test('should extract markers and polylines from KML string', () {
      const kmlContent = '''
<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Point A</name>
      <Point>
        <coordinates>106.8272,-6.1754,0</coordinates>
      </Point>
    </Placemark>
    <Placemark>
      <name>Line B</name>
      <LineString>
        <coordinates>
          106.8272,-6.1754,0
          106.8282,-6.1764,0
        </coordinates>
      </LineString>
    </Placemark>
  </Document>
</kml>
''';
      
      final result = VectorImportService.parseKmlContent(kmlContent);
      
      expect(result.markers.length, 1);
      expect(result.markers.first.point, const LatLng(-6.1754, 106.8272));
      
      expect(result.polylines.length, 1);
      expect(result.polylines.first.points.length, 2);
      expect(result.polylines.first.points[0], const LatLng(-6.1754, 106.8272));
      expect(result.polylines.first.points[1], const LatLng(-6.1764, 106.8282));
    });
  });
}
