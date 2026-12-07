import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/map_layer_state.dart';

/// Request emitted from DataHub / Inspector / LayerManager to fit the MapScreen
/// camera onto specific bounds (single feature or combined multi-layer bounds).
class MapFocusRequest {
  final int serial;
  final LatLngBounds bounds;
  final double maxZoom;

  const MapFocusRequest({
    required this.serial,
    required this.bounds,
    this.maxZoom = 18.0,
  });
}

final mapFocusRequestProvider = StateProvider<MapFocusRequest?>((ref) => null);

void triggerMapFocusBounds(
  WidgetRef ref,
  LatLngBounds bounds, {
  double maxZoom = 18.0,
}) {
  final nextSerial = (ref.read(mapFocusRequestProvider)?.serial ?? 0) + 1;
  ref.read(mapFocusRequestProvider.notifier).state = MapFocusRequest(
    serial: nextSerial,
    bounds: bounds,
    maxZoom: maxZoom,
  );
}

class LayerManagerNotifier extends StateNotifier<MapLayerState> {
  LayerManagerNotifier() : super(const MapLayerState());

  void toggleBaseMap() {
    state = state.copyWith(showBaseMap: !state.showBaseMap);
  }

  void setBaseMapOpacity(double opacity) {
    state = state.copyWith(baseMapOpacity: opacity.clamp(0.1, 1.0));
  }

  void toggleCurrentPosition() {
    state = state.copyWith(showCurrentPosition: !state.showCurrentPosition);
  }

  void toggleAccuracyCircle() {
    state = state.copyWith(showAccuracyCircle: !state.showAccuracyCircle);
  }

  void toggleHeadingCone() {
    state = state.copyWith(showHeadingCone: !state.showHeadingCone);
  }

  void toggleActiveTrack() {
    state = state.copyWith(showActiveTrack: !state.showActiveTrack);
  }

  void toggleViewedTrack() {
    state = state.copyWith(showViewedTrack: !state.showViewedTrack);
  }

  void toggleWaypoints() {
    state = state.copyWith(showWaypoints: !state.showWaypoints);
  }

  void toggleFieldMarkings() {
    state = state.copyWith(showFieldMarkings: !state.showFieldMarkings);
  }

  void toggleGeoPhotosBadge() {
    state = state.copyWith(showGeoPhotosBadge: !state.showGeoPhotosBadge);
  }

  void toggleImportedVectors() {
    state = state.copyWith(showImportedVectors: !state.showImportedVectors);
  }

  void toggleLines() {
    state = state.copyWith(showLines: !state.showLines);
  }

  void toggleAreas() {
    state = state.copyWith(showAreas: !state.showAreas);
  }

  void toggleGeoJson() {
    state = state.copyWith(showGeoJson: !state.showGeoJson);
  }

  void toggleFeatureLabels() {
    state = state.copyWith(showFeatureLabels: !state.showFeatureLabels);
  }

  void toggleContour5m() {
    state = state.copyWith(showContour5m: !state.showContour5m);
  }

  void toggleContour10m() {
    state = state.copyWith(showContour10m: !state.showContour10m);
  }

  void toggleContour() {
    // Toggles 5m contour by default for backward compatibility
    state = state.copyWith(showContour5m: !state.showContour5m);
  }

  /// Shows or hides the contour line layer. The layer has a single switch;
  /// the 5 m / 10 m flags are kept only so existing state stays compatible.
  void setContour(bool visible) {
    state = state.copyWith(showContour5m: visible, showContour10m: false);
  }

  void setContourOpacity(double opacity) {
    state = state.copyWith(contourOpacity: opacity.clamp(0.1, 1.0));
  }

  void toggleHillshade() {
    state = state.copyWith(showHillshade: !state.showHillshade);
  }

  void setHillshadeOpacity(double opacity) {
    state = state.copyWith(hillshadeOpacity: opacity.clamp(0.1, 1.0));
  }

  /// Toggles visibility of a single item in [type] and enables selective
  /// filtering. Checking an item automatically turns on its parent category.
  void toggleItem(LayerItemType type, int id) {
    final current = Set<int>.from(state.idsForType(type));
    final isAdding = !current.contains(id);
    if (isAdding) {
      current.add(id);
    } else {
      current.remove(id);
    }
    state = _withCategoryIds(
      state.copyWith(useSelectiveFilter: true),
      type,
      Set<int>.unmodifiable(current),
      enableParentCategory: isAdding,
    );
  }

  /// Turns off all other overlay items/categories and activates ONLY [id] in
  /// [type]. Used by single-item "Lihat di Peta" actions.
  void focusExclusiveItem(LayerItemType type, int id) {
    final exclusive = <int>{id};
    state = state.copyWith(
      useSelectiveFilter: true,
      visibleFieldMarkingIds: type == LayerItemType.fieldMarking ? exclusive : const {},
      visibleWaypointIds: type == LayerItemType.waypoint ? exclusive : const {},
      visibleLineIds: type == LayerItemType.line ? exclusive : const {},
      visibleAreaIds: type == LayerItemType.area ? exclusive : const {},
      visibleTrackIds: type == LayerItemType.track ? exclusive : const {},
      showFieldMarkings: type == LayerItemType.fieldMarking,
      showWaypoints: type == LayerItemType.waypoint,
      showLines: type == LayerItemType.line,
      showAreas: type == LayerItemType.area,
      showViewedTrack: type == LayerItemType.track,
      showImportedVectors: false,
      showGeoJson: false,
      showContour5m: false,
      showContour10m: false,
      showHillshade: false,
    );
  }

