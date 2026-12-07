import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../services/project_file_import.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/presentation/widgets/map_top_bar.dart';
import 'package:geotrack/features/map/presentation/widgets/map_compass_button.dart';
import 'package:geotrack/features/map/presentation/widgets/map_bottom_action_bar.dart';
import 'package:geotrack/features/map/presentation/widgets/current_location_marker.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';
import 'package:geotrack/features/map/domain/models/map_orientation_mode.dart';
import 'package:geotrack/features/map/domain/providers/map_orientation_provider.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/services/track_quality_engine.dart';
import 'package:geotrack/features/tracking/presentation/widgets/track_direction_layer.dart';
import 'package:geotrack/features/tracking/presentation/widgets/track_detail_sheet.dart';
import 'package:geotrack/features/tracking/domain/services/imported_track_builder.dart';
import 'package:geotrack/features/tracking/domain/services/track_segmenter.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/markers/presentation/widgets/quick_mark_dialog.dart';
import 'package:geotrack/features/markers/presentation/widgets/waypoint_dialog.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/presentation/widgets/measurement_hud.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';
import 'package:geotrack/features/navigation/presentation/widgets/navigation_hud.dart';
import 'package:geotrack/features/navigation/presentation/widgets/coordinate_navigation_dialog.dart';
import 'package:geotrack/features/gis/domain/models/polygon_marking_state.dart';
import 'package:geotrack/features/gis/domain/providers/polygon_marking_provider.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/gis/domain/services/geometry_hit_tester.dart';
import 'package:geotrack/features/gis/presentation/widgets/feature_inspector_sheet.dart';
import 'package:geotrack/features/gis/presentation/widgets/unified_feature_inspector_sheet.dart';
import 'package:geotrack/features/gis/presentation/widgets/geometry_editor_toolbar.dart';
import 'package:geotrack/features/gis/domain/services/spatial_snap_engine.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/presentation/widgets/polygon_marking_hud.dart';
import 'package:geotrack/features/map/presentation/widgets/layer_manager_sheet.dart';
import 'package:geotrack/features/map/presentation/widgets/contour_layers.dart';
import 'package:geotrack/features/map/domain/providers/contour_provider.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/markers/presentation/widgets/location_picker_hud.dart';
import 'package:geotrack/features/gis/domain/services/geojson_service.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';

final mapReaderProvider = Provider<MBTilesReader?>((ref) {
  final basemap = ref.watch(basemapProvider);
  return basemap.isOffline ? basemap.reader : null;
});
final vectorFeaturesProvider = StateProvider<MapVectorFeatures>(
  (ref) => MapVectorFeatures.empty(),
);

