import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

// =============================================================================
// CONTOUR ENGINE (TOPOGRAPHY)
//
// Elevation is sampled on a regular grid from OpenTopoData, resampled to a
// finer grid and traced into contour lines with marching squares in an isolate.
// Both the elevation grid and the traced lines are cached on the device, so an
// area that was built once is shown again without any network request.
//
// DigiMapper has no block polygon to bound the request, so the area is the
// visible map view, snapped to a lattice ([ContourArea]) and capped in size.
// The grid never exceeds [ContourArea.maxGridSize] points per side, which keeps
// one build at 36 requests or fewer against the public API limits
// (100 locations per request, 1 request per second, 1000 requests per day).
// =============================================================================

/// The geographic rectangle contours are built for.
class ContourArea {
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;

  const ContourArea({
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
  });

  /// Elevation samples per side sent to the API: at least 20, at most 60.
  static const int minGridSize = 20;
  static const int maxGridSize = 60;

  /// Native spacing of the SRTM 30 m dataset.
  static const double sampleSpacingMeters = 30.0;

  /// Views larger than this on either side are refused: the grid is capped at
  /// [maxGridSize], so a wider view would only spread the same samples thinner.
  static const double maxSpanMeters = 15000.0;

  static const double _metersPerDegreeLat = 111320.0;

  static const List<double> _snapSteps = <double>[
    0.0005,
    0.001,
    0.002,
    0.005,
    0.01,
    0.02,
    0.05,
  ];

  /// Snaps a map view outward to a lattice whose step follows the size of the
  /// view. Small pans and zooms then resolve to the same rectangle, so the
  /// cached elevation grid is reused instead of spending requests again.
  factory ContourArea.snapped({
    required double south,
    required double north,
    required double west,
    required double east,
  }) {
    final latStep = _stepFor((north - south).abs());
    final lngStep = _stepFor((east - west).abs());
    return ContourArea(
      minLat: _round6((math.min(south, north) / latStep).floorToDouble() * latStep),
      maxLat: _round6((math.max(south, north) / latStep).ceilToDouble() * latStep),
      minLng: _round6((math.min(west, east) / lngStep).floorToDouble() * lngStep),
      maxLng: _round6((math.max(west, east) / lngStep).ceilToDouble() * lngStep),
    );
  }

  static double _stepFor(double spanDegrees) {
    var step = _snapSteps.first;
    for (final candidate in _snapSteps) {
      if (candidate <= spanDegrees / 4) step = candidate;
    }
    return step;
  }

  static double _round6(double value) => (value * 1e6).roundToDouble() / 1e6;

  double get heightMeters => (maxLat - minLat).abs() * _metersPerDegreeLat;

  double get widthMeters {
    final centerLatRad = ((minLat + maxLat) / 2) * math.pi / 180;
    return (maxLng - minLng).abs() *
        _metersPerDegreeLat *
        math.cos(centerLatRad).abs();
  }

  bool get isTooLarge =>
      heightMeters > maxSpanMeters || widthMeters > maxSpanMeters;

  bool get isDegenerate => maxLat <= minLat || maxLng <= minLng;

  int get gridRows => (heightMeters / sampleSpacingMeters)
      .ceil()
      .clamp(minGridSize, maxGridSize)
      .toInt();

  int get gridCols => (widthMeters / sampleSpacingMeters)
      .ceil()
      .clamp(minGridSize, maxGridSize)
      .toInt();

  /// Number of API requests a first (uncached) build of this area needs.
  int get requestCount => ((gridRows * gridCols) / 100).ceil();

  /// The same rectangle grown by [fraction] of its size on every side.
  ContourArea padded(double fraction, {double minimumDegrees = 0}) {
    final padLat = math.max((maxLat - minLat) * fraction, minimumDegrees);
    final padLng = math.max((maxLng - minLng) * fraction, minimumDegrees);
    return ContourArea(
      minLat: minLat - padLat,
      maxLat: maxLat + padLat,
      minLng: minLng - padLng,
      maxLng: maxLng + padLng,
    );
  }

  bool contains(double lat, double lng) =>
      lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;

