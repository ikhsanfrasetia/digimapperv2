import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/features/settings/presentation/screens/settings_screen.dart';

void main() {
  testWidgets('SettingsScreen displays headers and settings items', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SettingsScreen())),
    );

    // Verify section headers
    expect(find.text('SENSUS POHON (AI TREE MAPPING)'), findsOneWidget);
    expect(find.text('PELACAKAN & AKURASI GNSS'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('PETA & PENYIMPANAN'), 100);
    expect(find.text('PETA & PENYIMPANAN'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('TENTANG APLIKASI'), 100);
    expect(find.text('TENTANG APLIKASI'), findsOneWidget);

    // Verify some detail texts
    await tester.scrollUntilVisible(
      find.text('Batas Akurasi Minimum (Threshold)'),
      100,
    );
    expect(find.text('Batas Akurasi Minimum (Threshold)'), findsOneWidget);
    expect(
      find.text('Filter Jarak Pergerakan (Distance Filter)'),
      findsOneWidget,
    );
    expect(find.text('Toleransi Deviasi Jalur'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Hapus Cache Tile Peta'), 100);
    expect(find.text('Hapus Cache Tile Peta'), findsOneWidget);
    expect(find.text('Versi Aplikasi'), findsOneWidget);
    expect(find.text('Pengembang'), findsOneWidget);
  });
}
