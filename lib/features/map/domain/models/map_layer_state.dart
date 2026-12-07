/// Identifies a vector/track item category controlled by selective per-item
/// visibility in [MapLayerState].
enum LayerItemType {
  fieldMarking,
  waypoint,
  line,
  area,
  track,
}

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

  // Selective Per-Item Visibility (Multi-Layer Checklist View)
  final bool useSelectiveFilter;
  final Set<int> visibleFieldMarkingIds;
  final Set<int> visibleWaypointIds;
  final Set<int> visibleLineIds;
  final Set<int> visibleAreaIds;
  final Set<int> visibleTrackIds;

  // Backward compatibility alias for showContour
  bool get showContour => showContour5m || showContour10m;

  /// Total number of checked native vector & track items across all categories.
  int get selectiveItemCount =>
      visibleFieldMarkingIds.length +
      visibleWaypointIds.length +
      visibleLineIds.length +
      visibleAreaIds.length +
      visibleTrackIds.length;

  bool get hasAnySelectiveItems => selectiveItemCount > 0;

  Set<int> idsForType(LayerItemType type) {
    switch (type) {
      case LayerItemType.fieldMarking:
        return visibleFieldMarkingIds;
      case LayerItemType.waypoint:
        return visibleWaypointIds;
      case LayerItemType.line:
        return visibleLineIds;
      case LayerItemType.area:
        return visibleAreaIds;
      case LayerItemType.track:
        return visibleTrackIds;
    }
  }

  /// Whether [id] is explicitly checked in the checklist UI.
  bool isItemChecked(LayerItemType type, int? id) =>
      id != null && idsForType(type).contains(id);

  /// Whether an item of [type] with [id] should be rendered on the map.
  bool shouldRenderItem(LayerItemType type, int? id) {
    switch (type) {
      case LayerItemType.fieldMarking:
        return showFieldMarkings &&
            (!useSelectiveFilter || (id != null && visibleFieldMarkingIds.contains(id)));
      case LayerItemType.waypoint:
        return showWaypoints &&
            (!useSelectiveFilter || (id != null && visibleWaypointIds.contains(id)));
      case LayerItemType.line:
        return showLines &&
            (!useSelectiveFilter || (id != null && visibleLineIds.contains(id)));
      case LayerItemType.area:
        return showAreas &&
            (!useSelectiveFilter || (id != null && visibleAreaIds.contains(id)));
      case LayerItemType.track:
        return showViewedTrack && (id != null && visibleTrackIds.contains(id));
    }
  }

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
    this.useSelectiveFilter = false,
    this.visibleFieldMarkingIds = const {},
    this.visibleWaypointIds = const {},
    this.visibleLineIds = const {},
    this.visibleAreaIds = const {},
    this.visibleTrackIds = const {},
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
    bool? useSelectiveFilter,
    Set<int>? visibleFieldMarkingIds,
    Set<int>? visibleWaypointIds,
    Set<int>? visibleLineIds,
    Set<int>? visibleAreaIds,
    Set<int>? visibleTrackIds,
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
      useSelectiveFilter: useSelectiveFilter ?? this.useSelectiveFilter,
      visibleFieldMarkingIds: visibleFieldMarkingIds ?? this.visibleFieldMarkingIds,
      visibleWaypointIds: visibleWaypointIds ?? this.visibleWaypointIds,
      visibleLineIds: visibleLineIds ?? this.visibleLineIds,
      visibleAreaIds: visibleAreaIds ?? this.visibleAreaIds,
      visibleTrackIds: visibleTrackIds ?? this.visibleTrackIds,
    );
  }
}
