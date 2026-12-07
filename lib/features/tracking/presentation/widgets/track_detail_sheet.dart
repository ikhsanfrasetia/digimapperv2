import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/models/track.dart';
import '../../domain/services/track_statistics.dart';
import '../../domain/services/track_segmenter.dart';

/// Opens the track detail as a draggable bottom sheet over the map, so the
/// line, arrows and start/finish stay visible above it.
Future<void> showTrackDetailSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black12,
    builder: (_) => TrackDetailSheet(track: track),
  );
}

class TrackDetailSheet extends StatefulWidget {
  final Track track;
  const TrackDetailSheet({super.key, required this.track});

  @override
  State<TrackDetailSheet> createState() => _TrackDetailSheetState();
}

class _TrackDetailSheetState extends State<TrackDetailSheet> {
  late final TrackStatistics _stats = TrackStatistics.compute(widget.track);

  static const _ink = Color(0xFF111827);
  static const _muted = Color(0xFF6B7280);
  static const _line = Color(0xFFE5E7EB);
  static const _accent = Color(0xFF2563EB);

  // ---- formatting ---------------------------------------------------------
  String _two(int v) => v.toString().padLeft(2, '0');

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return '${_two(h)}:${_two(m)}:${_two(s)}';
  }

  String _fmtTime(DateTime? t) => t == null ? '-' : '${_two(t.hour)}:${_two(t.minute)}';

  String _fmtDate(DateTime t) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${t.day} ${months[t.month - 1]} ${t.year}';
  }

  String _fmtNum(double v, int digits) => v.toStringAsFixed(digits);

  @override
  Widget build(BuildContext context) {
    final st = _stats;
    final km = st.distanceMeters / 1000;
    final avgKmh = st.avgMovingSpeed * 3.6;
    final maxKmh = st.maxSpeed * 3.6;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      minChildSize: 0.25,
      maxChildSize: 0.92,
      builder: (context, controller) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12)],
          ),
          child: ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: _line, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              _header(),
              const SizedBox(height: 16),
              _grid([
                _Stat('JARAK', '${_fmtNum(km, 2)} km', '${_fmtNum(km * 0.621371, 2)} mi'),
                // Time-based numbers only when the data has time.
                if (st.hasTime) ...[
                  _Stat('DURASI', _fmtDuration(st.totalDuration),
                      '${_fmtTime(st.startTime)} – ${_fmtTime(st.finishTime)}'),
                  _Stat('WAKTU BERGERAK', _fmtDuration(st.movingTime), null),
                  _Stat('WAKTU BERHENTI', _fmtDuration(st.stoppedTime),
                      st.stopCount > 0 ? '${st.stopCount}× berhenti >1 mnt' : null),
                  if (st.pauseCount > 0)
                    _Stat('WAKTU JEDA', _fmtDuration(st.pauseTime), '${st.pauseCount}× jeda'),
                  _Stat(
                    'KEC. RATA-RATA',
                    '${_fmtNum(avgKmh, 1)} km/j',
                    st.movingTime == Duration.zero
                        ? 'diam di tempat'
                        : '${_fmtNum(avgKmh * 0.621371, 1)} mph · saat bergerak',
                  ),
                ],
                if (st.hasTime || st.maxSpeed > 0)
                  _Stat('KEC. MAKS', '${_fmtNum(maxKmh, 1)} km/j', '${_fmtNum(maxKmh * 0.621371, 1)} mph'),
                if (st.hasElevation) ...[
                  _Stat('NAIK', '${st.elevationGain!.round()} m', '${(st.elevationGain! * 3.28084).round()} ft'),
                  _Stat('TURUN', '${st.elevationLoss!.round()} m', '${(st.elevationLoss! * 3.28084).round()} ft'),
                ],
                _Stat('TITIK GPS', '${st.pointCount}', null),
                if (st.avgAccuracy != null)
                  _Stat('AKURASI RATA-RATA', '±${st.avgAccuracy!.round()} m', _accuracyLabel(st.avgAccuracy!)),
              ]),
              if (!st.hasTime) ...[
                const SizedBox(height: 12),
                _notice(Icons.info_outline,
                    'File ini tidak menyimpan waktu, jadi durasi dan kecepatan tidak bisa dihitung.'),
              ],
              if (st.lowQualityCount > 0) ...[
                const SizedBox(height: 12),
                _notice(
                  Icons.gps_not_fixed,
                  '${st.lowQualityCount} titik (${(st.lowQualityCount * 100 / (st.pointCount == 0 ? 1 : st.pointCount)).round()}%) '
                  'berakurasi rendah (lebih dari ±${TrackPoint.lowQualityAccuracy.round()} m), misalnya di bawah kanopi. '
                  'Bagian itu digambar lebih tipis dan transparan.',
                ),
              ],
              if (st.signalGapCount > 0) ...[
                const SizedBox(height: 12),
                _notice(
                  Icons.signal_cellular_connected_no_internet_4_bar,
                  'Sinyal GPS terputus ${st.signalGapCount}× (total ${_fmtDuration(st.gapTime)}). '
                  'Bagian itu ditampilkan sebagai garis putus-putus abu-abu.',
                ),
              ],
              if (st.pauses.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text('Jeda & Lanjut',
                    style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (var i = 0; i < st.pauses.length; i++) _pauseRow(i, st.pauses[i]),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  const Text('Profil Ketinggian',
                      style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  if (st.hasElevation)
                    Text('${st.minElevation!.round()} – ${st.maxElevation!.round()} m',
                        style: const TextStyle(color: _muted, fontSize: 12))
                  else if (st.singlePointElevation != null)
                    Text('${st.singlePointElevation!.round()} mdpl',
                        style: const TextStyle(color: _muted, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 4),
              const Text('Ketinggian dari GPS (perkiraan, bisa meleset ±10–20 m)',
                  style: TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 10),
              if (st.hasElevation)
                SizedBox(
                  height: 170,
                  child: CustomPaint(
                    painter: _ElevationPainter(st.profile),
                    size: Size.infinite,
                  ),
                )
              else if (st.singlePointElevation != null)
                _infoNotice(
                  Icons.terrain,
                  'Ketinggian tercatat: ${st.singlePointElevation!.round()} mdpl '
                  '(grafik profil membutuhkan minimal 2 titik pergerakan).',
                )
              else
                _notice(Icons.terrain, 'Track ini tidak memiliki data ketinggian.'),
            ],
          ),
        );
      },
    );
  }

  Widget _pauseRow(int index, PauseInterval p) {
    final end = p.end;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.pause_circle_filled, size: 18, color: Color(0xFFD97706)),
          const SizedBox(width: 8),
          Text('Jeda ${index + 1}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              end == null
                  ? '${_fmtTime(p.start)} – (tidak dilanjutkan)'
                  : '${_fmtTime(p.start)} – ${_fmtTime(end)}  (lanjut)',
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
          ),
          if (end != null)
            Text(_fmtDuration(end.difference(p.start)),
                style: const TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  String _accuracyLabel(double acc) {
    if (acc <= 5) return 'Sangat baik';
    if (acc <= 10) return 'Baik';
    if (acc <= 20) return 'Cukup';
    return 'Kurang';
  }

  Widget _header() {
    final t = widget.track;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: _accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.route, color: _accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                _stats.hasTime
                    ? '${_fmtDate(_stats.startTime ?? t.startTime)} · '
                        '${_fmtTime(_stats.startTime)} – ${_fmtTime(_stats.finishTime)}'
                        '${t.isImported ? ' · File impor' : ''}'
                    : t.isImported
                        ? 'File impor'
                        : _fmtDate(t.startTime),
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close, color: _muted),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _grid(List<_Stat> items) {
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 10) / 2;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final s in items)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.label,
                      style: const TextStyle(
                          color: _muted, fontSize: 10.5, fontWeight: FontWeight.w600, letterSpacing: 0.6)),
                  const SizedBox(height: 4),
                  Text(s.value,
                      style: const TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w700)),
                  if (s.sub != null) ...[
                    const SizedBox(height: 2),
                    Text(s.sub!, style: const TextStyle(color: _muted, fontSize: 11)),
                  ],
                ],
              ),
            ),
        ],
      );
    });
  }

  Widget _infoNotice(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _accent),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: Color(0xFF334155), fontSize: 12))),
        ],
      ),
    );
  }

  Widget _notice(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: const Color(0xFFB45309)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: Color(0xFF92400E), fontSize: 12))),
        ],
      ),
    );
  }
}

