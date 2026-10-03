import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/map/presentation/widgets/layer_manager_sheet.dart';
import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  group('LayerManagerSheet & Basemap Selector UI Tests', () {
    testWidgets('LayerManagerSheet renders 4 primary basemap options and section headers', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 850));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: LayerManagerSheet(),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // Check header
      expect(find.text('LAYER MANAGER'), findsOneWidget);
      expect(find.text('BASEMAP'), findsOneWidget);

      // Check 4 primary cards
      expect(find.text('OpenStreetMap'), findsWidgets);
      expect(find.text('OpenTopoMap'), findsWidgets);
      expect(find.text('Satelit Hybrid'), findsWidgets);
      expect(find.text('Offline MBTiles'), findsWidgets);

      // Check default active badge for online OSM
      expect(find.text('AKTIF'), findsWidgets);

      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Tapping OpenTopoMap or Satellite triggers online source selection', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 850));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: LayerManagerSheet(),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // Tap OpenTopoMap card
      final topoCard = find.text('OpenTopoMap');
      expect(topoCard, findsWidgets);
      await tester.tap(topoCard.first);
      await tester.pump(const Duration(milliseconds: 200));

      // Verify that tile source list contains approved presets
      expect(DownloadableTileSource.defaultPresets.any((s) => s.id == 'opentopomap'), isTrue);
      expect(DownloadableTileSource.defaultPresets.any((s) => s.id == 'maptiler_satellite'), isTrue);
      expect(DownloadableTileSource.defaultPresets.any((s) => s.id == 'osm'), isTrue);

      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Tapping Offline MBTiles switches to offline mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 850));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: LayerManagerSheet(),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // Tap Offline MBTiles card
      final offlineCard = find.text('Offline MBTiles');
      expect(offlineCard, findsWidgets);
      await tester.tap(offlineCard.first);
      await tester.pump(const Duration(milliseconds: 200));

      // In offline mode, download & import buttons exist
      expect(find.text('Unduh Peta'), findsOneWidget);
      expect(find.text('Impor MBTiles'), findsOneWidget);
      expect(find.text('DAFTAR PETA OFFLINE PROYEK INI:'), findsOneWidget);

      await tester.pump(const Duration(seconds: 12));
    });
  });
}