final currentLocationProvider = StreamProvider<Position>((ref) async* {
  final lastPosition = await Geolocator.getLastKnownPosition();
  if (lastPosition != null) {
    yield lastPosition;
  }

  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    ),
  );
});

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _mapKey = GlobalKey();
  final MapController _mapController = MapController();
  bool _firstFocusDone = false;

  /// Layer visibility before the "clear canvas" button hid the overlays;
  /// null while the overlays are shown.
  MapLayerState? _layersBeforeClear;
  bool get _canvasCleared => _layersBeforeClear != null;
  AnimationController? _cameraAnimController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraAnimController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final tracking = ref.read(trackingStatsProvider);
      if (tracking.status != TrackingStatus.idle || tracking.trackId != null) {
        ref.read(trackingStatsProvider.notifier).resyncPointsFromDatabase();
      }
    }
  }

  void _animatedMapMove(LatLng destLocation, double destZoom, {double? destRotation}) {
    _cameraAnimController?.dispose();
    final camera = _mapController.camera;
    final latTween = Tween<double>(begin: camera.center.latitude, end: destLocation.latitude);
    final lngTween = Tween<double>(begin: camera.center.longitude, end: destLocation.longitude);
    final zoomTween = Tween<double>(begin: camera.zoom, end: destZoom);
    final rotTween = destRotation != null ? Tween<double>(begin: camera.rotation, end: destRotation) : null;

    final controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _cameraAnimController = controller;

    final animation = CurvedAnimation(parent: controller, curve: Curves.easeOutQuad);
    controller.addListener(() {
      final currentCenter = LatLng(latTween.evaluate(animation), lngTween.evaluate(animation));
      final currentZoom = zoomTween.evaluate(animation);
      if (rotTween != null) {
        _mapController.moveAndRotate(currentCenter, currentZoom, rotTween.evaluate(animation));
      } else {
        _mapController.move(currentCenter, currentZoom);
      }
    });

    controller.forward();
  }

  void _showMapContextMenu(LatLng point) {
    final measurement = ref.read(measurementProvider);
    if (measurement.isActive) return;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_location, color: Colors.amberAccent),
              title: const Text('Create Field Mark here'),
              subtitle: Text('${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'),
              onTap: () async {
                Navigator.pop(ctx);
                final activeTrack = ref.read(trackingStatsProvider);
                final result = await QuickMarkDialog.show(
                  context,
                  latitude: point.latitude,
                  longitude: point.longitude,
                  trackId: activeTrack.isRecording ? activeTrack.trackId : null,
                );
                if (result != null && mounted) {
                  ref.invalidate(fieldMarkingsProvider);
                  final photoCountText = result.photoCount > 0
                      ? ' with ${result.photoCount} photo${result.photoCount > 1 ? "s" : ""}'
                      : '';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Field Mark "${result.title}" saved$photoCountText'),
                      duration: const Duration(seconds: 2),
                      backgroundColor: Colors.green[800],
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.flag, color: Colors.greenAccent),
              title: const Text('Create Waypoint here'),
              subtitle: Text('${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'),
              onTap: () async {
                Navigator.pop(ctx);
                final result = await WaypointDialog.show(
                  context,
                  latitude: point.latitude,
                  longitude: point.longitude,
                );
                if (result != null && mounted) {
                  ref.invalidate(waypointsProvider);
                  final photoCountText = result.photoCount > 0 ? ' dengan ${result.photoCount} foto' : '';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Waypoint "${result.name}" berhasil disimpan$photoCountText'),
                      backgroundColor: const Color(0xFF059669),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.navigation, color: Colors.tealAccent),
              title: const Text('Navigate to Here'),
              subtitle: Text('${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'),
              onTap: () {
                Navigator.pop(ctx);
                final target = NavigationTarget.fromCoordinate(point);
                ref.read(navigationSessionProvider.notifier).startNavigation(target);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Starting navigation to selected coordinate'), backgroundColor: Colors.teal),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.straighten, color: Colors.tealAccent),
              title: const Text('Measure Distance from here'),
              onTap: () {
                Navigator.pop(ctx);
                ref.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
                ref.read(measurementProvider.notifier).addPoint(point);
              },
            ),
            ListTile(
              leading: const Icon(Icons.square_foot, color: Colors.tealAccent),
              title: const Text('Measure Area from here'),
              onTap: () {
                Navigator.pop(ctx);
                ref.read(measurementProvider.notifier).startMode(MeasurementMode.area);
                ref.read(measurementProvider.notifier).addPoint(point);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _locateUser() {
    final pos = ref.read(currentLocationProvider).valueOrNull;
    if (pos != null) {
      _animatedMapMove(LatLng(pos.latitude, pos.longitude), 16.0);
      ref.read(isFollowingUserProvider.notifier).state = true;
    }
  }

  void _resetToNorthUp() {
    ref.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.northUp;
    ref.read(mapRotationDegreesProvider.notifier).state = 0.0;
    _mapController.rotate(0.0);
  }

  void _setOrientationMode(MapOrientationMode mode) {
    ref.read(mapOrientationModeProvider.notifier).state = mode;
    if (mode == MapOrientationMode.northUp) {
      _resetToNorthUp();
    }
  }

  /// Toggle: the first press resets the view and hides the data overlays
  /// (nothing is deleted); the next press shows them again.
  void _resetCanvasView() {
    final layerNotifier = ref.read(layerManagerProvider.notifier);

    if (_canvasCleared) {
      layerNotifier.restoreDataOverlays(_layersBeforeClear!);
      setState(() => _layersBeforeClear = null);
      _showCanvasSnack('Layer ditampilkan kembali');
      return;
    }

    // 1. Clear temporary presentation selections & tools
    ref.read(selectedTrackProvider.notifier).state = null;

    if (ref.read(measurementProvider).isActive) {
      ref.read(measurementProvider.notifier).stop();
    }
    if (ref.read(polygonMarkingProvider).isActive) {
      ref.read(polygonMarkingProvider.notifier).cancel();
    }
    if (ref.read(geometryEditorProvider).isActive) {
      ref.read(geometryEditorProvider.notifier).cancel();
    }
    if (ref.read(locationPickerProvider).isActive) {
      ref.read(locationPickerProvider.notifier).cancel();
    }

    // 2. Hide saved points, lines, polygons, imported layers and terrain
    final before = ref.read(layerManagerProvider);
    layerNotifier.hideDataOverlays();
    setState(() => _layersBeforeClear = before);

    // 3. Reset map orientation mode and rotation to initial state
    _resetToNorthUp();
    ref.read(isFollowingUserProvider.notifier).state = true;

    // 4. Move camera to initial state: current GPS location (zoom 16.0) or default project center (zoom 15.0)
    final currentPos = ref.read(currentLocationProvider).valueOrNull;
    if (currentPos != null) {
      _animatedMapMove(LatLng(currentPos.latitude, currentPos.longitude), 16.0, destRotation: 0.0);
    } else {
      _animatedMapMove(const LatLng(3.5951, 98.6722), 15.0, destRotation: 0.0);
    }

    _showCanvasSnack('Canvas dibersihkan. Tekan lagi untuk menampilkan layer.');
  }

  void _showCanvasSnack(String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _fitTrackBounds(List<TrackPoint> points) {
    final valid = points.where((p) => p.isValidCoordinate).toList();
    if (valid.isEmpty) return;

    final bounds = LatLngBounds.fromPoints(
      valid.map((p) => LatLng(p.latitude, p.longitude)).toList(),
    );
    _fitToBounds(bounds);
  }

  /// Moves the map to an imported layer (after import, or from the layer
  /// sheet's Zoom button).
  void _zoomToImportedLayer(ImportedMapLayer layer) {
    final bounds = layer.bounds;
    if (bounds == null) return;
    _fitToBounds(bounds);
  }

  /// Fits the map to [bounds] and stops following the user, otherwise the
  /// next GPS fix would pull the map back.
  void _fitToBounds(LatLngBounds bounds, {double maxZoom = 18}) {
    _firstFocusDone = true;
    _cameraAnimController?.stop();
    ref.read(isFollowingUserProvider.notifier).state = false;

    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(50),
          // A layer with a single point would otherwise zoom in all the way.
          maxZoom: maxZoom,
        ),
      );
    } catch (e) {
      debugPrint('[MAP] fit to bounds failed: $e');
    }
  }

  /// Online basemap: plain OpenStreetMap TileLayer, identical to the reference app.
  Widget _buildOnlineBasemapLayer(BasemapState basemap) {
    return TileLayer(
      urlTemplate:
          // 'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png',
          // 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png',
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      // 'https://a.tile.openstreetmap.fr/osmfr/{z}/{x}/{y}.png',
      subdomains: ['a', 'b', 'c', 'd'],
      userAgentPackageName: 'com.ichsan.geotrack',
    );
  }

  double _calculateSidebarTopOffset({
    required bool isPolygonMarking,
    required bool isMeasuring,
    required bool isNavigating,
    required bool isGeometryEditing,
    required bool isLocationPicking,
    required bool isNarrow,
  }) {
    // Explicit priority order for operational HUD overlays
    if (isPolygonMarking) return 280;
    if (isMeasuring) return 220;
    if (isNavigating) return 220;
    if (isGeometryEditing) return 170;
    if (isLocationPicking) return 145;
    return isNarrow ? 112 : 76;
  }

  Future<void> _pickMap() async {
    final result = await pickProjectFile(context, ref);
    if (result != null &&
        mounted &&
        ref.read(activeProjectProvider).valueOrNull?.id == result.project.id &&
        result.layer != null) {
      _zoomToImportedLayer(result.layer!);
    }
  }

  /// Builds contour lines for the map area currently on screen.
  ///
  /// Without [force] nothing is requested when the lines already on the map
  /// cover the centre of the view, so switching the layer off and on again
  /// does not spend elevation requests.
  void _buildContoursForView({bool force = false}) {
    try {
      final camera = _mapController.camera;
      final bounds = camera.visibleBounds;
      final contour = ref.read(contourProvider);
      if (!force &&
          contour.hasLines &&
          contour.covers(camera.center.latitude, camera.center.longitude)) {
        return;
      }
      ref.read(contourProvider.notifier).buildForView(
            south: bounds.south,
            north: bounds.north,
            west: bounds.west,
            east: bounds.east,
          );
    } catch (e) {
      // The map camera is not available before the first layout.
      debugPrint('[CONTOUR] map view not ready: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final basemap = ref.watch(basemapProvider);
    final importedLayersRaw = ref.watch(importedLayersProvider).valueOrNull ?? const <ImportedMapLayer>[];
    final importedLayers = (List<ImportedMapLayer>.from(importedLayersRaw))..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final viewedTrack = ref.watch(selectedTrackProvider);
    final activeTrack = ref.watch(trackingStatsProvider);
    final activeEvents = ref.watch(activeTrackEventsProvider).valueOrNull ?? const <TrackEvent>[];
    final activeSplit = TrackSegmenter.split(activeTrack.cleanPoints, events: activeEvents);
    final liveFix = ref.watch(currentLocationProvider).valueOrNull;
    List<LatLng>? activeTail;
    if (liveFix != null && activeTrack.isRecording && activeTrack.cleanPoints.isNotEmpty) {
      // Live tail from the last recorded point to the current position,
      // unless that hop itself is a GPS gap.
      final lastPoint = activeTrack.cleanPoints.last;
      final here = TrackPoint(latitude: liveFix.latitude, longitude: liveFix.longitude, timestamp: DateTime.now());
      if ((lastPoint.latitude != here.latitude || lastPoint.longitude != here.longitude) &&
          !TrackSegmenter.isGap(lastPoint, here, hasTime: true)) {
        activeTail = [LatLng(lastPoint.latitude, lastPoint.longitude), LatLng(here.latitude, here.longitude)];
      }
    }
    final layerState = ref.watch(layerManagerProvider);
    final multiTrackPalette = const <Color>[
      Colors.orangeAccent,
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFF0EA5E9),
      Color(0xFF10B981),
    ];
    final List<Track> renderedTracks = <Track>[];
    final Set<int> renderedTrackIds = <int>{};
    for (final trackId in layerState.visibleTrackIds) {
      final geom = ref.watch(trackGeometryProvider(trackId)).valueOrNull;
      if (geom != null && geom.points.length >= 2) {
        renderedTracks.add(geom.toPopulatedTrack());
        renderedTrackIds.add(trackId);
      }
    }
    if (viewedTrack != null &&
        viewedTrack.points.length >= 2 &&
        (!layerState.useSelectiveFilter ||
            viewedTrack.isImported ||
            (viewedTrack.id != null && layerState.visibleTrackIds.contains(viewedTrack.id))) &&
        (viewedTrack.id == null || !renderedTrackIds.contains(viewedTrack.id))) {
      renderedTracks.add(viewedTrack);
      if (viewedTrack.id != null) renderedTrackIds.add(viewedTrack.id!);
    }
    final renderedTrackSplits = <({Track track, TrackSegments split, List<LatLng> line})>[
      for (final t in renderedTracks)
        () {
          final split = TrackSegmenter.split(
            t.isImported
                ? t.points.where((p) => p.isValidCoordinate).toList()
                : TrackQualityEngine.instance.cleanPoints(t.points),
            events: t.events,
          );
          final line = [for (final l in split.lines) ...l];
          return (track: t, split: split, line: line);
        }(),
    ].where((entry) => entry.line.length >= 2).toList();
    final orientationMode = ref.watch(mapOrientationModeProvider);
    final isFollowing = ref.watch(isFollowingUserProvider);
    final currentLocationAsync = ref.watch(currentLocationProvider);
    final compassHeading = ref.watch(deviceCompassHeadingProvider).valueOrNull ?? 0.0;
    final measurementState = ref.watch(measurementProvider);
    final polygonMarking = ref.watch(polygonMarkingProvider);
    final geometryEditor = ref.watch(geometryEditorProvider);
    final linesAsync = ref.watch(linesProvider);
    final areasAsync = ref.watch(areasProvider);
    final visibleLines = (linesAsync.valueOrNull ?? const <LineFeature>[])
        .where((l) => layerState.shouldRenderItem(LayerItemType.line, l.id))
        .toList();
    final visibleAreas = (areasAsync.valueOrNull ?? const <PolygonFeature>[])
        .where((a) => layerState.shouldRenderItem(LayerItemType.area, a.id))
        .toList();
    final navSession = ref.watch(navigationSessionProvider);
    final locationPicker = ref.watch(locationPickerProvider);

    // Reactively update map camera rotation & position and feed navigation engine
    ref.listen(currentLocationProvider, (previous, next) {
      final pos = next.valueOrNull;
      if (pos == null) return;

      final currentLatLng = LatLng(pos.latitude, pos.longitude);

      // Feed offline navigation engine seamlessly without second GPS stream
      final effectiveHeading = pos.speed >= 0.8 && pos.heading >= 0 ? pos.heading : compassHeading;
      ref.read(navigationSessionProvider.notifier).updateLocation(
        newPosition: currentLatLng,
        speedMps: pos.speed,
        headingOrCourse: effectiveHeading,
      );

      if (!_firstFocusDone) {
        _mapController.move(currentLatLng, 16.0);
        _firstFocusDone = true;
      } else if (isFollowing) {
        _animatedMapMove(currentLatLng, _mapController.camera.zoom);
      }

      if (orientationMode == MapOrientationMode.courseUp && pos.speed > 0.6 && pos.heading >= 0) {
        final targetRotation = pos.heading;
        ref.read(mapRotationDegreesProvider.notifier).state = targetRotation;
        _mapController.rotate(targetRotation);
      }
    });

    ref.listen(deviceCompassHeadingProvider, (previous, next) {
      final heading = next.value;
      if (heading != null) {
        ref.read(navigationSessionProvider.notifier).updateHeading(heading);

        if (orientationMode == MapOrientationMode.compass) {
          ref.read(mapRotationDegreesProvider.notifier).state = heading;
          _mapController.rotate(heading);
        }
      }
    });

    // "Lihat Detail" from Data → Layer Impor: focus the map on that layer.
    ref.listen<ImportedMapLayer?>(selectedImportedLayerProvider, (previous, next) {
      if (next == null) return;
      // Wait for the tab switch so the map has its size before fitting.
      Future.delayed(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        final fresh = ref
                .read(importedLayersProvider)
                .valueOrNull
                ?.where((l) => l.id == next.id)
                .firstOrNull ??
            next;
        _zoomToImportedLayer(fresh);
        ref.read(selectedImportedLayerProvider.notifier).state = null;
      });
    });

    // Combined or single-item focus requests from DataHub / Inspector.
    ref.listen<MapFocusRequest?>(mapFocusRequestProvider, (previous, next) {
      if (next == null || previous?.serial == next.serial) return;
      Future.delayed(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _fitToBounds(next.bounds, maxZoom: next.maxZoom);
      });
    });

    ref.listen(selectedTrackProvider, (previous, next) {
      if (next != null && next.points.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitTrackBounds(next.points);
        });
        // Open the detail sheet automatically for a newly selected track.
        if (!identical(previous, next)) {
          Future.delayed(const Duration(milliseconds: 450), () {
            if (!context.mounted || !identical(ref.read(selectedTrackProvider), next)) return;
            showTrackDetailSheet(context, next);
          });
        }
      }
    });

    // Contour lines are built when the layer is switched on (from the map
    // button or the layer sheet), for the area on screen at that moment.
    ref.listen<int>(basemapProvider.select((s) => s.focusSerial), (previous, next) {
      if (previous == null || previous == next) return;
      final activated = ref.read(basemapProvider);
      final bounds = activated.bounds;
      if (bounds == null) return;
      final fileMaxZoom = (activated.maxZoom ?? 18).toDouble();
      // After the frame, so a sheet that is closing does not interfere.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _fitToBounds(bounds, maxZoom: fileMaxZoom < 18 ? fileMaxZoom : 18);
      });
    });

    ref.listen<bool>(layerManagerProvider.select((s) => s.showContour), (previous, next) {
      if (next && previous != true) {
        _buildContoursForView();
      }
    });

    ref.listen<int>(contourProvider.select((s) => s.messageSerial), (previous, next) {
      final message = ref.read(contourProvider).message;
      if (message == null || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 3),
          ),
        );
    });

    return Scaffold(
      body: Stack(
        children: [
          // 1. FLUTTER MAP CANVAS
          FlutterMap(
            key: _mapKey,
            mapController: _mapController,
            options: MapOptions(
              initialCenter: const LatLng(3.5951, 98.6722),
              initialZoom: 15,
              maxZoom: 22,
              minZoom: 2,
              interactionOptions: InteractionOptions(
                flags: (polygonMarking.isDragging || geometryEditor.isDragging)
                    ? InteractiveFlag.none
                    : InteractiveFlag.all,
              ),
              onTap: (tapPosition, point) {
                if (locationPicker.isActive) {
                  ref.read(locationPickerProvider.notifier).setPoint(point);
                  return;
                }
                if (polygonMarking.isDragging || geometryEditor.isDragging) return;
                if (geometryEditor.isActive) {
                  ref.read(geometryEditorProvider.notifier).selectVertex(null);
                  return;
                }
                if (polygonMarking.isActive) {
                  ref.read(polygonMarkingProvider.notifier).addPoint(
                    point,
                    camera: _mapController.camera,
                    screenOffset: _mapController.camera.latLngToScreenOffset(point),
                  );
                } else if (measurementState.isActive) {
                  ref.read(measurementProvider.notifier).addPoint(
                    point,
                    camera: _mapController.camera,
                    screenOffset: _mapController.camera.latLngToScreenOffset(point),
                  );
                } else {
                  // 1. Check if user tapped a native LineFeature
                  if (layerState.showLines && visibleLines.isNotEmpty) {
                    final tappedLine = GeometryHitTester.findTappedLine(
                      point,
                      visibleLines,
                      _mapController.camera,
                    );
                    if (tappedLine != null) {
                      FeatureInspectorSheet.showLine(context, ref, tappedLine);
                      return;
                    }
                  }

                  // 2. Check if user tapped a native PolygonFeature
                  if (layerState.showAreas && visibleAreas.isNotEmpty) {
                    final tappedPoly = GeometryHitTester.findTappedPolygon(
                      point,
                      visibleAreas,
                    );
                    if (tappedPoly != null) {
                      FeatureInspectorSheet.showPolygon(context, ref, tappedPoly);
                      return;
                    }
                  }

                  // 2b. Tapped an imported GPX track line -> show it like a recorded track
                  for (final impLayer in importedLayers.where((l) =>
                      !_canvasCleared && l.isVisible && l.fileType.toLowerCase() == 'gpx' && ImportedTrackBuilder.canOpen(l))) {
                    if (impLayer.features.polylines.any((p) => _isNearLine(point, p.points))) {
                      _openImportedAsTrack(impLayer);
                      return;
                    }
                  }

                  // 3. Check if user tapped inside any polygon from visible imported vector layers
                  for (final impLayer in importedLayers.where((l) => !_canvasCleared && l.isVisible && !l.hasMissingFile && l.isVector)) {
                    for (final pItem in impLayer.features.polygonItems) {
                      if (_isPointInPolygon(point, pItem.polygon.points)) {
                        _showFeatureDetailSheet(context, impLayer, pItem);
                        return;
                      }
                    }
                  }
                  // 4. Check if user tapped inside any visible GeoPDF layer bounds
                  for (final impLayer in importedLayers.where((l) => !_canvasCleared && l.isVisible && !l.hasMissingFile && l.isGeoPdf && l.bounds != null)) {
                    if (impLayer.bounds!.contains(point)) {
                      _showGeoPdfDetailSheet(context, impLayer);
                      return;
                    }
                  }
                }
              },
              onLongPress: (tapPos, point) {
                if (polygonMarking.isDragging || geometryEditor.isDragging) return;
                if (geometryEditor.isActive) return;
                if (polygonMarking.isActive) {
                  ref.read(polygonMarkingProvider.notifier).addPoint(point);
                  return;
                }
                _showMapContextMenu(point);
              },
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  _cameraAnimController?.stop();
                  if (isFollowing) {
                    ref.read(isFollowingUserProvider.notifier).state = false;
                  }
                  if (camera.rotation != 0.0 && orientationMode != MapOrientationMode.freeRotate) {
                    ref.read(mapOrientationModeProvider.notifier).state = MapOrientationMode.freeRotate;
                  }
                  ref.read(mapRotationDegreesProvider.notifier).state = camera.rotation;
                }
              },
            ),
            children: [
              // OpenStreetMap under an offline MBTiles basemap, so the area
              // outside the file still shows a map (when there is internet).
              if (layerState.showBaseMap && basemap.isOffline)
                Opacity(
                  opacity: layerState.baseMapOpacity,
                  child: _buildOnlineBasemapLayer(basemap),
                ),

              // Base Map Layer (Offline MBTiles vs Online OSM with Persistent Cache & Safe Fallback)
              if (layerState.showBaseMap)
                Opacity(
                  opacity: layerState.baseMapOpacity,
                  child: basemap.isOffline
                      ? (basemap.reader != null
                          ? TileLayer(
                              key: ValueKey('basemap_offline_${basemap.activeMbtilesPath ?? 'default'}'),
                              tileProvider: FallbackTileProvider(
                                // Path, not name: two files can share a name.
                                sourceId: 'mbtiles_${basemap.activeMbtilesPath ?? 'default'}',
                                mbtilesReader: basemap.reader,
                                isOfflineOnly: true,
                              ),
                              minNativeZoom: basemap.minZoom ?? 0,
                              maxNativeZoom: basemap.maxZoom ?? 19,
                              // A little below the file's min zoom its tiles are
                              // shrunk; further out would load too many tiles.
                              minZoom: ((basemap.minZoom ?? 0) - 2).clamp(0, 22).toDouble(),
                              maxZoom: 22,
                            )
                          : const SizedBox.shrink())
                      : basemap.sourceType == BasemapSourceType.none
                          ? const SizedBox.shrink()
                          : _buildOnlineBasemapLayer(basemap),
                ),

              // Terrain: Hillshade Shaded Relief Layer
              if (layerState.showHillshade)
                Opacity(
                  opacity: layerState.hillshadeOpacity,
                  child: TileLayer(
                    urlTemplate: 'https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.ichsan.geotrack',
                    tileBuilder: (context, tileWidget, tile) {
                      return ColorFiltered(
                        colorFilter: const ColorFilter.mode(Colors.black38, BlendMode.dstOut),
                        child: tileWidget,
                      );
                    },
                  ),
                ),

              // Terrain: Elevation contour lines traced for the visible area
              if (layerState.showContour) ...[
                Opacity(
                  opacity: layerState.contourOpacity,
                  child: const ContourLinesLayer(),
                ),
                const ContourLabelsLayer(),
              ],

              // LAYER GEOPDF: Georeferenced Raster Overlays (hidden while the canvas is cleared)
              for (final impLayer in importedLayers.where((l) => !_canvasCleared && layerState.showImportedVectors && l.isVisible && !l.hasMissingFile && l.isGeoPdf && l.bounds != null)) ...[
                if (impLayer.renderedImagePath != null && File(impLayer.renderedImagePath!).existsSync())
                  OverlayImageLayer(
                    overlayImages: [
                      // Exact placement from the PDF's georeference: the page
                      // corners are computed from the map frame's control
                      // points, so margins/legend and any rotation line up.
                      if (impLayer.geoPdfGeoref?.pageCorners case final c? when c.length == 4)
                        RotatedOverlayImage(
                          topLeftCorner: c[0],
                          bottomLeftCorner: c[3],
                          bottomRightCorner: c[2],
                          imageProvider: FileImage(File(impLayer.renderedImagePath!)),
                          opacity: impLayer.opacity,
                        )
                      else
                        OverlayImage(
                          bounds: impLayer.bounds!,
                          imageProvider: FileImage(File(impLayer.renderedImagePath!)),
                          opacity: impLayer.opacity,
                        ),
                    ],
                  ),
              ],

              // LAYER 2: Vector Layers from Imports (KML / KMZ / GeoJSON / Shapefile)
              if (layerState.showImportedVectors || layerState.showGeoJson) ...[
                // Multiple Persistent Imported Layers
                for (final impLayer in importedLayers.where((l) => l.isVisible && !l.hasMissingFile && l.isVector)) ...[
                  // While a layer is opened as a track, the track view draws it.
                  if (impLayer.features.polylines.isNotEmpty &&
                      !(viewedTrack?.sourceLayerId != null && viewedTrack?.sourceLayerId == impLayer.id))
                    PolylineLayer(
                      polylines: impLayer.features.polylines.map((p) {
                        final color = impLayer.color ?? p.color;
                        final alpha = (impLayer.color != null ? 1.0 : p.color.a) * impLayer.opacity;
                        return Polyline(
                          points: p.points,
                          color: color.withValues(alpha: alpha),
                          strokeWidth: p.strokeWidth,
                        );
                      }).toList(),
                    ),
                  // Direction arrows (+ start/finish for track-like files) on
                  // imported lines, same as recorded tracks.
                  if (impLayer.features.polylines.isNotEmpty &&
                      !(viewedTrack?.sourceLayerId != null && viewedTrack?.sourceLayerId == impLayer.id))
                    TrackDirectionLayer.multi(
                      lines: [
                        for (final p in impLayer.features.polylines)
                          if (p.points.length >= 2) p.points,
                      ],
                      color: impLayer.color ?? impLayer.features.polylines.first.color.withValues(alpha: 1),
                    ),
                  if (impLayer.features.polygonItems.isNotEmpty)
                    PolygonLayer(
                      polygons: impLayer.features.polygonItems.map((pItem) {
                        final fillBase = impLayer.color ?? pItem.sourceFillColor ?? Colors.green;
                        final fillAlpha = (impLayer.color != null ? 0.35 : (pItem.sourceFillColor?.a ?? 0.25)) * impLayer.opacity;
                        final strokeBase = impLayer.color ?? pItem.sourceBorderColor ?? Colors.greenAccent;
                        final strokeAlpha = (impLayer.color != null ? 0.95 : (pItem.sourceBorderColor?.a ?? 0.90)) * impLayer.opacity;
                        return Polygon(
                          points: pItem.polygon.points,
                          holePointsList: pItem.polygon.holePointsList,
                          color: fillBase.withValues(alpha: fillAlpha),
                          borderColor: strokeBase.withValues(alpha: strokeAlpha),
                          borderStrokeWidth: pItem.sourceBorderWidth ?? pItem.polygon.borderStrokeWidth,
                        );
                      }).toList(),
                    )
                  else if (impLayer.features.polygons.isNotEmpty)
                    PolygonLayer(
                      polygons: impLayer.features.polygons.map((poly) {
                        final fillBase = impLayer.color ?? poly.color ?? Colors.green;
                        final fillAlpha = (impLayer.color != null ? 0.35 : (poly.color?.a ?? 0.25)) * impLayer.opacity;
                        final strokeBase = impLayer.color ?? poly.borderColor;
                        final strokeAlpha = (impLayer.color != null ? 0.95 : poly.borderColor.a) * impLayer.opacity;
                        return Polygon(
                          points: poly.points,
                          holePointsList: poly.holePointsList,
                          color: fillBase.withValues(alpha: fillAlpha),
                          borderColor: strokeBase.withValues(alpha: strokeAlpha),
                          borderStrokeWidth: poly.borderStrokeWidth,
                        );
                      }).toList(),
                    ),
                  if (impLayer.showAttributes && impLayer.features.polygonItems.isNotEmpty)
                    MarkerLayer(
                      markers: [
                        for (final pItem in impLayer.features.polygonItems)
                          if (pItem.label != null && pItem.label!.isNotEmpty && pItem.label != '-')
                            Marker(
                              point: pItem.centroid,
                              width: 80,
                              height: 30,
                              child: GestureDetector(
                                onTap: () => _showFeatureDetailSheet(context, impLayer, pItem),
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xEE101820),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: (impLayer.color ?? Colors.tealAccent).withValues(alpha: 0.9),
                                        width: 1.2,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(color: Colors.black87, blurRadius: 4, offset: Offset(0, 1)),
                                      ],
                                    ),
                                    child: Text(
                                      pItem.label!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    )
                  else if (impLayer.showAttributes && impLayer.features.labels.isNotEmpty)
                    MarkerLayer(markers: impLayer.features.labels),
                  if (impLayer.features.markers.isNotEmpty)
                    MarkerLayer(
                      markers: impLayer.color != null
                          ? impLayer.features.markers.map((m) {
                              return Marker(
                                point: m.point,
                                width: m.width,
                                height: m.height,
                                child: IconTheme(
                                  data: IconThemeData(color: impLayer.color!),
                                  child: m.child,
                                ),
                              );
                            }).toList()
                          : impLayer.features.markers,
                    ),
                ],
              ],

              // GIS Lines Features (Phase 7)
              if (layerState.showLines && visibleLines.isNotEmpty)
                PolylineLayer(
                  polylines: visibleLines.map((l) {
                    return Polyline(
                      points: l.points,
                      color: l.color,
                      strokeWidth: l.strokeWidth,
                    );
                  }).toList(),
                ),

              // GIS Area / Polygon Features (Phase 7)
              if (layerState.showAreas && visibleAreas.isNotEmpty)
                PolygonLayer(
                  polygons: visibleAreas.map((a) {
                    return Polygon(
                      points: a.points,
                      color: a.fillColor,
                      borderColor: a.strokeColor,
                      borderStrokeWidth: a.strokeWidth,
                    );
                  }).toList(),
                ),

              // Waypoints Layer
              if (layerState.showWaypoints)
                ref.watch(waypointsProvider).when(
                      data: (waypoints) => MarkerLayer(
                        markers: waypoints
                            .where((w) => layerState.shouldRenderItem(LayerItemType.waypoint, w.id))
                            .map((w) {
                          final cat = w.markerCategory;
                          String? photoPath;
                          if (w.hasPhotos) {
                            for (final p in w.photos) {
                              final path = (p['file_path'] ?? p['original_file_path']) as String?;
                              if (path != null && path.trim().isNotEmpty) {
                                photoPath = path.trim();
                                break;
                              }
                            }
                          }
                          final photoFile = photoPath != null ? File(photoPath) : null;
                          final hasPhoto = photoFile != null && photoFile.existsSync();
                          // Titik + Foto -> 0xFF0284C7 (Sky Blue), Titik Manual -> 0xFF0D9488 (Teal)
                          final pointThemeColor = hasPhoto
                              ? (cat != MarkerCategory.other ? cat.color : const Color(0xFF0284C7))
                              : (cat != MarkerCategory.other ? cat.color : const Color(0xFF0D9488));

                          return Marker(
                            point: LatLng(w.latitude, w.longitude),
                            width: hasPhoto ? 46 : 36,
                            height: hasPhoto ? 46 : 36,
                            child: GestureDetector(
                              onTap: () => UnifiedFeatureInspectorSheet.showWaypoint(context, ref, w),
                              child: hasPhoto
                                  ? Stack(
                                      clipBehavior: Clip.none,
                                      alignment: Alignment.center,
                                      children: [
                                        Container(
                                          width: 46,
                                          height: 46,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(color: pointThemeColor, width: 2.5),
                                            boxShadow: const [
                                              BoxShadow(
                                                color: Colors.black45,
                                                blurRadius: 5,
                                                offset: Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: ClipOval(
                                            child: Image.file(
                                              photoFile,
                                              width: 46,
                                              height: 46,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Container(
                                                color: pointThemeColor,
                                                child: const Icon(Icons.camera_alt, color: Colors.white, size: 18),
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          bottom: -2,
                                          right: -2,
                                          child: Container(
                                            padding: const EdgeInsets.all(3),
                                            decoration: BoxDecoration(
                                              color: pointThemeColor,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 1.5),
                                              boxShadow: const [
                                                BoxShadow(color: Colors.black26, blurRadius: 2),
                                              ],
                                            ),
                                            child: w.photos.length > 1
                                                ? Text(
                                                    '${w.photos.length}',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 8.5,
                                                      fontWeight: FontWeight.bold,
                                                      height: 1.0,
                                                    ),
                                                  )
                                                : const Icon(Icons.camera_alt, size: 9, color: Colors.white),
                                          ),
                                        ),
                                      ],
                                    )
                                  : Container(
                                      decoration: BoxDecoration(
                                        color: pointThemeColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2),
                                        boxShadow: const [
                                          BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2)),
                                        ],
                                      ),
                                      child: const Icon(Icons.edit_location_alt, color: Colors.white, size: 18),
                                    ),
                            ),
                          );
                        }).toList(),
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (e, s) => const SizedBox.shrink(),
                    ),

              // Temporary Marker for Map Tap Location Picker (Pilih di Peta - Royal Blue)
              if (locationPicker.isActive && locationPicker.selectedPoint != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: locationPicker.selectedPoint!,
                      width: 52,
                      height: 52,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF2563EB).withValues(alpha: 0.25),
                              border: Border.all(color: const Color(0xFF2563EB), width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF2563EB).withValues(alpha: 0.45),
                                  blurRadius: 10,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Color(0xFF2563EB),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.touch_app,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

              // Field Markings Layer
              if (layerState.showFieldMarkings)
                ref.watch(fieldMarkingsProvider).when(
                      data: (markings) => MarkerLayer(
                        markers: markings
                            .where((m) => layerState.shouldRenderItem(LayerItemType.fieldMarking, m.id))
                            .map((m) {
                          final cat = m.markerCategory;
                          String? photoPath;
                          final rawPhotos = m.customAttributes['photos'];
                          if (rawPhotos is List) {
                            for (final p in rawPhotos) {
                              if (p is Map) {
                                final path = (p['file_path'] ?? p['original_file_path']) as String?;
                                if (path != null && path.trim().isNotEmpty) {
                                  photoPath = path.trim();
                                  break;
                                }
                              }
                            }
                          }
                          final photoFile = photoPath != null ? File(photoPath) : null;
                          final hasPhoto = photoFile != null && photoFile.existsSync();
                          // Titik GPS Cepat -> 0xFF059669 (Emerald), Titik + Foto -> 0xFF0284C7 (Sky Blue)
                          final pointThemeColor = hasPhoto
                              ? (cat != MarkerCategory.other ? cat.color : const Color(0xFF0284C7))
                              : (cat != MarkerCategory.other ? cat.color : const Color(0xFF059669));

                          return Marker(
                            point: LatLng(m.latitude, m.longitude),
                            width: 48,
                            height: 48,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => UnifiedFeatureInspectorSheet.showFieldMarking(context, ref, m),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: pointThemeColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 2.2),
                                      boxShadow: const [
                                        BoxShadow(color: Colors.black45, blurRadius: 5, offset: Offset(0, 2)),
                                      ],
                                    ),
                                    child: hasPhoto
                                        ? ClipOval(
                                            child: Image.file(
                                              photoFile,
                                              width: 40,
                                              height: 40,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                                            ),
                                          )
                                        : Icon(cat == MarkerCategory.other ? Icons.my_location : cat.icon, color: Colors.white, size: 20),
                                  ),
                                  if (layerState.showGeoPhotosBadge && hasPhoto)
                                    Positioned(
                                      top: 0,
                                      right: 0,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF0284C7),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.camera_alt, size: 10, color: Colors.white),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (e, s) => const SizedBox.shrink(),
                    ),

              // Feature Labels Layer (Phase P0.4 - Pointer Transparent)
              if (layerState.showFeatureLabels)
                MarkerLayer(
                  markers: [
                    // 1. Polygon / Area Labels (Centroid)
                    if (layerState.showAreas)
                      for (final area in visibleAreas)
                        if (area.name.trim().isNotEmpty && area.name.trim() != '-' && area.points.isNotEmpty)
                          Marker(
                            point: GeoJsonService.computeCentroid(area.points),
                            width: 100,
                            height: 24,
                            child: _buildFeatureLabelChip(area.name.trim(), borderColor: area.strokeColor),
                          ),

                    // 2. Line / Road Labels (Midpoint)
                    if (layerState.showLines)
                      for (final line in visibleLines)
                        if (line.name.trim().isNotEmpty && line.name.trim() != '-' && line.points.isNotEmpty)
                          Marker(
                            point: line.points[line.points.length ~/ 2],
                            width: 100,
                            height: 24,
                            child: _buildFeatureLabelChip(line.name.trim(), borderColor: line.color),
                          ),

                    // 3. Waypoint Labels (Anchor below icon)
                    if (layerState.showWaypoints)
                      ...ref.watch(waypointsProvider).maybeWhen(
                            data: (waypoints) => [
                              for (final w in waypoints)
                                if (layerState.shouldRenderItem(LayerItemType.waypoint, w.id) &&
                                    w.name.trim().isNotEmpty &&
                                    w.name.trim() != '-')
                                  Marker(
                                    point: LatLng(w.latitude, w.longitude),
                                    width: 100,
                                    height: 24,
                                    alignment: const Alignment(0.0, 2.2),
                                    child: _buildFeatureLabelChip(
                                      w.name.trim(),
                                      borderColor: w.hasPhotos
                                          ? (w.markerCategory != MarkerCategory.other ? w.markerCategory.color : const Color(0xFF0284C7))
                                          : (w.markerCategory != MarkerCategory.other ? w.markerCategory.color : const Color(0xFF0D9488)),
                                    ),
                                  ),
                            ],
                            orElse: () => const <Marker>[],
                          ),

                    // 4. Field Marking Labels (Anchor below icon)
                    if (layerState.showFieldMarkings)
                      ...ref.watch(fieldMarkingsProvider).maybeWhen(
                            data: (markings) => [
                              for (final m in markings)
                                if (layerState.shouldRenderItem(LayerItemType.fieldMarking, m.id) &&
                                    m.title.trim().isNotEmpty &&
                                    m.title.trim() != '-')
                                  Marker(
                                    point: LatLng(m.latitude, m.longitude),
                                    width: 100,
                                    height: 24,
                                    alignment: const Alignment(0.0, 2.2),
                                    child: _buildFeatureLabelChip(
                                      m.title.trim(),
                                      borderColor: (m.customAttributes['photos'] is List && (m.customAttributes['photos'] as List).isNotEmpty)
                                          ? (m.markerCategory != MarkerCategory.other ? m.markerCategory.color : const Color(0xFF0284C7))
                                          : (m.markerCategory != MarkerCategory.other ? m.markerCategory.color : const Color(0xFF059669)),
                                    ),
                                  ),
                            ],
                            orElse: () => const <Marker>[],
                          ),
                  ],
                ),

              // Active Tracking Path (clean live polyline, split at GPS gaps)
              if (layerState.showActiveTrack && (activeTrack.cleanPoints.isNotEmpty || activeTrack.isRecording)) ...[
                PolylineLayer(
                  polylines: [
                    for (final g in activeSplit.gaps) _gapPolyline(g),
                    for (final segment in activeSplit.segments)
                      for (final run in TrackSegmenter.qualityRuns(segment))
                        if (run.points.length >= 2) _trackRunPolyline(run, const Color(0xFF1E88E5), 4.5),
                    if (activeTail != null)
                      Polyline(points: activeTail, color: const Color(0xFF1E88E5), strokeWidth: 4.5),
                  ],
                ),
                if (activeSplit.gaps.isNotEmpty || activeTrack.status == TrackingStatus.paused)
                  _gapLabels(
                    activeSplit.gaps,
                    // Currently in Jeda: mark where it started.
                    pausedAt: activeTrack.status == TrackingStatus.paused && activeTrack.cleanPoints.isNotEmpty
                        ? activeTrack.cleanPoints.last
                        : null,
                  ),
              ],
              // Direction arrows + start marker on the track being recorded
              if (layerState.showActiveTrack && activeTrack.cleanPoints.isNotEmpty)
                TrackDirectionLayer.segmented(
                  segments: activeSplit.lines,
                  color: const Color(0xFF1E88E5),
                  showFinish: false,
                ),

              // Viewed Track Paths (multi-track + selectedTrackProvider, split at GPS gaps)
              if (layerState.showViewedTrack && renderedTrackSplits.isNotEmpty)
                for (int ti = 0; ti < renderedTrackSplits.length; ti++) ...[
                  PolylineLayer(
                    polylines: [
                      for (final g in renderedTrackSplits[ti].split.gaps) _gapPolyline(g),
                      for (final segment in renderedTrackSplits[ti].split.segments)
                        for (final run in TrackSegmenter.qualityRuns(segment))
                          if (run.points.length >= 2)
                            _trackRunPolyline(
                              run,
                              multiTrackPalette[ti % multiTrackPalette.length],
                              5,
                            ),
                    ],
                  ),
                  if (renderedTrackSplits[ti].split.gaps.isNotEmpty)
                    _gapLabels(renderedTrackSplits[ti].split.gaps),
                  TrackDirectionLayer.segmented(
                    segments: renderedTrackSplits[ti].split.lines,
                    color: renderedTrackSplits.length == 1
                        ? const Color(0xFFEA580C)
                        : multiTrackPalette[ti % multiTrackPalette.length],
                  ),
                ],

              // Temporary Navigation Guide Line & Destination Marker (Phase 8)
              if (navSession.isActive && navSession.target != null && currentLocationAsync.value != null) ...[
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [
                        LatLng(currentLocationAsync.value!.latitude, currentLocationAsync.value!.longitude),
                        navSession.target!.latLng,
                      ],
                      color: navSession.isArrived ? Colors.greenAccent : Colors.tealAccent,
                      strokeWidth: 3.0,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: navSession.target!.latLng,
                      width: 50,
                      height: 50,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: navSession.isArrived ? Colors.greenAccent : Colors.tealAccent,
                              ),
                            ),
                            child: Text(
                              navSession.target!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.bold,
                                color: navSession.isArrived ? Colors.greenAccent : Colors.tealAccent,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.location_on,
                            size: 28,
                            color: navSession.isArrived ? Colors.greenAccent : Colors.tealAccent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],

              // Temporary Interactive Measurement Layers (Phase 7)
              if (measurementState.isActive && measurementState.points.isNotEmpty) ...[
                if (measurementState.mode == MeasurementMode.area && measurementState.points.length >= 3)
                  PolygonLayer(
                    polygons: [
                      Polygon(
                        points: measurementState.points,
                        color: Colors.tealAccent.withValues(alpha: 0.25),
                        borderColor: Colors.tealAccent,
                        borderStrokeWidth: 2.5,
                      ),
                    ],
                  ),
                if (measurementState.points.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: measurementState.points,
                        color: Colors.tealAccent,
                        strokeWidth: 3.5,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: List.generate(measurementState.points.length, (index) {
                    final p = measurementState.points[index];
                    return Marker(
                      point: p,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.tealAccent,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black87, width: 2),
                        ),
                        child: Center(
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],

              // Current Position, Accuracy Circle, and Heading Cone
              CurrentLocationLayer(
                position: currentLocationAsync.valueOrNull,
                heading: orientationMode == MapOrientationMode.compass
                    ? compassHeading
                    : currentLocationAsync.valueOrNull?.heading,
                layerState: layerState,
              ),

              // LAYER 8: Temporary Polygon Checkpoint & Editing Overlay (Phase 11)
              if (polygonMarking.isActive && polygonMarking.points.isNotEmpty) ...[
                // Filled polygon preview
                if (polygonMarking.points.length >= 3)
                  PolygonLayer(
                    polygons: [
                      Polygon(
                        points: polygonMarking.points,
                        color: Colors.amber.withValues(alpha: 0.25),
                        borderColor: Colors.amberAccent,
                        borderStrokeWidth: 2.5,
                      ),
                    ],
                  ),
                // Boundary lines
                if (polygonMarking.points.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [
                          ...polygonMarking.points,
                          if (polygonMarking.isClosed) polygonMarking.points.first,
                        ],
                        color: Colors.amberAccent,
                        strokeWidth: 3.5,
                      ),
                    ],
                  ),
                // Vertex markers (START, CP-xx, END)
                MarkerLayer(
                  markers: [
                    for (int i = 0; i < polygonMarking.checkpoints.length; i++)
                      () {
                        final cp = polygonMarking.checkpoints[i];
                        final isStart = cp.type == CheckpointType.start;
                        final isEnd = cp.type == CheckpointType.end;
                        final isDraggable = cp.type == CheckpointType.checkpoint;
                        final isDragging = polygonMarking.draggingIndex == i;
                        final color = isStart
                            ? const Color(0xFF2E7D32) // Emerald Green
                            : (isEnd
                                ? const Color(0xFFC62828) // Crimson Red
                                : (isDragging ? const Color(0xFFFF9800) : const Color(0xFFF57C00))); // Deep Amber

                        final markerWidget = AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDragging ? Colors.cyanAccent : Colors.white,
                              width: isDragging ? 2.5 : 2,
                            ),
                            boxShadow: isDragging
                                ? [
                                    BoxShadow(
                                      color: Colors.cyanAccent.withValues(alpha: 0.85),
                                      blurRadius: 10,
                                      spreadRadius: 2,
                                    ),
                                    const BoxShadow(
                                      color: Colors.black87,
                                      blurRadius: 6,
                                      offset: Offset(0, 3),
                                    ),
                                  ]
                                : const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                          ),
                          child: Center(
                            child: Text(
                              isDragging ? '${cp.label} ✛' : cp.label,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: isDragging ? 10.5 : 9.5,
                              ),
                            ),
                          ),
                        );

                        return Marker(
                          point: cp.latLng,
                          width: isDragging ? 64 : (isStart || isEnd ? 56 : 46),
                          height: isDragging ? 32 : (isStart || isEnd ? 28 : 24),
                          child: isDraggable
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onLongPressStart: (details) {
                                    HapticFeedback.mediumImpact();
                                    ref.read(polygonMarkingProvider.notifier).startDraggingCheckpoint(i);
                                  },
                                  onLongPressMoveUpdate: (details) {
                                    final renderBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
                                    if (renderBox != null) {
                                      final local = renderBox.globalToLocal(details.globalPosition);
                                      final latLng = _mapController.camera.screenOffsetToLatLng(local);
                                      ref.read(polygonMarkingProvider.notifier).updateDraggingCheckpoint(
                                        latLng,
                                        camera: _mapController.camera,
                                        screenOffset: local,
                                      );
                                    }
                                  },
                                  onLongPressEnd: (details) {
                                    ref.read(polygonMarkingProvider.notifier).finishDraggingCheckpoint();
                                  },
                                  onLongPressCancel: () {
                                    ref.read(polygonMarkingProvider.notifier).finishDraggingCheckpoint();
                                  },
                                  child: markerWidget,
                                )
                              : markerWidget,
                        );
                      }(),
                  ],
                ),

                // Phase 27: Snapping visual feedback during checkpoint dragging
                if (polygonMarking.isDragging && polygonMarking.activeSnapResult != null) ...[
                  if (polygonMarking.activeSnapResult!.type == SnapTargetType.edge &&
                      polygonMarking.activeSnapResult!.targetSegment != null)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: [
                            polygonMarking.activeSnapResult!.targetSegment!.$1,
                            polygonMarking.activeSnapResult!.targetSegment!.$2,
                          ],
                          color: const Color(0xFFFF9100),
                          strokeWidth: 4.5,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: polygonMarking.activeSnapResult!.snappedPoint,
                        width: 44,
                        height: 44,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (polygonMarking.activeSnapResult!.type == SnapTargetType.vertex
                                        ? const Color(0xFF00E5FF)
                                        : const Color(0xFFFF9100))
                                    .withValues(alpha: 0.35),
                                border: Border.all(
                                  color: polygonMarking.activeSnapResult!.type == SnapTargetType.vertex
                                      ? const Color(0xFF00E5FF)
                                      : const Color(0xFFFF9100),
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: (polygonMarking.activeSnapResult!.type == SnapTargetType.vertex
                                            ? const Color(0xFF00E5FF)
                                            : const Color(0xFFFF9100))
                                        .withValues(alpha: 0.8),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: Icon(
                                polygonMarking.activeSnapResult!.type == SnapTargetType.vertex
                                    ? Icons.center_focus_strong_rounded
                                    : Icons.gps_fixed_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],

              // LAYER 9: Active Post-Save Geometry Editor Overlay (Phase 3B)
              if (geometryEditor.isActive && geometryEditor.workingPoints.isNotEmpty) ...[
                // 1. Polygon Fill preview
                if (geometryEditor.isPolygon && geometryEditor.workingPoints.length >= 3)
                  PolygonLayer(
                    polygons: [
                      Polygon(
                        points: geometryEditor.workingPoints,
                        color: (geometryEditor.validationError != null)
                            ? Colors.redAccent.withValues(alpha: 0.25)
                            : (geometryEditor.fillColorValue != null
                                ? Color(geometryEditor.fillColorValue!)
                                : Colors.tealAccent.withValues(alpha: 0.25)),
                        borderColor: (geometryEditor.validationError != null)
                            ? Colors.redAccent
                            : Color(geometryEditor.colorValue),
                        borderStrokeWidth: geometryEditor.strokeWidth + 1,
                      ),
                    ],
                  ),

                // 2. Polyline / Boundary preview
                if (geometryEditor.workingPoints.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [
                          ...geometryEditor.workingPoints,
                          if (geometryEditor.isPolygon) geometryEditor.workingPoints.first,
                        ],
                        color: (geometryEditor.validationError != null)
                            ? Colors.redAccent
                            : Color(geometryEditor.colorValue),
                        strokeWidth: geometryEditor.strokeWidth + 1.5,
                      ),
                    ],
                  ),

                // 3. Midpoint insertion markers (+)
                MarkerLayer(
                  markers: [
                    for (final mid in geometryEditor.midpoints)
                      Marker(
                        point: mid.latLng,
                        width: 32,
                        height: 32,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            ref.read(geometryEditorProvider.notifier).insertVertexAt(mid.insertIndex, mid.latLng);
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.amberAccent, width: 2),
                              boxShadow: const [
                                BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2)),
                              ],
                            ),
                            child: const Center(
                              child: Icon(Icons.add, color: Colors.amberAccent, size: 16),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                // 4. Vertex interactive drag handles
                MarkerLayer(
                  markers: [
                    for (int i = 0; i < geometryEditor.workingPoints.length; i++)
                      () {
                        final pt = geometryEditor.workingPoints[i];
                        final isSelected = geometryEditor.selectedVertexIndex == i;
                        final isDragging = geometryEditor.draggingVertexIndex == i;

                        final handleColor = isDragging
                            ? Colors.amberAccent
                            : (isSelected ? Colors.cyanAccent : Colors.tealAccent);

                        final handleWidget = AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          width: isDragging ? 56 : (isSelected ? 44 : 36),
                          height: isDragging ? 56 : (isSelected ? 44 : 36),
                          decoration: BoxDecoration(
                            color: isDragging ? Colors.amberAccent : Colors.black87,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isDragging ? Colors.white : handleColor,
                              width: isDragging ? 3 : 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (isDragging ? Colors.amberAccent : handleColor).withValues(alpha: isDragging ? 0.8 : 0.4),
                                blurRadius: isDragging ? 12 : 6,
                                spreadRadius: isDragging ? 3 : 1,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                color: isDragging ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: isDragging ? 13 : 11,
                              ),
                            ),
                          ),
                        );

                        return Marker(
                          point: pt,
                          width: 60,
                          height: 60,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref.read(geometryEditorProvider.notifier).selectVertex(i);
                            },
                            onLongPressStart: (details) {
                              HapticFeedback.mediumImpact();
                              ref.read(geometryEditorProvider.notifier).startDraggingVertex(i);
                            },
                            onLongPressMoveUpdate: (details) {
                              final renderBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
                              if (renderBox != null) {
                                final local = renderBox.globalToLocal(details.globalPosition);
                                final latLng = _mapController.camera.screenOffsetToLatLng(local);
                                ref.read(geometryEditorProvider.notifier).updateDraggingVertex(
                                  latLng,
                                  camera: _mapController.camera,
                                  screenOffset: local,
                                );
                              }
                            },
                            onLongPressEnd: (details) {
                              HapticFeedback.lightImpact();
                              ref.read(geometryEditorProvider.notifier).finishDraggingVertex();
                            },
                            onLongPressCancel: () {
                              ref.read(geometryEditorProvider.notifier).finishDraggingVertex();
                            },
                            child: Center(child: handleWidget),
                          ),
                        );
                      }(),
                  ],
                ),

                // 5. Phase 20: Real-time Spatial Snapping Visual Feedback Overlay
                if (geometryEditor.isDragging && geometryEditor.activeSnapResult != null) ...[
                  // 5a. Highlight Target Edge
                  if (geometryEditor.activeSnapResult!.type == SnapTargetType.edge &&
                      geometryEditor.activeSnapResult!.targetSegment != null)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: [
                            geometryEditor.activeSnapResult!.targetSegment!.$1,
                            geometryEditor.activeSnapResult!.targetSegment!.$2,
                          ],
                          color: const Color(0xFFFF9100),
                          strokeWidth: 4.5,
                        ),
                      ],
                    ),

                  // 5b. Target indicator (Vertex or Edge projection point)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: geometryEditor.activeSnapResult!.snappedPoint,
                        width: 44,
                        height: 44,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (geometryEditor.activeSnapResult!.type == SnapTargetType.vertex
                                        ? const Color(0xFF00E5FF)
                                        : const Color(0xFFFF9100))
                                    .withValues(alpha: 0.35),
                                border: Border.all(
                                  color: geometryEditor.activeSnapResult!.type == SnapTargetType.vertex
                                      ? const Color(0xFF00E5FF)
                                      : const Color(0xFFFF9100),
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: (geometryEditor.activeSnapResult!.type == SnapTargetType.vertex
                                            ? const Color(0xFF00E5FF)
                                            : const Color(0xFFFF9100))
                                        .withValues(alpha: 0.8),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: Icon(
                                geometryEditor.activeSnapResult!.type == SnapTargetType.vertex
                                    ? Icons.center_focus_strong_rounded
                                    : Icons.gps_fixed_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),

          // 2. TOP BAR OVERLAY
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: MapTopBar(
                  onPickMap: _pickMap,
                  onOpenMenu: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (ctx) => SafeArea(
                        child: Container(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.of(context).size.height * 0.85,
                          ),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                            border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1.0)),
                            boxShadow: [
                              BoxShadow(color: Color(0x18000000), blurRadius: 16, offset: Offset(0, -4)),
                            ],
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 36,
                                  height: 4,
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                                ),
                                const Text(
                                  'MENU PETA & ALAT',
                                  style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.8),
                                ),
                                const SizedBox(height: 8),
                                ListTile(
                                  leading: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(color: const Color(0xFFE0F2FE), shape: BoxShape.circle),
                                    child: const Icon(Icons.layers_outlined, color: Color(0xFF0284C7), size: 20),
                                  ),
                                  title: const Text('Kelola Layer & Basemap', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  subtitle: const Text('Katalog layer, basemap online/offline, dan kontur', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    final bounds = _mapController.camera.visibleBounds;
                                    LayerManagerSheet.show(
                                      context,
                                      currentBounds: bounds,
                                      onZoomToLayer: _zoomToImportedLayer,
                                    );
                                  },
                                ),
                                ListTile(
                                  leading: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(color: const Color(0xFFEFF6FF), shape: BoxShape.circle),
                                    child: const Icon(Icons.near_me, color: Color(0xFF3B82F6), size: 20),
                                  ),
                                  title: const Text('Navigasi ke Koordinat', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  subtitle: const Text('Tentukan bearing kompas & jarak ke target koordinat', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    CoordinateNavigationDialog.show(context);
                                  },
                                ),
                                ListTile(
                                  leading: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(color: const Color(0xFFFEF3C7), shape: BoxShape.circle),
                                    child: const Icon(Icons.folder_open, color: Color(0xFFD97706), size: 20),
                                  ),
                                  title: const Text('Muat File Peta / Layer', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  subtitle: const Text('Impor MBTiles, GeoJSON, KML, KMZ, GPX, GeoPDF, Shapefile', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    _pickMap();
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          // 3. NAVIGATION HUD (PHASE 8)
          const NavigationHud(),

          // 4. MEASUREMENT HUD (PHASE 7)
          const MeasurementHud(),

          // 4b. POLYGON MARKING HUD (PHASE 11)
          const PolygonMarkingHud(),

          // 5. FLOATING SIDE CONTROLS (Compass, AI Cam, Zoom, Track View Clear)
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: EdgeInsets.only(
                  top: _calculateSidebarTopOffset(
                    isPolygonMarking: polygonMarking.isActive,
                    isMeasuring: measurementState.isActive,
                    isNavigating: navSession.isActive,
                    isGeometryEditing: geometryEditor.isActive,
                    isLocationPicking: locationPicker.isActive,
                    isNarrow: MediaQuery.of(context).size.width < 540,
                  ),
                  right: 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Compass / North-Up Reset Button
                    MapCompassButton(
                      onResetNorth: _resetToNorthUp,
                      onSelectMode: _setOrientationMode,
                    ),
                    const SizedBox(height: 8),

                    // Clear canvas / show layers again (toggle)
                    FloatingActionButton.small(
                      heroTag: 'reset_canvas_btn',
                      backgroundColor: _canvasCleared ? const Color(0xFFECFDF5) : Colors.white,
                      foregroundColor: _canvasCleared ? const Color(0xFF059669) : const Color(0xFF475569),
                      elevation: 2,
                      shape: CircleBorder(
                        side: BorderSide(
                          color: _canvasCleared ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      tooltip: _canvasCleared ? 'Tampilkan Kembali Layer' : 'Bersihkan Canvas',
                      onPressed: _resetCanvasView,
                      child: Icon(_canvasCleared ? Icons.layers : Icons.layers_clear, size: 20),
                    ),
                    const SizedBox(height: 12),

                    // Quick Measure Button
                    FloatingActionButton.small(
                      heroTag: 'measure_btn',
                      backgroundColor: measurementState.isActive ? const Color(0xFF10B981) : Colors.white,
                      foregroundColor: measurementState.isActive ? Colors.white : const Color(0xFF475569),
                      elevation: 2,
                      shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                      tooltip: 'Toggle Measurement Mode',
                      onPressed: () {
                        if (measurementState.isActive) {
                          ref.read(measurementProvider.notifier).stop();
                        } else {
                          ref.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
                        }
                      },
                      child: const Icon(Icons.straighten, size: 18),
                    ),
                    const SizedBox(height: 8),

                    // Contour lines for the visible map area
                    ContourMapButton(
                      onRefresh: () => _buildContoursForView(force: true),
                    ),
                    const SizedBox(height: 8),

                    // Zoom In
                    FloatingActionButton.small(
                      heroTag: 'zoom_in',
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF475569),
                      elevation: 2,
                      shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                      onPressed: () => _mapController.move(
                        _mapController.camera.center,
                        _mapController.camera.zoom + 1,
                      ),
                      child: const Icon(Icons.add),
                    ),
                    const SizedBox(height: 8),

                    // Zoom Out
                    FloatingActionButton.small(
                      heroTag: 'zoom_out',
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF475569),
                      elevation: 2,
                      shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                      onPressed: () => _mapController.move(
                        _mapController.camera.center,
                        _mapController.camera.zoom - 1,
                      ),
                      child: const Icon(Icons.remove),
                    ),

                    if (viewedTrack != null) ...[
                      const SizedBox(height: 12),
                      FloatingActionButton.small(
                        heroTag: 'clear_view',
                        tooltip: 'Tutup Track',
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF475569),
                        elevation: 2,
                        shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                        onPressed: () => ref.read(selectedTrackProvider.notifier).state = null,
                        child: const Icon(Icons.close),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'fit_bounds',
                        tooltip: 'Fokus ke Track',
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF475569),
                        elevation: 2,
                        shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                        onPressed: () => _fitTrackBounds(viewedTrack.points),
                        child: const Icon(Icons.zoom_out_map),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'track_detail',
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF475569),
                        elevation: 2,
                        shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
                        tooltip: 'Detail Track',
                        onPressed: () => showTrackDetailSheet(context, viewedTrack),
                        child: const Icon(Icons.query_stats),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // 6. GEOMETRY EDITOR CONTROLS (Phase 3B)
          if (geometryEditor.isActive)
            const GeometryEditorToolbar(),

          // 7. BOTTOM OVERLAYS: LOCATION PICKER HUD + BOTTOM ACTION BAR
          if (!geometryEditor.isActive)
            Align(
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LocationPickerHud(),
                  MapBottomActionBar(
                    onLocate: _locateUser,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  bool _isPointInPolygon(LatLng point, List<LatLng> polygon) {
    if (polygon.length < 3) return false;
    bool inside = false;
    final x = point.longitude;
    final y = point.latitude;
    int j = polygon.length - 1;
    for (int i = 0; i < polygon.length; i++) {
      final xi = polygon[i].longitude;
      final yi = polygon[i].latitude;
      final xj = polygon[j].longitude;
      final yj = polygon[j].latitude;
      final intersect = ((yi > y) != (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi);
      if (intersect) inside = !inside;
      j = i;
    }
    return inside;
  }

  void _showFeatureDetailSheet(BuildContext context, ImportedMapLayer layer, MapVectorPolygon item) {
    UnifiedFeatureInspectorSheet.showImportedVector(
      context: context,
      ref: ref,
      layer: layer,
      item: item,
    );
  }

  /// Displays metadata bottom sheet for a GeoPDF layer.
  // Not const: StrokePattern.dashed asserts on the list length, which Dart
  // cannot evaluate at compile time.
  static final StrokePattern _gapPattern = StrokePattern.dashed(segments: const [10, 8]);

  /// Track line part; low-quality GPS stretches (e.g. under canopy) are drawn
  /// thinner and translucent so they are visible but clearly less certain.
  Polyline _trackRunPolyline(({bool lowQuality, List<LatLng> points}) run, Color color, double width) => Polyline(
        points: run.points,
        color: run.lowQuality ? color.withValues(alpha: 0.4) : color,
        strokeWidth: run.lowQuality ? width * 0.6 : width,
      );

  static final StrokePattern _pausePattern = StrokePattern.dotted(spacingFactor: 2);
  static const Color _pauseColor = Color(0xFFF59E0B);

  /// Break in a track: amber dotted for Jeda/Lanjut, grey dashed where GPS
  /// was lost.
  Polyline _gapPolyline(TrackGap gap) => Polyline(
        points: gap.line,
        color: gap.isPause ? _pauseColor : const Color(0xFF94A3B8),
        strokeWidth: 3,
        pattern: gap.isPause ? _pausePattern : _gapPattern,
      );

  String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Labels for breaks: "Jeda 09:15–09:32" with ⏸/▶ badges at the Jeda and
  /// Lanjut spots, or "Sinyal GPS hilang" in the middle of a GPS gap.
  Widget _gapLabels(List<TrackGap> gaps, {TrackPoint? pausedAt}) {
    Widget chip(String text, Color border, Color fg) => Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Text(text,
                maxLines: 1,
                style: TextStyle(fontSize: 9.5, color: fg, fontWeight: FontWeight.w600)),
          ),
        );
    Widget badge(IconData icon) => Container(
          decoration: BoxDecoration(
            color: _pauseColor,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.5),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
          ),
          child: Icon(icon, size: 13, color: Colors.white),
        );
    LatLng mid(TrackGap g) => LatLng(
          (g.from.latitude + g.to.latitude) / 2,
          (g.from.longitude + g.to.longitude) / 2,
        );

    final markers = <Marker>[];
    var jedaNo = 0;
    for (final g in gaps.take(60)) {
      if (g.isPause) {
        jedaNo++;
        final start = g.pause?.start ?? g.from.timestamp;
        final end = g.pause?.end ?? g.to.timestamp;
        markers
          ..add(Marker(
            point: LatLng(g.from.latitude, g.from.longitude),
            width: 22,
            height: 22,
            rotate: true,
            child: badge(Icons.pause),
          ))
          ..add(Marker(
            point: LatLng(g.to.latitude, g.to.longitude),
            width: 22,
            height: 22,
            rotate: true,
            child: badge(Icons.play_arrow),
          ))
          ..add(Marker(
            point: g.distanceMeters >= 40 ? mid(g) : LatLng(g.from.latitude, g.from.longitude),
            width: 120,
            height: 20,
            rotate: true,
            // Short Jeda (barely moved): put the label above the badge.
            alignment: g.distanceMeters >= 40 ? Alignment.center : const Alignment(0, -2.4),
            child: chip('Jeda $jedaNo · ${_hm(start)}–${_hm(end)}', _pauseColor, const Color(0xFF92400E)),
          ));
      } else {
        markers.add(Marker(
          point: mid(g),
          width: 112,
          height: 20,
          rotate: true,
          child: chip('Sinyal GPS hilang', const Color(0xFF94A3B8), const Color(0xFF475569)),
        ));
      }
    }
    if (pausedAt != null) {
      markers
        ..add(Marker(
          point: LatLng(pausedAt.latitude, pausedAt.longitude),
          width: 22,
          height: 22,
          rotate: true,
          child: badge(Icons.pause),
        ))
        ..add(Marker(
          point: LatLng(pausedAt.latitude, pausedAt.longitude),
          width: 120,
          height: 20,
          rotate: true,
          alignment: const Alignment(0, -2.4),
          child: chip('Sedang jeda', _pauseColor, const Color(0xFF92400E)),
        ));
    }
    return MarkerLayer(markers: markers);
  }

  /// True when [point] is within ~18 px (on screen) of the line.
  bool _isNearLine(LatLng point, List<LatLng> line, {double tolerancePx = 18}) {
    if (line.length < 2) return false;
    final camera = _mapController.camera;
    final p = camera.latLngToScreenOffset(point);
    var a = camera.latLngToScreenOffset(line.first);
    for (var i = 1; i < line.length; i++) {
      final b = camera.latLngToScreenOffset(line[i]);
      final ab = b - a;
      final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
      var t = len2 == 0 ? 0.0 : ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2;
      t = t.clamp(0.0, 1.0);
      final closest = a + ab * t;
      if ((p - closest).distance <= tolerancePx) return true;
      a = b;
    }
    return false;
  }

  Future<void> _openImportedAsTrack(ImportedMapLayer layer) async {
    final track = await ImportedTrackBuilder.fromLayer(layer);
    if (!mounted) return;
    if (track == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Garis pada file ini tidak bisa dibuka sebagai track.')),
      );
      return;
    }
    ref.read(selectedTrackProvider.notifier).state = track;
  }

  void _showGeoPdfDetailSheet(BuildContext context, ImportedMapLayer layer) {
    final metaEntries = <String, String>{
      'Format Dokumen': 'GeoPDF (Raster Georeferensi)',
      'Halaman': '${(layer.pageIndex ?? 0) + 1}',
      'Sistem Koordinat (CRS)': layer.crs ?? 'WGS84 / Georeferenced',
      'Encoding': layer.geoPdfGeoref?.sourceEncoding.name.toUpperCase() ?? 'ISO 32000 / OGC',
      'Min Lat / Min Lon':
          '${layer.bounds?.southWest.latitude.toStringAsFixed(6)}°, ${layer.bounds?.southWest.longitude.toStringAsFixed(6)}°',
      'Max Lat / Max Lon':
          '${layer.bounds?.northEast.latitude.toStringAsFixed(6)}°, ${layer.bounds?.northEast.longitude.toStringAsFixed(6)}°',
      'Ukuran File': layer.fileSize != null ? '${(layer.fileSize! / 1024).toStringAsFixed(1)} KB' : '-',
      'Status': 'Georeferensi Valid (Offline)',
    };

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.70,
          ),
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            color: const Color(0xFF101820),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.6), width: 1.2),
            boxShadow: const [
              BoxShadow(color: Colors.black87, blurRadius: 16, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.amberAccent, width: 1),
                    ),
                    child: const Icon(Icons.picture_as_pdf, color: Colors.amberAccent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          layer.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'GEOPDF • Hal. ${(layer.pageIndex ?? 0) + 1}',
                          style: const TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(color: Colors.white24, height: 18),
              const Text(
                'METADATA GEOREFERENSI',
                style: TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: metaEntries.entries.map((e) {
                    return Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141F2C),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 130,
                            child: Text(
                              e.key,
                              style: const TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SelectableText(
                              e.value,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureLabelChip(String text, {Color borderColor = const Color(0xFF10B981)}) {
    return IgnorePointer(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 110),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: borderColor,
              width: 1.2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.bold,
              fontSize: 9.5,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

