import 'gnss_constellation.dart';

enum SignalQuality {
  excellent,
  good,
  fair,
  poor;

  String get label {
    switch (this) {
      case SignalQuality.excellent:
        return 'Excellent';
      case SignalQuality.good:
        return 'Good';
      case SignalQuality.fair:
        return 'Fair';
      case SignalQuality.poor:
        return 'Poor';
    }
  }
}

class SatelliteInfo {
  final int svid;
  final GnssConstellation constellation;
  final double elevation; // 0 to 90 degrees
  final double azimuth; // 0 to 360 degrees
  final double cn0DbHz; // Signal strength in dB-Hz
  final bool usedInFix;
  final double? carrierFrequencyHz;
  final bool hasEphemeris;
  final bool hasAlmanac;

  const SatelliteInfo({
    required this.svid,
    required this.constellation,
    required this.elevation,
    required this.azimuth,
    required this.cn0DbHz,
    required this.usedInFix,
    this.carrierFrequencyHz,
    this.hasEphemeris = false,
    this.hasAlmanac = false,
  });

  /// Formats satellite display code (e.g. G12, E05, C08, R23)
  String get displayCode {
    return '${constellation.prefixLetter}${svid.toString().padLeft(2, '0')}';
  }

  /// Classifies visual signal strength (C/N0)
  SignalQuality get signalQuality {
    if (cn0DbHz >= 38.0) return SignalQuality.excellent;
    if (cn0DbHz >= 28.0) return SignalQuality.good;
    if (cn0DbHz >= 18.0) return SignalQuality.fair;
    return SignalQuality.poor;
  }

  /// Formatted carrier frequency label (e.g. L1, L5, E1, E5a)
  String get frequencyLabel {
    if (carrierFrequencyHz == null) return 'N/A';
    final mhz = carrierFrequencyHz! / 1000000.0;
    if (mhz >= 1550 && mhz <= 1610) {
      if (constellation == GnssConstellation.gps) return 'L1 (${mhz.toStringAsFixed(1)} MHz)';
      if (constellation == GnssConstellation.galileo) return 'E1 (${mhz.toStringAsFixed(1)} MHz)';
      if (constellation == GnssConstellation.glonass) return 'G1 (${mhz.toStringAsFixed(1)} MHz)';
      if (constellation == GnssConstellation.beidou) return 'B1 (${mhz.toStringAsFixed(1)} MHz)';
      return '${mhz.toStringAsFixed(1)} MHz';
    }
    if (mhz >= 1160 && mhz <= 1210) {
      if (constellation == GnssConstellation.gps) return 'L5 (${mhz.toStringAsFixed(1)} MHz)';
      if (constellation == GnssConstellation.galileo) return 'E5a (${mhz.toStringAsFixed(1)} MHz)';
      if (constellation == GnssConstellation.beidou) return 'B2a (${mhz.toStringAsFixed(1)} MHz)';
      return '${mhz.toStringAsFixed(1)} MHz';
    }
    return '${mhz.toStringAsFixed(1)} MHz';
  }

  factory SatelliteInfo.fromMap(Map<dynamic, dynamic> map) {
    final constellationType = map['constellationType'] as int? ?? 0;
    return SatelliteInfo(
      svid: (map['svid'] as num?)?.toInt() ?? 0,
      constellation: GnssConstellation.fromAndroidType(constellationType),
      elevation: (map['elevation'] as num?)?.toDouble() ?? 0.0,
      azimuth: (map['azimuth'] as num?)?.toDouble() ?? 0.0,
      cn0DbHz: (map['cn0DbHz'] as num?)?.toDouble() ?? 0.0,
      usedInFix: map['usedInFix'] == true,
      carrierFrequencyHz: (map['carrierFrequencyHz'] as num?)?.toDouble(),
      hasEphemeris: map['hasEphemeris'] == true,
      hasAlmanac: map['hasAlmanac'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'svid': svid,
      'constellation': constellation.name,
      'elevation': elevation,
      'azimuth': azimuth,
      'cn0DbHz': cn0DbHz,
      'usedInFix': usedInFix,
      'carrierFrequencyHz': carrierFrequencyHz,
      'hasEphemeris': hasEphemeris,
      'hasAlmanac': hasAlmanac,
    };
  }
}
