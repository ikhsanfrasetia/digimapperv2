import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/presentation/providers/tree_mapping_providers.dart';
import 'package:geotrack/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('TreeMappingMiniMapWidget Tests', () {
    testWidgets('1. Mini map renders user position and updates counted tree count', (tester) async {
      final initialTrees = <TreeMappingRecord>[
        TreeMappingRecord(
          id: 1,
          sessionId: 'SESSION-001',
          trackId: 'T-001',
          side: TreeSide.left,
          latitude: 3.5951,
          longitude: 98.6722,
          deviceLatitude: 3.5950,
          deviceLongitude: 98.6720,
          accuracy: 2.1,
          estimatedDistance: 4.2,
          estimatedBearing: 45.0,
          confidence: 0.88,
          detectionClass: 'palm_base',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeProjectIdProvider.overrideWithValue('test-project-1'),
            currentPositionFixProvider.overrideWith((ref) => PositionFix(
                  latitude: 3.5950,
                  longitude: 98.6720,
                  accuracy: 2.5,
                  heading: 90.0,
                  timestamp: DateTime.now(),
                )),
            confirmedTreesListProvider.overrideWith((ref) => initialTrees),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TreeMappingMiniMapWidget(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Mini map renders tree counter badge '1'
      expect(find.text('1'), findsOneWidget);
      expect(find.byType(TreeMappingMiniMapWidget), findsOneWidget);
    });

    testWidgets('2. Mini map remains visible with user marker when GPS accuracy > 5.0m', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeProjectIdProvider.overrideWithValue('test-project-2'),
            currentPositionFixProvider.overrideWith((ref) => PositionFix(
                  latitude: 3.5950,
                  longitude: 98.6720,
                  accuracy: 17.3,
                  heading: 45.0,
                  timestamp: DateTime.now(),
                )),
            confirmedTreesListProvider.overrideWith((ref) => []),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TreeMappingMiniMapWidget(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Shows amber accuracy badge '17m'
      expect(find.text('17m'), findsOneWidget);
      expect(find.byType(TreeMappingMiniMapWidget), findsOneWidget);
    });
  });
}
