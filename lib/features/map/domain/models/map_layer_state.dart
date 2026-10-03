class MapLayerState {
  // Base map
  final bool showBaseMap;
  final double baseMapOpacity;

  // GPS / Live Overlays
  final bool showCurrentPosition;
  final bool showAccuracyCircle;
  final bool showHeadingCone;

  // Tracks
  final bool showActiveTrack;
  final bool showViewedTrack;

  // Features / Marks
  final bool showWaypoints;
  final bool showFieldMarkings;
  final bool showGeoPhotosBadge;
  final bool showImportedVectors;
  final bool showLines;
  final bool showAreas;
  final bool showGeoJson;
  final bool showFeatureLabels;

  // Terrain (Phase 7)
  final bool showContour5m;
  final bool showContour10m;
  final double contourOpacity;
  final bool showHillshade;
  final double hillshadeOpacity;

  // Backward compatibility alias for showContour
  bool get showContour => showContour5m || showContour10m;

  const MapLayerState({
    this.showBaseMap = true,
    this.baseMapOpacity = 1.0,
    this.showCurrentPosition = true,
    this.showAccuracyCircle = true,
    this.showHeadingCone = true,
    this.showActiveTrack = true,
    this.showViewedTrack = true,
    this.showWaypoints = true,
    this.showFieldMarkings = true,
    this.showGeoPhotosBadge = true,
    this.showImportedVectors = true,
    this.showLines = true,
    this.showAreas = true,
    this.showGeoJson = true,
    this.showFeatureLabels = true,
    this.showContour5m = false,
    this.showContour10m = false,
    this.contourOpacity = 0.8,
    this.showHillshade = false,
    this.hillshadeOpacity = 0.6,
  });

  MapLayerState copyWith({
    bool? showBaseMap,
    double? baseMapOpacity,
    bool? showCurrentPosition,
    bool? showAccuracyCircle,
    bool? showHeadingCone,
    bool? showActiveTrack,
    bool? showViewedTrack,
    bool? showWaypoints,
    bool? showFieldMarkings,
    bool? showGeoPhotosBadge,
    bool? showImportedVectors,
    bool? showLines,
    bool? showAreas,
    bool? showGeoJson,
    bool? showFeatureLabels,
    bool? showContour5m,
    bool? showContour10m,
    double? contourOpacity,
    bool? showHillshade,
    double? hillshadeOpacity,
    // Alias helper for legacy call
    bool? showContour,
  }) {
    final effective5m = showContour5m ?? showContour ?? this.showContour5m;
    return MapLayerState(
      showBaseMap: showBaseMap ?? this.showBaseMap,
      baseMapOpacity: baseMapOpacity ?? this.baseMapOpacity,
      showCurrentPosition: showCurrentPosition ?? this.showCurrentPosition,
      showAccuracyCircle: showAccuracyCircle ?? this.showAccuracyCircle,
      showHeadingCone: showHeadingCone ?? this.showHeadingCone,
      showActiveTrack: showActiveTrack ?? this.showActiveTrack,
      showViewedTrack: showViewedTrack ?? this.showViewedTrack,
      showWaypoints: showWaypoints ?? this.showWaypoints,
      showFieldMarkings: showFieldMarkings ?? this.showFieldMarkings,
      showGeoPhotosBadge: showGeoPhotosBadge ?? this.showGeoPhotosBadge,
      showImportedVectors: showImportedVectors ?? this.showImportedVectors,
      showLines: showLines ?? this.showLines,
      showAreas: showAreas ?? this.showAreas,
      showGeoJson: showGeoJson ?? this.showGeoJson,
      showFeatureLabels: showFeatureLabels ?? this.showFeatureLabels,
      showContour5m: effective5m,
      showContour10m: showContour10m ?? this.showContour10m,
      contourOpacity: contourOpacity ?? this.contourOpacity,
      showHillshade: showHillshade ?? this.showHillshade,
      hillshadeOpacity: hillshadeOpacity ?? this.hillshadeOpacity,
    );
  }
}