  String get cacheKey => '${minLat.toStringAsFixed(6)}|'
      '${maxLat.toStringAsFixed(6)}|'
      '${minLng.toStringAsFixed(6)}|'
      '${maxLng.toStringAsFixed(6)}';
}

/// The elevation API answered with something other than HTTP 200.
class ElevationApiException implements Exception {
  final int? statusCode;

  const ElevationApiException(this.statusCode);

  bool get isRateLimited => statusCode == HttpStatus.tooManyRequests;

  @override
  String toString() => 'OpenTopoData gagal (HTTP ${statusCode ?? '-'})';
}

/// Regular elevation grid. Row 0 is the northern edge, column 0 the western.
class ElevationGrid {
  final int rows;
  final int cols;
  final List<double> values;
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;

  ElevationGrid({
    required this.rows,
    required this.cols,
    required this.values,
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
  });

  double at(int row, int col) => values[row * cols + col];

  /// Bilinear sample; NaN outside the grid or next to a missing value.
  double sampleAt(double lat, double lng) {
    if (lat < minLat || lat > maxLat || lng < minLng || lng > maxLng) {
      return double.nan;
    }
    if (rows < 2 || cols < 2 || maxLat == minLat || maxLng == minLng) {
      return double.nan;
    }

    final row = (maxLat - lat) / (maxLat - minLat) * (rows - 1);
    final col = (lng - minLng) / (maxLng - minLng) * (cols - 1);
    final row0 = row.floor().clamp(0, rows - 1);
    final col0 = col.floor().clamp(0, cols - 1);
    final row1 = (row0 + 1).clamp(0, rows - 1);
    final col1 = (col0 + 1).clamp(0, cols - 1);
    final rowFraction = row - row0;
    final colFraction = col - col0;

    final topLeft = at(row0, col0);
    final topRight = at(row0, col1);
    final bottomLeft = at(row1, col0);
    final bottomRight = at(row1, col1);
    if (!topLeft.isFinite ||
        !topRight.isFinite ||
        !bottomLeft.isFinite ||
        !bottomRight.isFinite) {
      return double.nan;
    }

    final top = topLeft + (topRight - topLeft) * colFraction;
    final bottom = bottomLeft + (bottomRight - bottomLeft) * colFraction;
    return top + (bottom - top) * rowFraction;
  }

  ElevationGrid resampleTo({
    required double minLat,
    required double maxLat,
    required double minLng,
    required double maxLng,
    required int rows,
    required int cols,
  }) {
    final output = List<double>.filled(rows * cols, double.nan);
    for (var row = 0; row < rows; row++) {
      final lat = maxLat - (maxLat - minLat) * row / (rows - 1);
      for (var col = 0; col < cols; col++) {
        final lng = minLng + (maxLng - minLng) * col / (cols - 1);
        output[row * cols + col] = sampleAt(lat, lng);
      }
    }
    return ElevationGrid(
      rows: rows,
      cols: cols,
      values: output,
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
    );
  }