class _Stat {
  final String label;
  final String value;
  final String? sub;
  const _Stat(this.label, this.value, this.sub);
}

class _ElevationPainter extends CustomPainter {
  final List<ElevationSample> samples;
  _ElevationPainter(this.samples);

  static const _left = 40.0;
  static const _bottom = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;
    final chartW = size.width - _left - 4;
    final chartH = size.height - _bottom - 4;

    var minE = samples.first.elevation, maxE = minE;
    for (final s in samples) {
      minE = math.min(minE, s.elevation);
      maxE = math.max(maxE, s.elevation);
    }
    // Keep at least a 10 m range so flat tracks don't look like mountains.
    if (maxE - minE < 10) {
      final mid = (maxE + minE) / 2;
      minE = mid - 5;
      maxE = mid + 5;
    }
    final maxD = math.max(samples.last.distanceKm, 0.001);

    Offset at(ElevationSample s) => Offset(
          _left + s.distanceKm / maxD * chartW,
          4 + (1 - (s.elevation - minE) / (maxE - minE)) * chartH,
        );

    final grid = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 1;
    const labelStyle = TextStyle(color: Color(0xFF6B7280), fontSize: 10);

    // Horizontal grid + elevation labels
    for (var i = 0; i <= 3; i++) {
      final y = 4 + chartH * i / 3;
      canvas.drawLine(Offset(_left, y), Offset(size.width - 4, y), grid);
      final v = maxE - (maxE - minE) * i / 3;
      _text(canvas, '${v.round()} m', Offset(0, y - 6), labelStyle, _left - 4, TextAlign.right);
    }
    // Distance labels
    for (var i = 0; i <= 4; i++) {
      final x = _left + chartW * i / 4;
      final d = maxD * i / 4;
      _text(canvas, d < 1 ? '${(d * 1000).round()} m' : '${d.toStringAsFixed(1)} km',
          Offset(x - 22, size.height - _bottom + 4), labelStyle, 44, TextAlign.center);
    }

    final line = Path()..moveTo(at(samples.first).dx, at(samples.first).dy);
    for (final s in samples.skip(1)) {
      final o = at(s);
      line.lineTo(o.dx, o.dy);
    }
    final area = Path.from(line)
      ..lineTo(at(samples.last).dx, 4 + chartH)
      ..lineTo(at(samples.first).dx, 4 + chartH)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x552563EB), Color(0x052563EB)],
        ).createShader(Rect.fromLTWH(_left, 4, chartW, chartH)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );

    // Start (green) and finish (dark) dots
    canvas.drawCircle(at(samples.first), 4, Paint()..color = const Color(0xFF16A34A));
    canvas.drawCircle(at(samples.last), 4, Paint()..color = const Color(0xFF111827));
  }

  void _text(Canvas canvas, String s, Offset o, TextStyle style, double width, TextAlign align) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, o);
  }

  @override
  bool shouldRepaint(covariant _ElevationPainter old) => old.samples != samples;
}
