import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/gnss_status_data.dart';
import '../models/gnss_constellation.dart';
import '../services/gnss_service.dart';

final gnssStatusProvider = StreamProvider.autoDispose<GnssStatusData>((ref) {
  return GnssService.gnssStatusStream;
});

final gnssConstellationFilterProvider = StateProvider<GnssConstellation?>((ref) => null);