  /// Fetches a [rows] x [cols] grid from OpenTopoData, or returns the copy
  /// cached on the device for exactly this rectangle and grid size.
  static Future<ElevationGrid> fromOpenTopoData({
    required double minLat,
    required double maxLat,
    required double minLng,
    required double maxLng,
    int rows = 60,
    int cols = 60,
    String dataset = 'srtm30m',
    void Function(int done, int total)? onProgress,
  }) async {
    final cacheFile = await _openTopoGridCacheFile(
      '$dataset|$rows|$cols|'
      '${minLat.toStringAsFixed(6)}|${maxLat.toStringAsFixed(6)}|'
      '${minLng.toStringAsFixed(6)}|${maxLng.toStringAsFixed(6)}',
    );
    if (await cacheFile.exists()) {
      try {
        final cached =
            jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>;
        final cachedValues = (cached['values'] as List)
            .map<double>((value) =>
                value == null ? double.nan : (value as num).toDouble())
            .toList(growable: false);
        if (cachedValues.length == rows * cols) {
          onProgress?.call(rows * cols, rows * cols);
          return ElevationGrid(
            rows: rows,
            cols: cols,
            values: cachedValues,
            minLat: minLat,
            maxLat: maxLat,
            minLng: minLng,
            maxLng: maxLng,
          );
        }
      } catch (_) {
        // Corrupt or outdated cache: fetch again from the API.
      }
    }

    final coordinates = <List<double>>[];
    for (var row = 0; row < rows; row++) {
      final lat = maxLat - (maxLat - minLat) * row / (rows - 1);
      for (var col = 0; col < cols; col++) {
        final lng = minLng + (maxLng - minLng) * col / (cols - 1);
        coordinates.add([lat, lng]);
      }
    }

    final values = List<double>.filled(rows * cols, double.nan);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    const batchSize = 100;
    try {
      for (var start = 0; start < coordinates.length; start += batchSize) {
        final end = math.min(start + batchSize, coordinates.length);
        final locations = coordinates
            .sublist(start, end)
            .map((point) =>
                '${point[0].toStringAsFixed(6)},${point[1].toStringAsFixed(6)}')
            .join('|');

        String? responseBody;
        int? statusCode;
        for (var attempt = 1; attempt <= 3; attempt++) {
          final request = await client.postUrl(
            Uri.parse('https://api.opentopodata.org/v1/$dataset'),
          );
          request.headers.contentType = ContentType.json;
          request.write(jsonEncode({
            'locations': locations,
            'interpolation': 'cubic',
          }));
          final response =
              await request.close().timeout(const Duration(seconds: 30));
          statusCode = response.statusCode;
          responseBody = await response
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 30));
          if (statusCode == HttpStatus.ok) break;
          if (attempt < 3 &&
              (statusCode == HttpStatus.tooManyRequests || statusCode >= 500)) {
            await Future<void>.delayed(Duration(seconds: attempt * 2));
            continue;
          }
          break;
        }

        if (statusCode != HttpStatus.ok || responseBody == null) {
          throw ElevationApiException(statusCode);
        }

        final decoded = jsonDecode(responseBody) as Map<String, dynamic>;
        final results = decoded['results'];
        if (results is! List || results.length != end - start) {
          throw const FormatException('Respons OpenTopoData tidak lengkap');
        }
        for (var offset = 0; offset < results.length; offset++) {
          final result = results[offset];
          if (result is Map<String, dynamic>) {
            final elevation = result['elevation'];
            if (elevation is num) {
              values[start + offset] = elevation.toDouble();
            }
          }
        }
        onProgress?.call(end, coordinates.length);

        // The public API allows one request per second. The cache means this
        // wait only happens the first time an area is fetched.
        if (end < coordinates.length) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
    } finally {
      client.close(force: true);
    }

    await cacheFile.writeAsString(jsonEncode({
      'values': values
          .map<Object?>((value) => value.isFinite ? value : null)
          .toList(),
    }));
    return ElevationGrid(
      rows: rows,
      cols: cols,
      values: values,
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
    );
  }

  static Future<File> _openTopoGridCacheFile(String key) async {
    final directory = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory('${directory.path}/opentopodata_cache');
    if (!await cacheDirectory.exists()) {
      await cacheDirectory.create(recursive: true);
    }
    final hash = md5.convert(utf8.encode(key)).toString();
    return File('${cacheDirectory.path}/$hash.json');
  }
}

/// Input of [buildContoursIsolate]. Only plain values, so it can cross isolates.
class ContourRequest {
  final List<double> values;
  final int rows;
  final int cols;
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;
  final double interval;

  /// Optional [lat, lng] ring the lines are clipped to. Empty = no clipping.
  final List<List<double>> clipPolygon;
  final int minPoints;

  ContourRequest({
    required this.values,
    required this.rows,
    required this.cols,
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
    required this.interval,
    this.clipPolygon = const <List<double>>[],
    this.minPoints = 3,
  });
}

class ContourLine {
  final double elevation;

  /// [lat, lng] pairs.
  final List<List<double>> points;
  final bool closed;

  ContourLine(this.elevation, this.points, this.closed);

  Map<String, dynamic> toJson() => {
        'e': elevation,
        'c': closed,
        'p': points,
      };

