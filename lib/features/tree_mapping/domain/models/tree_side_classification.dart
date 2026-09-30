/// Tree side classification for left/right palm row detection.

enum TreeSide { left, center, right }

/// Configurable parameters for left/right classification.
class TreeSideConfig {
  final double leftBoundary;
  final double rightBoundary;

  const TreeSideConfig({
    this.leftBoundary = 0.45,
    this.rightBoundary = 0.55,
  });
}

/// Classifies a detection's horizontal position relative to image center.
TreeSide classifyTreeSide(double normalizedCenterX, TreeSideConfig config) {
  if (normalizedCenterX < config.leftBoundary) return TreeSide.left;
  if (normalizedCenterX > config.rightBoundary) return TreeSide.right;
  return TreeSide.center;
}