  /// Checks all [ids] in [type], enables selective filtering, and turns on the
  /// parent category toggle.
  void selectAllInCategory(LayerItemType type, Iterable<int> ids) {
    final nextIds = Set<int>.unmodifiable(ids);
    state = _withCategoryIds(
      state.copyWith(useSelectiveFilter: true),
      type,
      nextIds,
      enableParentCategory: true,
    );
  }

  /// Clears all checked items in [type] without altering other categories.
  void clearCategory(LayerItemType type) {
    state = _withCategoryIds(
      state,
      type,
      const {},
      enableParentCategory: false,
    );
  }

  /// Ensures imported vector/GeoPDF layers can render alongside selective items.
  void enableImportedOverlays() {
    if (!state.showImportedVectors || !state.showGeoJson) {
      state = state.copyWith(
        showImportedVectors: true,
        showGeoJson: true,
      );
    }
  }

  /// Clears all selective item checkmarks and returns to unfiltered rendering.
  void clearAllSelections() {
    state = state.copyWith(
      useSelectiveFilter: false,
      visibleFieldMarkingIds: const {},
      visibleWaypointIds: const {},
      visibleLineIds: const {},
      visibleAreaIds: const {},
      visibleTrackIds: const {},
      showFieldMarkings: true,
      showWaypoints: true,
      showLines: true,
      showAreas: true,
      showViewedTrack: true,
      showImportedVectors: true,
      showGeoJson: true,
    );
  }

  MapLayerState _withCategoryIds(
    MapLayerState base,
    LayerItemType type,
    Set<int> ids, {
    required bool enableParentCategory,
  }) {
    switch (type) {
      case LayerItemType.fieldMarking:
        return base.copyWith(
          visibleFieldMarkingIds: ids,
          showFieldMarkings: enableParentCategory ? true : base.showFieldMarkings,
        );
      case LayerItemType.waypoint:
        return base.copyWith(
          visibleWaypointIds: ids,
          showWaypoints: enableParentCategory ? true : base.showWaypoints,
        );
      case LayerItemType.line:
        return base.copyWith(
          visibleLineIds: ids,
          showLines: enableParentCategory ? true : base.showLines,
        );
      case LayerItemType.area:
        return base.copyWith(
          visibleAreaIds: ids,
          showAreas: enableParentCategory ? true : base.showAreas,
        );
      case LayerItemType.track:
        return base.copyWith(
          visibleTrackIds: ids,
          showViewedTrack: enableParentCategory ? true : base.showViewedTrack,
        );
    }
  }

  /// Hides every data overlay (saved points, lines, polygons, imports, viewed
  /// track, terrain) for the "clear canvas" button. The basemap, the GPS
  /// position and a track being recorded stay visible. Nothing is deleted.
  void hideDataOverlays() {
    state = state.copyWith(
      showWaypoints: false,
      showFieldMarkings: false,
      showGeoPhotosBadge: false,
      showImportedVectors: false,
      showLines: false,
      showAreas: false,
      showGeoJson: false,
      showFeatureLabels: false,
      showViewedTrack: false,
      showContour5m: false,
      showContour10m: false,
      showHillshade: false,
      useSelectiveFilter: false,
      visibleFieldMarkingIds: const {},
      visibleWaypointIds: const {},
      visibleLineIds: const {},
      visibleAreaIds: const {},
      visibleTrackIds: const {},
    );
  }

  /// Puts the overlays hidden by [hideDataOverlays] back as they were in
  /// [previous]. Other settings (basemap, opacity, GPS layers) are kept.
  void restoreDataOverlays(MapLayerState previous) {
    state = state.copyWith(
      showWaypoints: previous.showWaypoints,
      showFieldMarkings: previous.showFieldMarkings,
      showGeoPhotosBadge: previous.showGeoPhotosBadge,
      showImportedVectors: previous.showImportedVectors,
      showLines: previous.showLines,
      showAreas: previous.showAreas,
      showGeoJson: previous.showGeoJson,
      showFeatureLabels: previous.showFeatureLabels,
      showViewedTrack: previous.showViewedTrack,
      showContour5m: previous.showContour5m,
      showContour10m: previous.showContour10m,
      showHillshade: previous.showHillshade,
      useSelectiveFilter: previous.useSelectiveFilter,
      visibleFieldMarkingIds: previous.visibleFieldMarkingIds,
      visibleWaypointIds: previous.visibleWaypointIds,
      visibleLineIds: previous.visibleLineIds,
      visibleAreaIds: previous.visibleAreaIds,
      visibleTrackIds: previous.visibleTrackIds,
    );
  }

  void resetDefaults() {
    state = const MapLayerState();
  }
}

final layerManagerProvider = StateNotifierProvider<LayerManagerNotifier, MapLayerState>(
  (ref) => LayerManagerNotifier(),
);