  static ContourLine fromJson(Map<String, dynamic> json) => ContourLine(
        (json['e'] as num).toDouble(),
        (json['p'] as List)
            .map<List<double>>((point) => [
                  (point[0] as num).toDouble(),
                  (point[1] as num).toDouble(),
                ])
            .toList(growable: false),
        json['c'] as bool? ?? false,
      );
}

class _GridPoint {
  final double row;
  final double col;

  const _GridPoint(this.row, this.col);
}

class _GridSegment {
  final _GridPoint a;
  final _GridPoint b;

  const _GridSegment(this.a, this.b);
}

_GridPoint _contourEdgePoint(
  double rowA,
  double colA,
  double valueA,
  double rowB,
  double colB,
  double valueB,
  double level,
) {
  final difference = valueB - valueA;
  final fraction = difference.abs() < 1e-12
      ? 0.5
      : ((level - valueA) / difference).clamp(0.0, 1.0);
  return _GridPoint(
    rowA + (rowB - rowA) * fraction,
    colA + (colB - colA) * fraction,
  );
}

String _contourPointKey(_GridPoint point) =>
    '${(point.row * 1000000).round()}:${(point.col * 1000000).round()}';

List<List<_GridPoint>> _joinContourSegments(List<_GridSegment> segments) {
  final byEndpoint = <String, List<int>>{};
  for (var index = 0; index < segments.length; index++) {
    byEndpoint
        .putIfAbsent(_contourPointKey(segments[index].a), () => <int>[])
        .add(index);
    byEndpoint
        .putIfAbsent(_contourPointKey(segments[index].b), () => <int>[])
        .add(index);
  }

  final used = List<bool>.filled(segments.length, false);
  final lines = <List<_GridPoint>>[];
  for (var seed = 0; seed < segments.length; seed++) {
    if (used[seed]) continue;
    used[seed] = true;
    final line = <_GridPoint>[segments[seed].a, segments[seed].b];

    bool extend({required bool atEnd}) {
      final endpoint = atEnd ? line.last : line.first;
      final candidates =
          byEndpoint[_contourPointKey(endpoint)] ?? const <int>[];
      for (final candidate in candidates) {
        if (used[candidate]) continue;
        used[candidate] = true;
        final segment = segments[candidate];
        final next = _contourPointKey(segment.a) == _contourPointKey(endpoint)
            ? segment.b
            : segment.a;
        if (atEnd) {
          line.add(next);
        } else {
          line.insert(0, next);
        }
        return true;
      }
      return false;
    }

    while (extend(atEnd: true)) {}
    while (extend(atEnd: false)) {}
    lines.add(line);
  }
  return lines;
}

/// Chaikin corner cutting: rounds the stair steps left by the grid.
List<List<double>> _smoothContourPoints(
  List<List<double>> source, {
  int iterations = 2,
}) {
  if (source.length < 4 || iterations <= 0) return source;
  var result = source;
  final isClosed = (source.first[0] - source.last[0]).abs() < 1e-9 &&
      (source.first[1] - source.last[1]).abs() < 1e-9;

  for (var pass = 0; pass < iterations; pass++) {
    final input = isClosed ? result.sublist(0, result.length - 1) : result;
    if (input.length < 3) return result;
    final output = <List<double>>[];
    if (!isClosed) output.add(input.first);
    final segmentCount = isClosed ? input.length : input.length - 1;
    for (var index = 0; index < segmentCount; index++) {
      final first = input[index];
      final second = input[(index + 1) % input.length];
      output.add([
        first[0] * 0.75 + second[0] * 0.25,
        first[1] * 0.75 + second[1] * 0.25,
      ]);
      output.add([
        first[0] * 0.25 + second[0] * 0.75,
        first[1] * 0.25 + second[1] * 0.75,
      ]);
    }
    if (isClosed) {
      output.add(List<double>.from(output.first));
    } else {
      output.add(input.last);
    }
    result = output;
  }
  return result;
}

