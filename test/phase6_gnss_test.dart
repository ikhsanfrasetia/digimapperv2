import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/gnss/domain/models/gnss_constellation.dart';
import 'package:geotrack/features/gnss/domain/models/satellite_info.dart';
import 'package:geotrack/features/gnss/domain/models/gnss_status_data.dart';

void main() {
  group('PHASE 6 — GNSS Constellation & Model Mapping', () {
    test('Test A: Android Constellation Type to Enum Mapping', () {
      expect(GnssConstellation.fromAndroidType(1), GnssConstellation.gps);
      expect(GnssConstellation.fromAndroidType(2), GnssConstellation.sbas);
      expect(GnssConstellation.fromAndroidType(3), GnssConstellation.glonass);
      expect(GnssConstellation.fromAndroidType(4), GnssConstellation.qzss);
      expect(GnssConstellation.fromAndroidType(5), GnssConstellation.beidou);
      expect(GnssConstellation.fromAndroidType(6), GnssConstellation.galileo);
      expect(GnssConstellation.fromAndroidType(7), GnssConstellation.navic);
      expect(GnssConstellation.fromAndroidType(99), GnssConstellation.unknown);
    });

    test('Test B: Constellation Display Names and Prefix Letters', () {
      expect(GnssConstellation.gps.displayName, 'GPS');
      expect(GnssConstellation.gps.prefixLetter, 'G');

      expect(GnssConstellation.galileo.displayName, 'Galileo');
      expect(GnssConstellation.galileo.prefixLetter, 'E');

      expect(GnssConstellation.beidou.displayName, 'BeiDou');
      expect(GnssConstellation.beidou.prefixLetter, 'C');

      expect(GnssConstellation.glonass.displayName, 'GLONASS');
      expect(GnssConstellation.glonass.prefixLetter, 'R');

      expect(GnssConstellation.qzss.displayName, 'QZSS');
      expect(GnssConstellation.qzss.prefixLetter, 'J');

      expect(GnssConstellation.sbas.displayName, 'SBAS');
      expect(GnssConstellation.sbas.prefixLetter, 'S');

      expect(GnssConstellation.navic.displayName, 'NavIC');
      expect(GnssConstellation.navic.prefixLetter, 'I');
    });

    test('Test C: Satellite Display Codes (G12, E05, C08, R23)', () {
      const satG12 = SatelliteInfo(
        svid: 12,
        constellation: GnssConstellation.gps,
        elevation: 45.0,
        azimuth: 120.0,
        cn0DbHz: 35.0,
        usedInFix: true,
      );
      expect(satG12.displayCode, 'G12');

      const satE05 = SatelliteInfo(
        svid: 5,
        constellation: GnssConstellation.galileo,
        elevation: 60.0,
        azimuth: 220.0,
        cn0DbHz: 39.0,
        usedInFix: true,
      );
      expect(satE05.displayCode, 'E05');

      const satC08 = SatelliteInfo(
        svid: 8,
        constellation: GnssConstellation.beidou,
        elevation: 30.0,
        azimuth: 45.0,
        cn0DbHz: 25.0,
        usedInFix: false,
      );
      expect(satC08.displayCode, 'C08');
    });
  });

  group('PHASE 6 — Signal Quality Classification & Carrier Frequency', () {
    test('Test D: Signal Quality Classification by C/N0 (dB-Hz)', () {
      const satExc = SatelliteInfo(
        svid: 1,
        constellation: GnssConstellation.gps,
        elevation: 45,
        azimuth: 90,
        cn0DbHz: 42.0,
        usedInFix: true,
      );
      expect(satExc.signalQuality, SignalQuality.excellent);

      const satGood = SatelliteInfo(
        svid: 2,
        constellation: GnssConstellation.gps,
        elevation: 45,
        azimuth: 90,
        cn0DbHz: 32.0,
        usedInFix: true,
      );
      expect(satGood.signalQuality, SignalQuality.good);

      const satFair = SatelliteInfo(
        svid: 3,
        constellation: GnssConstellation.gps,
        elevation: 45,
        azimuth: 90,
        cn0DbHz: 22.0,
        usedInFix: false,
      );
      expect(satFair.signalQuality, SignalQuality.fair);

      const satPoor = SatelliteInfo(
        svid: 4,
        constellation: GnssConstellation.gps,
        elevation: 45,
        azimuth: 90,
        cn0DbHz: 12.0,
        usedInFix: false,
      );
      expect(satPoor.signalQuality, SignalQuality.poor);
    });

    test('Test E: Carrier Frequency Labeling (L1, L5, E1, E5a)', () {
      const satL1 = SatelliteInfo(
        svid: 1,
        constellation: GnssConstellation.gps,
        elevation: 45,
        azimuth: 90,
        cn0DbHz: 35.0,
        usedInFix: true,
        carrierFrequencyHz: 1575420000.0, // 1575.42 MHz (L1)
      );
      expect(satL1.frequencyLabel, contains('L1'));
      expect(satL1.frequencyLabel, contains('1575.4 MHz'));

      const satL5 = SatelliteInfo(
        svid: 2,
        constellation: GnssConstellation.gps,
        elevation: 50,
        azimuth: 180,
        cn0DbHz: 38.0,
        usedInFix: true,
        carrierFrequencyHz: 1176450000.0, // 1176.45 MHz (L5)
      );
      expect(satL5.frequencyLabel, contains('L5'));
      expect(satL5.frequencyLabel, contains('1176.5 MHz'));

      const satE1 = SatelliteInfo(
        svid: 3,
        constellation: GnssConstellation.galileo,
        elevation: 50,
        azimuth: 180,
        cn0DbHz: 38.0,
        usedInFix: true,
        carrierFrequencyHz: 1575420000.0,
      );
      expect(satE1.frequencyLabel, contains('E1'));

      const satNullFreq = SatelliteInfo(
        svid: 4,
        constellation: GnssConstellation.glonass,
        elevation: 30,
        azimuth: 60,
        cn0DbHz: 28.0,
        usedInFix: true,
        carrierFrequencyHz: null,
      );
      expect(satNullFreq.frequencyLabel, 'N/A');
    });
  });

  group('PHASE 6 — GnssStatusData Parsing & Constellation Breakdown', () {
    test('Test F: Platform Map Serialization and Fix Status Evaluation', () {
      final mockPlatformMap = {
        'timestamp': DateTime(2026, 9, 24, 15, 30).millisecondsSinceEpoch,
        'satellitesVisible': 12,
        'satellitesUsedInFix': 8,
        'averageCn0': 34.5,
        'satellites': [
          {
            'svid': 1,
            'constellationType': 1, // GPS
            'elevation': 45.0,
            'azimuth': 90.0,
            'cn0DbHz': 36.0,
            'usedInFix': true,
            'carrierFrequencyHz': 1575420000.0,
            'hasEphemeris': true,
            'hasAlmanac': true,
          },
          {
            'svid': 5,
            'constellationType': 6, // Galileo
            'elevation': 60.0,
            'azimuth': 180.0,
            'cn0DbHz': 40.0,
            'usedInFix': true,
            'carrierFrequencyHz': 1176450000.0, // E5a (Dual-band signal)
            'hasEphemeris': true,
            'hasAlmanac': true,
          },
          {
            'svid': 8,
            'constellationType': 5, // BeiDou
            'elevation': 20.0,
            'azimuth': 270.0,
            'cn0DbHz': 24.0,
            'usedInFix': false,
            'carrierFrequencyHz': null,
            'hasEphemeris': false,
            'hasAlmanac': false,
          },
        ],
      };

      final data = GnssStatusData.fromPlatformMap(mockPlatformMap, currentAccuracy: 3.2);

      expect(data.satellitesVisible, 12);
      expect(data.satellitesUsedInFix, 8);
      expect(data.averageCn0, 34.5);
      expect(data.fixStatus, GnssFixStatus.fix3D);
      expect(data.accuracy, 3.2);
      expect(data.satellites.length, 3);
      expect(data.hasDualBandSignals, isTrue);
      expect(data.overallQuality, SignalQuality.good);
    });

    test('Test G: Constellation Breakdown (Used / Visible Count)', () {
      final sats = [
        const SatelliteInfo(svid: 1, constellation: GnssConstellation.gps, elevation: 40, azimuth: 60, cn0DbHz: 35, usedInFix: true),
        const SatelliteInfo(svid: 2, constellation: GnssConstellation.gps, elevation: 50, azimuth: 120, cn0DbHz: 32, usedInFix: true),
        const SatelliteInfo(svid: 3, constellation: GnssConstellation.gps, elevation: 15, azimuth: 200, cn0DbHz: 18, usedInFix: false),
        const SatelliteInfo(svid: 5, constellation: GnssConstellation.galileo, elevation: 65, azimuth: 80, cn0DbHz: 38, usedInFix: true),
        const SatelliteInfo(svid: 8, constellation: GnssConstellation.beidou, elevation: 25, azimuth: 300, cn0DbHz: 22, usedInFix: false),
      ];

      final data = GnssStatusData(
        timestamp: DateTime.now(),
        satellitesVisible: 5,
        satellitesUsedInFix: 3,
        averageCn0: 29.0,
        satellites: sats,
        fixStatus: GnssFixStatus.fix2D,
      );

      final breakdown = data.constellationBreakdown;

      expect(breakdown[GnssConstellation.gps]?.visible, 3);
      expect(breakdown[GnssConstellation.gps]?.used, 2);

      expect(breakdown[GnssConstellation.galileo]?.visible, 1);
      expect(breakdown[GnssConstellation.galileo]?.used, 1);

      expect(breakdown[GnssConstellation.beidou]?.visible, 1);
      expect(breakdown[GnssConstellation.beidou]?.used, 0);

      expect(breakdown[GnssConstellation.glonass]?.visible, 0);
      expect(breakdown[GnssConstellation.glonass]?.used, 0);
    });

    test('Test H: Zero Satellites and Empty State Resilience', () {
      final emptyData = GnssStatusData.empty();

      expect(emptyData.satellitesVisible, 0);
      expect(emptyData.satellitesUsedInFix, 0);
      expect(emptyData.averageCn0, 0.0);
      expect(emptyData.satellites, isEmpty);
      expect(emptyData.fixStatus, GnssFixStatus.noFix);
      expect(emptyData.overallQuality, SignalQuality.poor);
      expect(emptyData.hasDualBandSignals, isFalse);

      final breakdown = emptyData.constellationBreakdown;
      for (final count in breakdown.values) {
        expect(count.visible, 0);
        expect(count.used, 0);
      }
    });
  });

  group('PHASE 6 — Polar Projection Math (Sky View Projection)', () {
    test('Test I: Zenith (90° elevation) maps to circle center', () {
      const maxR = 100.0;
      const center = Offset(100.0, 100.0);
      const elevation = 90.0;
      const azimuth = 0.0;

      final elevNorm = (90.0 - elevation.clamp(0.0, 90.0)) / 90.0; // 0.0
      final r = elevNorm * maxR; // 0.0
      final azRad = azimuth * (pi / 180.0);

      final satPos = Offset(
        center.dx + r * sin(azRad),
        center.dy - r * cos(azRad),
      );

      expect(satPos.dx, closeTo(100.0, 0.001));
      expect(satPos.dy, closeTo(100.0, 0.001));
    });

    test('Test J: Horizon (0° elevation) maps to outer circle perimeter', () {
      const maxR = 100.0;
      const center = Offset(100.0, 100.0);

      // North (Azimuth = 0°)
      final satNorth = Offset(
        center.dx + (100.0 * sin(0.0)),
        center.dy - (100.0 * cos(0.0)),
      );
      expect(satNorth.dx, closeTo(100.0, 0.001));
      expect(satNorth.dy, closeTo(0.0, 0.001));

      // East (Azimuth = 90°)
      final satEast = Offset(
        center.dx + (100.0 * sin(90.0 * pi / 180.0)),
        center.dy - (100.0 * cos(90.0 * pi / 180.0)),
      );
      expect(satEast.dx, closeTo(200.0, 0.001));
      expect(satEast.dy, closeTo(100.0, 0.001));

      // South (Azimuth = 180°)
      final satSouth = Offset(
        center.dx + (100.0 * sin(180.0 * pi / 180.0)),
        center.dy - (100.0 * cos(180.0 * pi / 180.0)),
      );
      expect(satSouth.dx, closeTo(100.0, 0.001));
      expect(satSouth.dy, closeTo(200.0, 0.001));

      // West (Azimuth = 270°)
      final satWest = Offset(
        center.dx + (100.0 * sin(270.0 * pi / 180.0)),
        center.dy - (100.0 * cos(270.0 * pi / 180.0)),
      );
      expect(satWest.dx, closeTo(0.0, 0.001));
      expect(satWest.dy, closeTo(100.0, 0.001));
    });
  });
}
