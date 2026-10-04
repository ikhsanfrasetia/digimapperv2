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

    // Verify top section headers and items in natural top-to-bottom scroll order
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('AKUN & LISENSI DIGIMAPPER'), findsOneWidget);
    expect(find.text('Akun Pengguna'), findsOneWidget);
    expect(find.text('Perangkat'), findsOneWidget);
    expect(find.text('Perangkat Android'), findsOneWidget);
    expect(find.textContaining('dev_'), findsNothing);

    await tester.scrollUntilVisible(find.text('PELACAKAN & AKURASI GNSS'), 50);
    expect(find.text('PELACAKAN & AKURASI GNSS'), findsOneWidget);
    expect(find.text('Batas Akurasi Minimum'), findsOneWidget);
    expect(find.text('Filter Jarak Pergerakan'), findsOneWidget);
    expect(find.text('Toleransi Deviasi Jalur'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('PETA & PENYIMPANAN'), 50);
    expect(find.text('PETA & PENYIMPANAN'), findsOneWidget);
    expect(find.text('Hapus Cache Tile Peta'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('TENTANG APLIKASI'), 50);
    expect(find.text('TENTANG APLIKASI'), findsOneWidget);
    expect(find.text('DigiMapper'), findsOneWidget);
    expect(find.text('Versi Aplikasi'), findsOneWidget);
    expect(find.text('Pengembang'), findsOneWidget);
  });
}
