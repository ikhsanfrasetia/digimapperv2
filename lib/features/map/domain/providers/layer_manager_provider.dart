import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/map_layer_state.dart';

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
    );
  }

  void resetDefaults() {
    state = const MapLayerState();
  }
}

final layerManagerProvider = StateNotifierProvider<LayerManagerNotifier, MapLayerState>(
  (ref) => LayerManagerNotifier(),
);
