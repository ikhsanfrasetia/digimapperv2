import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:geolocator/geolocator.dart';
import '../../domain/models/map_layer_state.dart';

class CurrentLocationLayer extends StatefulWidget {
  final Position? position;
  final double? heading;
  final MapLayerState layerState;

  const CurrentLocationLayer({
    super.key,
    required this.position,
    this.heading,
    required this.layerState,
  });

  @override
  State<CurrentLocationLayer> createState() => _CurrentLocationLayerState();
}

class _CurrentLocationLayerState extends State<CurrentLocationLayer>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _animCurve;

  LatLng? _fromLatLng;
  LatLng? _targetLatLng;
  double _fromHeading = 0.0;
  double _targetHeading = 0.0;
  double _fromAccuracy = 10.0;
  double _targetAccuracy = 10.0;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _animCurve = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );

    if (widget.position != null) {
      _targetLatLng = LatLng(widget.position!.latitude, widget.position!.longitude);
      _fromLatLng = _targetLatLng;
      _targetAccuracy = widget.position!.accuracy;
      _fromAccuracy = _targetAccuracy;
      _targetHeading = widget.heading ?? (widget.position!.heading >= 0 ? widget.position!.heading : 0.0);
      _fromHeading = _targetHeading;
    }
  }

  @override
  void didUpdateWidget(covariant CurrentLocationLayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    final newPos = widget.position;
    if (newPos == null) return;

    final newLatLng = LatLng(newPos.latitude, newPos.longitude);
    final newHeading = widget.heading ?? (newPos.heading >= 0 ? newPos.heading : _targetHeading);
    final newAccuracy = newPos.accuracy;

    if (_targetLatLng == null) {
      _fromLatLng = newLatLng;
      _targetLatLng = newLatLng;
      _fromHeading = newHeading;
      _targetHeading = newHeading;
      _fromAccuracy = newAccuracy;
      _targetAccuracy = newAccuracy;
      return;
    }

    final t = _animCurve.value;
    final currentLat = _fromLatLng!.latitude + (_targetLatLng!.latitude - _fromLatLng!.latitude) * t;
    final currentLng = _fromLatLng!.longitude + (_targetLatLng!.longitude - _fromLatLng!.longitude) * t;
    final currentAcc = _fromAccuracy + (_targetAccuracy - _fromAccuracy) * t;

    double diffHeading = (newHeading - _targetHeading) % 360.0;
    if (diffHeading > 180.0) diffHeading -= 360.0;
    if (diffHeading < -180.0) diffHeading += 360.0;

    _fromLatLng = LatLng(currentLat, currentLng);
    _targetLatLng = newLatLng;
    _fromAccuracy = currentAcc;
    _targetAccuracy = newAccuracy;
    _fromHeading = _fromHeading + (_targetHeading - _fromHeading) * t;
    _targetHeading = _fromHeading + diffHeading;

    _animController.forward(from: 0.0);
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.position == null || !widget.layerState.showCurrentPosition) {
      return const SizedBox.shrink();
    }

    return AnimatedBuilder(
      animation: _animCurve,
      builder: (context, child) {
        final t = _animCurve.value;
        final lat = (_fromLatLng != null && _targetLatLng != null)
            ? _fromLatLng!.latitude + (_targetLatLng!.latitude - _fromLatLng!.latitude) * t
            : widget.position!.latitude;
        final lng = (_fromLatLng != null && _targetLatLng != null)
            ? _fromLatLng!.longitude + (_targetLatLng!.longitude - _fromLatLng!.longitude) * t
            : widget.position!.longitude;
        final acc = _fromAccuracy + (_targetAccuracy - _fromAccuracy) * t;
        final head = _fromHeading + (_targetHeading - _fromHeading) * t;

        final currentDisplayLatLng = LatLng(lat, lng);
        final effectiveHeading = widget.heading != null || widget.position!.heading >= 0 ? head : null;

        return Stack(
          children: [
            // 1. Accuracy Error Circle (CircleLayer)
            if (widget.layerState.showAccuracyCircle && acc > 0)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: currentDisplayLatLng,
                    radius: acc.clamp(5.0, 150.0), // clamped to prevent whole map flood
                    useRadiusInMeter: true,
                    color: Colors.blueAccent.withValues(alpha: 0.15),
                    borderColor: Colors.blueAccent.withValues(alpha: 0.4),
                    borderStrokeWidth: 1.5,
                  ),
                ],
              ),

            // 2. Direction Cone & User Dot Marker
            MarkerLayer(
              markers: [
                Marker(
                  point: currentDisplayLatLng,
                  width: 50,
                  height: 50,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Heading Cone
                      if (widget.layerState.showHeadingCone && effectiveHeading != null)
                        Transform.rotate(
                          angle: effectiveHeading * (pi / 180.0),
                          child: CustomPaint(
                            size: const Size(44, 44),
                            painter: _HeadingConePainter(),
                          ),
                        ),

                      // User Dot
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2196F3),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.blue.withValues(alpha: 0.6),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _HeadingConePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.blueAccent.withValues(alpha: 0.45),
          Colors.blueAccent.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final path = Path();
    final center = Offset(size.width / 2, size.height / 2);
    path.moveTo(center.dx, center.dy);
    // Draw a 60-degree sector pointing upwards (North in local coords)
    path.arcTo(
      Rect.fromCircle(center: center, radius: size.width / 2),
      -pi / 2 - (pi / 6),
      pi / 3,
      false,
    );
    path.close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
