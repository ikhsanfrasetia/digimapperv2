import 'gnss_constellation.dart';
import 'satellite_info.dart';

enum GnssFixStatus {
  noFix,
  searching,
  fix2D,
  fix3D,
  unknown;

  String get label {
    switch (this) {
      case GnssFixStatus.noFix:
        return 'NO FIX';
      case GnssFixStatus.searching:
        return 'SEARCHING';
      case GnssFixStatus.fix2D:
        return '2D FIX';
      case GnssFixStatus.fix3D:
        return '3D FIX';
      case GnssFixStatus.unknown:
        return 'UNKNOWN';
    }
  }
}

class ConstellationCount {
  final int visible;
  final int used;

  const ConstellationCount({required this.visible, required this.used});
}

class GnssStatusData {
  final DateTime timestamp;
  final int satellitesVisible;
  final int satellitesUsedInFix;
  final double averageCn0;
  final List<SatelliteInfo> satellites;
  final double? accuracy;
  final GnssFixStatus fixStatus;

  const GnssStatusData({
    required this.timestamp,
    required this.satellitesVisible,
    required this.satellitesUsedInFix,
    required this.averageCn0,
    required this.satellites,
    this.accuracy,
    this.fixStatus = GnssFixStatus.unknown,
  });

  factory GnssStatusData.empty() {
    return GnssStatusData(
      timestamp: DateTime.now(),
      satellitesVisible: 0,
      satellitesUsedInFix: 0,
      averageCn0: 0.0,
      satellites: const [],
      fixStatus: GnssFixStatus.noFix,
    );
  }

  /// Breakdown of satellites per constellation (Used / Visible)
  Map<GnssConstellation, ConstellationCount> get constellationBreakdown {
    final map = <GnssConstellation, ({int visible, int used})>{};

    for (final c in GnssConstellation.values) {
      if (c == GnssConstellation.unknown) continue;
      map[c] = (visible: 0, used: 0);
    }

    for (final sat in satellites) {
      final current = map[sat.constellation] ?? (visible: 0, used: 0);
      map[sat.constellation] = (
        visible: current.visible + 1,
        used: current.used + (sat.usedInFix ? 1 : 0),
      );
    }

    return map.map(
      (k, v) => MapEntry(k, ConstellationCount(visible: v.visible, used: v.used)),
    );
  }

  /// Calculates aggregate GNSS reception quality summary
  SignalQuality get overallQuality {
    if (satellitesUsedInFix == 0) return SignalQuality.poor;
    if (satellitesUsedInFix >= 14 && averageCn0 >= 33.0) return SignalQuality.excellent;
    if (satellitesUsedInFix >= 8 && averageCn0 >= 26.0) return SignalQuality.good;
    if (satellitesUsedInFix >= 4 && averageCn0 >= 20.0) return SignalQuality.fair;
    return SignalQuality.poor;
  }

  /// Checks if dual-band L1/L5 or E1/E5 signals are detected from receiver
  bool get hasDualBandSignals {
    return satellites.any((s) =>
        s.carrierFrequencyHz != null &&
        s.carrierFrequencyHz! >= 1160000000 &&
        s.carrierFrequencyHz! <= 1210000000);
  }

  /// List of satellite display codes that have usedInFix == true
  List<String> get usedInFixDisplayCodes =>
      satellites.where((s) => s.usedInFix).map((s) => s.displayCode).toList();

  /// SVIDs of satellites that have usedInFix == true
  List<int> get usedInFixSvids =>
      satellites.where((s) => s.usedInFix).map((s) => s.svid).toList();

  /// Formatted raw string for debug telemetry
  String get usedInFixRawString {
    final list = usedInFixDisplayCodes;
    return list.isEmpty ? 'NONE' : list.join(', ');
  }

  bool get isCallbackActive => satellitesVisible > 0 || satellites.isNotEmpty;

  factory GnssStatusData.fromPlatformMap(Map<dynamic, dynamic> map, {double? currentAccuracy}) {
    final rawSats = map['satellites'] as List<dynamic>? ?? [];
    final sats = rawSats
        .map((s) => SatelliteInfo.fromMap(s as Map<dynamic, dynamic>))
        .toList();

    final usedCount = (map['satellitesUsedInFix'] as num?)?.toInt() ?? 0;
    final visibleCount = (map['satellitesVisible'] as num?)?.toInt() ?? sats.length;
    final avgCn0 = (map['averageCn0'] as num?)?.toDouble() ?? 0.0;

    final GnssFixStatus fix;
    if (usedCount >= 4) {
      fix = GnssFixStatus.fix3D;
    } else if (usedCount >= 3) {
      fix = GnssFixStatus.fix2D;
    } else if (visibleCount > 0) {
      fix = GnssFixStatus.searching;
    } else {
      fix = GnssFixStatus.noFix;
    }

    return GnssStatusData(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (map['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      ),
      satellitesVisible: visibleCount,
      satellitesUsedInFix: usedCount,
      averageCn0: avgCn0,
      satellites: sats,
      accuracy: currentAccuracy,
      fixStatus: fix,
    );
  }
}