bool _contourPointInside(List<double> point, List<List<double>> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  final lat = point[0];
  final lng = point[1];
  for (var current = 0, previous = polygon.length - 1;
      current < polygon.length;
      previous = current++) {
    final currentLat = polygon[current][0];
    final currentLng = polygon[current][1];
    final previousLat = polygon[previous][0];
    final previousLng = polygon[previous][1];
    final crosses = ((currentLat > lat) != (previousLat > lat)) &&
        (lng <
            (previousLng - currentLng) *
                    (lat - currentLat) /
                    (previousLat - currentLat) +
                currentLng);
    if (crosses) inside = !inside;
  }
  return inside;
}

List<List<List<double>>> _clipContourToPolygon(
  List<List<double>> line,
  List<List<double>> polygon,
) {
  if (polygon.isEmpty) return [line];
  final pieces = <List<List<double>>>[];
  var current = <List<double>>[];
  for (final point in line) {
    if (_contourPointInside(point, polygon)) {
      current.add(point);
    } else {
      if (current.length >= 2) pieces.add(current);
      current = <List<double>>[];
    }
  }
  if (current.length >= 2) pieces.add(current);
  return pieces;
}

/// Isolate entry point: marching squares over the elevation grid.
List<ContourLine> buildContoursIsolate(ContourRequest request) {
  var lowest = double.infinity;
  var highest = double.negativeInfinity;
  for (final value in request.values) {
    if (!value.isFinite) continue;
    lowest = math.min(lowest, value);
    highest = math.max(highest, value);
  }
  if (!lowest.isFinite || !highest.isFinite || highest - lowest < 1e-9) {
    return const <ContourLine>[];
  }

  final output = <ContourLine>[];
  final firstLevel = (lowest / request.interval).ceil() * request.interval;
  for (var level = firstLevel; level <= highest; level += request.interval) {
    final segments = <_GridSegment>[];
    for (var row = 0; row < request.rows - 1; row++) {
      for (var col = 0; col < request.cols - 1; col++) {
        final topLeft = request.values[row * request.cols + col];
        final topRight = request.values[row * request.cols + col + 1];
        final bottomRight = request.values[(row + 1) * request.cols + col + 1];
        final bottomLeft = request.values[(row + 1) * request.cols + col];
        if (!topLeft.isFinite ||
            !topRight.isFinite ||
            !bottomRight.isFinite ||
            !bottomLeft.isFinite) {
          continue;
        }

        final intersections = <_GridPoint>[];
        if ((topLeft < level) != (topRight < level)) {
          intersections.add(_contourEdgePoint(
            row.toDouble(),
            col.toDouble(),
            topLeft,
            row.toDouble(),
            col + 1.0,
            topRight,
            level,
          ));
        }
        if ((topRight < level) != (bottomRight < level)) {
          intersections.add(_contourEdgePoint(
            row.toDouble(),
            col + 1.0,
            topRight,
            row + 1.0,
            col + 1.0,
            bottomRight,
            level,
          ));
        }
        if ((bottomRight < level) != (bottomLeft < level)) {
          intersections.add(_contourEdgePoint(
            row + 1.0,
            col + 1.0,
            bottomRight,
            row + 1.0,
            col.toDouble(),
            bottomLeft,
            level,
          ));
        }
        if ((bottomLeft < level) != (topLeft < level)) {
          intersections.add(_contourEdgePoint(
            row + 1.0,
            col.toDouble(),
            bottomLeft,
            row.toDouble(),
            col.toDouble(),
            topLeft,
            level,
          ));
        }

        if (intersections.length == 2) {
          segments.add(_GridSegment(intersections[0], intersections[1]));
        } else if (intersections.length == 4) {
          final center = (topLeft + topRight + bottomRight + bottomLeft) / 4.0;
          if (center >= level) {
            segments.add(_GridSegment(intersections[0], intersections[3]));
            segments.add(_GridSegment(intersections[1], intersections[2]));
          } else {
            segments.add(_GridSegment(intersections[0], intersections[1]));
            segments.add(_GridSegment(intersections[2], intersections[3]));
          }
        }
      }
    }

    for (final gridLine in _joinContourSegments(segments)) {
      if (gridLine.length < request.minPoints) continue;
      final geographicalLine = gridLine.map((point) {
        final lat = request.maxLat -
            (request.maxLat - request.minLat) * point.row / (request.rows - 1);
        final lng = request.minLng +
            (request.maxLng - request.minLng) * point.col / (request.cols - 1);
        return <double>[lat, lng];
      }).toList(growable: false);
      final smoothed = _smoothContourPoints(geographicalLine, iterations: 2);
      final pieces = _clipContourToPolygon(smoothed, request.clipPolygon);
      for (final piece in pieces) {
        if (piece.length < request.minPoints) continue;
        final closed = piece.length > 3 &&
            (piece.first[0] - piece.last[0]).abs() < 1e-9 &&
            (piece.first[1] - piece.last[1]).abs() < 1e-9;
        output.add(ContourLine(level, piece, closed));
      }
    }
  }
  return output;
}

