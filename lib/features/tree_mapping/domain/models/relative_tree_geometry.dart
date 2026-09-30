import 'dart:math';

/// Holds local relative geometry of a tree target relative to user's GNSS position & heading.
class RelativeTreeGeometry {
  final double distance; // meters
  final double trueBearing; // degrees from North (0..360)
  final double relativeBearing; // signed degrees (-180..+180, 0 = straight ahead)
  final double forwardDisplacement; // meters (+ = ahead, - = behind)
  final double lateralDisplacement; // meters (- = left, + = right)

  const RelativeTreeGeometry({
    required this.distance,
    required this.trueBearing,
    required this.relativeBearing,
    required this.forwardDisplacement,
    required this.lateralDisplacement,
  });

  /// Computes relative tree geometry given user position & heading and tree distance & bearing.
  factory RelativeTreeGeometry.fromDistanceAndBearing({
    required double distance,
    required double treeBearing,
    required double deviceHeading,
  }) {
    // Relative bearing in range [-180, +180]
    double diff = (treeBearing - deviceHeading) % 360.0;
    if (diff > 180.0) diff -= 360.0;
    if (diff < -180.0) diff += 360.0;

    final double relRad = diff * pi / 180.0;
    final double forward = distance * cos(relRad);
    final double lateral = distance * sin(relRad);

    return RelativeTreeGeometry(
      distance: distance,
      trueBearing: (treeBearing % 360.0 + 360.0) % 360.0,
      relativeBearing: diff,
      forwardDisplacement: forward,
      lateralDisplacement: lateral,
    );
  }
}
