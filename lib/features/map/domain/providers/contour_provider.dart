import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/contour_engine.dart';

enum ContourStatus { idle, loading, ready, error }

/// What the contour layer currently has to show, and for which area.
class ContourState {
  final ContourStatus status;

  /// Lines of the last successful build. Kept while a newer build is loading
  /// or has failed, so the map does not go blank.
  final ContourResult? result;
  final double interval;

  /// Area [result] was built for.
  final ContourArea? area;
  final String? progressLabel;

  /// Share of the elevation grid fetched so far (0..1) while loading.
  final double? progress;

  /// User-facing notice of the last build (error, or "no lines").
  final String? message;

  /// Changes with every notice, so the same text can be announced twice.
  final int messageSerial;

  const ContourState({
    this.status = ContourStatus.idle,
    this.result,
    this.interval = 2.5,
    this.area,
    this.progressLabel,
    this.progress,
    this.message,
    this.messageSerial = 0,
  });

  bool get isLoading => status == ContourStatus.loading;

  bool get hasLines => result != null && !result!.isEmpty;

  /// True when [lat], [lng] lies inside the area the lines were built for.
  bool covers(double lat, double lng) => area?.contains(lat, lng) ?? false;
}

/// Builds contour lines for the visible map area on request.
///
/// Nothing is fetched on its own while the map is panned: every build is an
/// explicit request, because each uncached area costs API requests.
class ContourNotifier extends StateNotifier<ContourState> {
  ContourNotifier() : super(const ContourState());

  /// Builds contours for the map view given by its corner coordinates.
  /// A request made while another build is running is ignored.
  Future<void> buildForView({
    required double south,
    required double north,
    required double west,
    required double east,
  }) async {
    if (state.isLoading) return;

    final area = ContourArea.snapped(
      south: south,
      north: north,
      west: west,
      east: east,
    );
    if (area.isDegenerate) return;
    if (area.isTooLarge) {
      _notify(
        ContourStatus.error,
        'Area terlalu luas untuk kontur. Perbesar peta '
        '(maksimal ${(ContourArea.maxSpanMeters / 1000).round()} km per sisi).',
      );
      return;
    }

    state = ContourState(
      status: ContourStatus.loading,
      result: state.result,
      interval: state.interval,
      area: state.area,
      progressLabel: 'Menyiapkan data elevasi',
      messageSerial: state.messageSerial,
    );

    try {
      final rows = area.gridRows;
      final cols = area.gridCols;
      // Fetch slightly beyond the area so the traced margin has elevation.
      final fetched = area.padded(0.03, minimumDegrees: 0.0001);
      final grid = await ElevationGrid.fromOpenTopoData(
        minLat: fetched.minLat,
        maxLat: fetched.maxLat,
        minLng: fetched.minLng,
        maxLng: fetched.maxLng,
        rows: rows,
        cols: cols,
        onProgress: (done, total) {
          if (!mounted) return;
          state = ContourState(
            status: ContourStatus.loading,
            result: state.result,
            interval: state.interval,
            area: state.area,
            progressLabel: 'Ambil elevasi $done/$total',
            progress: total > 0 ? done / total : null,
            messageSerial: state.messageSerial,
          );
        },
      );

      final elevations = grid.values.where((value) => value.isFinite).toList();
      if (elevations.isEmpty) {
        throw const FormatException('OpenTopoData tidak mengembalikan elevasi');
      }
      var lowest = elevations.first;
      var highest = elevations.first;
      for (final value in elevations) {
        if (value < lowest) lowest = value;
        if (value > highest) highest = value;
      }
      final interval = ContourBuilder.intervalForRange(highest - lowest);

      final result = await ContourBuilder.build(
        grid: grid,
        area: area,
        interval: interval,
        cacheKey: 'view-opentopodata-v1-$rows-$cols-${area.cacheKey}',
      );
      if (!mounted) return;

      state = ContourState(
        status: ContourStatus.ready,
        result: result,
        interval: interval,
        area: area,
        message: result.isEmpty
            ? 'Data elevasi tidak menghasilkan garis kontur di area ini'
            : null,
        messageSerial:
            result.isEmpty ? state.messageSerial + 1 : state.messageSerial,
      );
    } catch (error) {
      debugPrint('[CONTOUR] build failed: $error');
      if (!mounted) return;
      _notify(ContourStatus.error, _describe(error));
    }
  }

  void _notify(ContourStatus status, String message) {
    state = ContourState(
      status: status,
      result: state.result,
      interval: state.interval,
      area: state.area,
      message: message,
      messageSerial: state.messageSerial + 1,
    );
  }

  String _describe(Object error) {
    if (error is ElevationApiException) {
      if (error.isRateLimited) {
        return 'Batas permintaan OpenTopoData tercapai. Coba lagi nanti.';
      }
      return 'Server elevasi sedang bermasalah (HTTP ${error.statusCode ?? '-'}). Coba lagi nanti.';
    }
    if (error is SocketException ||
        error is HandshakeException ||
        error is TimeoutException ||
        error is HttpException) {
      return 'Kontur area ini belum tersimpan di perangkat. '
          'Hubungkan internet untuk mengambilnya pertama kali.';
    }
    return 'Data kontur tidak tersedia untuk area ini';
  }
}

final contourProvider =
    StateNotifierProvider<ContourNotifier, ContourState>(
  (ref) => ContourNotifier(),
);
