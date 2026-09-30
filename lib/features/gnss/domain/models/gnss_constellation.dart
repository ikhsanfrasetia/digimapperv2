import 'package:flutter/material.dart';

enum GnssConstellation {
  gps,
  sbas,
  glonass,
  qzss,
  beidou,
  galileo,
  navic,
  unknown;

  String get displayName {
    switch (this) {
      case GnssConstellation.gps:
        return 'GPS';
      case GnssConstellation.sbas:
        return 'SBAS';
      case GnssConstellation.glonass:
        return 'GLONASS';
      case GnssConstellation.qzss:
        return 'QZSS';
      case GnssConstellation.beidou:
        return 'BeiDou';
      case GnssConstellation.galileo:
        return 'Galileo';
      case GnssConstellation.navic:
        return 'NavIC';
      case GnssConstellation.unknown:
        return 'Unknown';
    }
  }

  String get prefixLetter {
    switch (this) {
      case GnssConstellation.gps:
        return 'G';
      case GnssConstellation.sbas:
        return 'S';
      case GnssConstellation.glonass:
        return 'R';
      case GnssConstellation.qzss:
        return 'J';
      case GnssConstellation.beidou:
        return 'C';
      case GnssConstellation.galileo:
        return 'E';
      case GnssConstellation.navic:
        return 'I';
      case GnssConstellation.unknown:
        return 'U';
    }
  }

  Color get color {
    switch (this) {
      case GnssConstellation.gps:
        return const Color(0xFF4CAF50); // Green
      case GnssConstellation.galileo:
        return const Color(0xFF00BCD4); // Cyan
      case GnssConstellation.beidou:
        return const Color(0xFF2196F3); // Blue
      case GnssConstellation.glonass:
        return const Color(0xFFE91E63); // Pink / Red
      case GnssConstellation.qzss:
        return const Color(0xFF9C27B0); // Purple
      case GnssConstellation.sbas:
        return const Color(0xFFFF9800); // Orange
      case GnssConstellation.navic:
        return const Color(0xFFFFC107); // Amber
      case GnssConstellation.unknown:
        return const Color(0xFF9E9E9E); // Grey
    }
  }

  static GnssConstellation fromAndroidType(int type) {
    switch (type) {
      case 1:
        return GnssConstellation.gps;
      case 2:
        return GnssConstellation.sbas;
      case 3:
        return GnssConstellation.glonass;
      case 4:
        return GnssConstellation.qzss;
      case 5:
        return GnssConstellation.beidou;
      case 6:
        return GnssConstellation.galileo;
      case 7:
        return GnssConstellation.navic;
      default:
        return GnssConstellation.unknown;
    }
  }
}
