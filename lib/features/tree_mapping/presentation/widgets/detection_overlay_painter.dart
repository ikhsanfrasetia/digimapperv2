import 'package:flutter/material.dart';
import '../../domain/models/active_tree_target.dart';
import '../../domain/models/detected_tree_box.dart';
import '../../domain/models/tracked_tree_object.dart';
import '../../domain/models/tree_side_classification.dart';

class DetectionOverlayPainter extends CustomPainter {
  final ActiveTreeTarget? leftTarget;
  final ActiveTreeTarget? rightTarget;
  final List<TrackedTreeObject> trackedObjects;
  final List<DetectedTreeBox> rawBoxes;
  final bool showRawDebug;
  final Size previewSize;

  DetectionOverlayPainter({
    this.leftTarget,
    this.rightTarget,
    this.trackedObjects = const [],
    this.rawBoxes = const [],
    this.showRawDebug = false,
    required this.previewSize,
  });

  /// Computes the exact display viewport rect inside [viewportSize]
  /// corresponding to `FittedBox(fit: BoxFit.cover)` of [previewSize].
  Rect _getDisplayRect(Size viewportSize) {
    if (previewSize.width <= 0 || previewSize.height <= 0) {
      return Rect.fromLTWH(0, 0, viewportSize.width, viewportSize.height);
    }

    final double srcAspect = previewSize.width / previewSize.height;
    final double dstAspect = viewportSize.width / viewportSize.height;

    double renderWidth;
    double renderHeight;
    double offsetX;
    double offsetY;

    if (dstAspect < srcAspect) {
      // Screen is taller/narrower: full height, horizontally centered/cropped
      renderHeight = viewportSize.height;
      renderWidth = viewportSize.height * srcAspect;
      offsetX = (viewportSize.width - renderWidth) / 2;
      offsetY = 0;
    } else {
      // Screen is wider: full width, vertically centered/cropped
      renderWidth = viewportSize.width;
      renderHeight = viewportSize.width / srcAspect;
      offsetX = 0;
      offsetY = (viewportSize.height - renderHeight) / 2;
    }

    return Rect.fromLTWH(offsetX, offsetY, renderWidth, renderHeight);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final displayRect = _getDisplayRect(size);

    // 1. In Debug Mode: Render ALL raw detections with class & score badges
    if (showRawDebug && rawBoxes.isNotEmpty) {
      final debugPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0x9900E5FF);

      for (final box in rawBoxes) {
        final b = box.boundingBox;
        if (b.width > 0.95 && b.height > 0.95) continue; // Reject full-screen glitch

        final rect = Rect.fromLTRB(
          displayRect.left + b.xmin.clamp(0.0, 1.0) * displayRect.width,
          displayRect.top + b.ymin.clamp(0.0, 1.0) * displayRect.height,
          displayRect.left + b.xmax.clamp(0.0, 1.0) * displayRect.width,
          displayRect.top + b.ymax.clamp(0.0, 1.0) * displayRect.height,
        );
        canvas.drawRect(rect, debugPaint);

        // Raw Label
        final labelText = '${box.className} ${(box.confidence * 100).toStringAsFixed(0)}%';
        final textSpan = TextSpan(
          text: labelText,
          style: const TextStyle(
            color: Color(0xFF00E5FF),
            fontSize: 9,
            fontWeight: FontWeight.bold,
          ),
        );
        final tp = TextPainter(text: textSpan, textDirection: TextDirection.ltr)..layout();
        final labelRect = Rect.fromLTWH(rect.left, (rect.top - tp.height - 2).clamp(0.0, size.height - tp.height), tp.width + 4, tp.height + 2);
        canvas.drawRect(labelRect, Paint()..color = const Color(0xCC001018));
        tp.paint(canvas, Offset(labelRect.left + 2, labelRect.top + 1));
      }
    }

    // 2. Render Active Targets (Max 2: Left & Right)
    final targets = [
      if (leftTarget != null) leftTarget!,
      if (rightTarget != null) rightTarget!,
    ];

    for (final target in targets) {
      _paintActiveTarget(canvas, size, displayRect, target);
    }

    // 3. If no active targets are selected yet, render tracked palm candidates with subtle badge
    if (targets.isEmpty && trackedObjects.isNotEmpty) {
      final candidatePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xAA00E5FF);

      for (final track in trackedObjects) {
        if (track.state == TrackState.expired) continue;
        final b = track.currentBox;
        if (b.width > 0.95 && b.height > 0.95) continue;

        final rect = Rect.fromLTRB(
          displayRect.left + b.xmin.clamp(0.0, 1.0) * displayRect.width,
          displayRect.top + b.ymin.clamp(0.0, 1.0) * displayRect.height,
          displayRect.left + b.xmax.clamp(0.0, 1.0) * displayRect.width,
          displayRect.top + b.ymax.clamp(0.0, 1.0) * displayRect.height,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), candidatePaint);