class ContourResult {
  final List<ContourLine> lines;
  final double minElevation;
  final double maxElevation;

  ContourResult(this.lines, this.minElevation, this.maxElevation);

  bool get isEmpty => lines.isEmpty;
}

class ContourBuilder {
  /// Contour interval for an elevation range: tighter lines on gentle terrain.
  static double intervalForRange(double rangeMeters) {
    if (rangeMeters > 150) return 10.0;
    if (rangeMeters > 60) return 5.0;
    return 2.5;
  }

  /// Traces contour lines of [grid] inside [area].
  ///
  /// [grid] must cover [area] plus the 2% margin added here, otherwise the
  /// outer cells have no elevation and stay empty.
  static Future<ContourResult> build({
    required ElevationGrid grid,
    required ContourArea area,
    double interval = 2.5,
    int gridRows = 220,
    int gridCols = 220,
    String? cacheKey,
    List<List<double>> clipPolygon = const <List<double>>[],
  }) async {
    File? cacheFile;
    if (cacheKey != null) {
      cacheFile = await _contourCacheFile(
        '$cacheKey-i$interval-$gridRows-$gridCols',
      );
      if (await cacheFile.exists()) {
        try {
          final decoded = jsonDecode(await cacheFile.readAsString())
              as Map<String, dynamic>;
          final lines = (decoded['lines'] as List)
              .map((item) => ContourLine.fromJson(item as Map<String, dynamic>))
              .toList(growable: false);
          return ContourResult(
            lines,
            (decoded['min'] as num).toDouble(),
            (decoded['max'] as num).toDouble(),
          );
        } catch (_) {
          // Corrupt or outdated cache: trace again.
        }
      }
    }

    final traced = area.padded(0.02);
    final resampled = grid.resampleTo(
      minLat: traced.minLat,
      maxLat: traced.maxLat,
      minLng: traced.minLng,
      maxLng: traced.maxLng,
      rows: gridRows,
      cols: gridCols,
    );
    final finite = resampled.values.where((value) => value.isFinite).toList();
    if (finite.isEmpty) return ContourResult(const <ContourLine>[], 0, 0);
    final lowest = finite.reduce(math.min);
    final highest = finite.reduce(math.max);

    final request = ContourRequest(
      values: resampled.values,
      rows: resampled.rows,
      cols: resampled.cols,
      minLat: traced.minLat,
      maxLat: traced.maxLat,
      minLng: traced.minLng,
      maxLng: traced.maxLng,
      interval: interval,
      clipPolygon: clipPolygon,
    );
    final lines = await compute(buildContoursIsolate, request);
    final result = ContourResult(lines, lowest, highest);

    if (cacheFile != null) {
      try {
        await cacheFile.writeAsString(jsonEncode({
          'min': lowest,
          'max': highest,
          'lines': lines.map((line) => line.toJson()).toList(),
        }));
      } catch (_) {
        // The cache is optional; the result can still be shown.
      }
    }
    return result;
  }

  static Future<File> _contourCacheFile(String key) async {
    final directory = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory('${directory.path}/contour_cache');
    if (!await cacheDirectory.exists()) {
      await cacheDirectory.create(recursive: true);
    }
    final hash = md5.convert(utf8.encode(key)).toString();
    return File('${cacheDirectory.path}/$hash.json');
  }
}