        final labelText = '${track.trackId} • ${(track.confidence * 100).toStringAsFixed(0)}%';
        final textSpan = TextSpan(
          text: labelText,
          style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
        );
        final tp = TextPainter(text: textSpan, textDirection: TextDirection.ltr)..layout();
        final labelBg = Rect.fromLTWH(rect.left, (rect.top - tp.height - 3).clamp(0.0, size.height - tp.height), tp.width + 6, tp.height + 3);
        canvas.drawRRect(RRect.fromRectAndRadius(labelBg, const Radius.circular(3)), Paint()..color = const Color(0xDD0D1E28));
        tp.paint(canvas, Offset(labelBg.left + 3, labelBg.top + 1.5));
      }
    }
  }

  void _paintActiveTarget(Canvas canvas, Size size, Rect displayRect, ActiveTreeTarget target) {
    final box = target.currentBox;

    // Coordinate validation and clamping to preview display bounds
    final double xmin = box.xmin.clamp(0.0, 1.0);
    final double ymin = box.ymin.clamp(0.0, 1.0);
    final double xmax = box.xmax.clamp(0.0, 1.0);
    final double ymax = box.ymax.clamp(0.0, 1.0);

    final left = displayRect.left + xmin * displayRect.width;
    final top = displayRect.top + ymin * displayRect.height;
    final right = displayRect.left + xmax * displayRect.width;
    final bottom = displayRect.top + ymax * displayRect.height;

    final double width = right - left;
    final double height = bottom - top;

    // Reject degenerate or malformed boxes
    if (width <= 5 || height <= 5) return;
    if (box.width > 0.95 && box.height > 0.95) return;

    final rect = Rect.fromLTRB(left, top, right, bottom);

    // Color coding based on Tree Lifecycle State
    Color primaryColor;
    Color glowColor;

    switch (target.state) {
      case ActiveTreeState.near:
        primaryColor = const Color(0xFFFFD600); // Vibrant Gold / Amber for NEAR capture zone
        glowColor = const Color(0x66FFD600);
        break;
      case ActiveTreeState.approaching:
      case ActiveTreeState.tracking:
        primaryColor = const Color(0xFF00E676); // Vibrant Green for CONFIRMED / APPROACHING
        glowColor = const Color(0x4400E676);
        break;
      case ActiveTreeState.newCandidate:
        primaryColor = const Color(0xFF00E5FF); // Bright Cyan for NEW
        glowColor = const Color(0x3300E5FF);
        break;
      case ActiveTreeState.passed:
      case ActiveTreeState.counted:
        primaryColor = const Color(0xFF76FF03); // Bright Lime for COUNTED
        glowColor = const Color(0x6676FF03);
        break;
      case ActiveTreeState.duplicate:
        primaryColor = const Color(0xFFFF5252); // Red for DUPLICATE
        glowColor = const Color(0x33FF5252);
        break;
    }

    // Outer glow for target clarity
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..color = glowColor;

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      glowPaint,
    );

    // Main bounding box
    final boxPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = primaryColor;

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      boxPaint,
    );

    // Draw Corner Brackets for premium viewfinder look
    _drawCornerBrackets(canvas, rect, primaryColor);

    // Label Badge (PALM BASE | 83% | T-017 | NEAR)
    final sideLabel = target.side == TreeSide.left ? 'LEFT' : 'RIGHT';
    final distLabel = '${target.estimatedDistance.toStringAsFixed(1)}m';
    final labelText = '${target.treeId} $sideLabel • ${(target.confidence * 100).toStringAsFixed(0)}% • ${target.stateLabel} ($distLabel)';

    final textSpan = TextSpan(
      text: labelText,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.5,
      ),
    );

    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
    )..layout();

    final badgeHeight = textPainter.height + 6;
    final badgeWidth = textPainter.width + 12;

    final double badgeTop = (top - badgeHeight - 4).clamp(8.0, size.height - badgeHeight - 8);
    final double badgeLeft = left.clamp(8.0, size.width - badgeWidth - 8);
    final labelBgRect = Rect.fromLTWH(badgeLeft, badgeTop, badgeWidth, badgeHeight);

    final bgPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xEE101820);

    final bgBorderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = primaryColor;

    canvas.drawRRect(
      RRect.fromRectAndRadius(labelBgRect, const Radius.circular(4)),
      bgPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(labelBgRect, const Radius.circular(4)),
      bgBorderPaint,
    );

    textPainter.paint(
      canvas,
      Offset(labelBgRect.left + 6, labelBgRect.top + 3),
    );
  }

  void _drawCornerBrackets(Canvas canvas, Rect rect, Color color) {
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.square
      ..color = color;

    const double len = 12.0;

    // Top-Left
    canvas.drawLine(Offset(rect.left, rect.top + len), Offset(rect.left, rect.top), bracketPaint);
    canvas.drawLine(Offset(rect.left, rect.top), Offset(rect.left + len, rect.top), bracketPaint);

    // Top-Right
    canvas.drawLine(Offset(rect.right - len, rect.top), Offset(rect.right, rect.top), bracketPaint);
    canvas.drawLine(Offset(rect.right, rect.top), Offset(rect.right, rect.top + len), bracketPaint);

    // Bottom-Left
    canvas.drawLine(Offset(rect.left, rect.bottom - len), Offset(rect.left, rect.bottom), bracketPaint);
    canvas.drawLine(Offset(rect.left, rect.bottom), Offset(rect.left + len, rect.bottom), bracketPaint);

    // Bottom-Right
    canvas.drawLine(Offset(rect.right - len, rect.bottom), Offset(rect.right, rect.bottom), bracketPaint);
    canvas.drawLine(Offset(rect.right, rect.bottom), Offset(rect.right, rect.bottom - len), bracketPaint);
  }

  @override
  bool shouldRepaint(covariant DetectionOverlayPainter oldDelegate) {
    return oldDelegate.leftTarget != leftTarget ||
        oldDelegate.rightTarget != rightTarget ||
        oldDelegate.showRawDebug != showRawDebug ||
        oldDelegate.rawBoxes != rawBoxes ||
        oldDelegate.trackedObjects != trackedObjects ||
        oldDelegate.previewSize != previewSize;
  }
}

