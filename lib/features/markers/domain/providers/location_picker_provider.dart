import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/location_picker_state.dart';

/// StateNotifier controlling the lifecycle of the Map Tap Location Picker.
class LocationPickerNotifier extends StateNotifier<LocationPickerState> {
  LocationPickerNotifier() : super(const LocationPickerState());

  /// Enters the location picking mode with an optional initial point.
  void startPicking({LatLng? initialPoint}) {
    state = LocationPickerState(
      isActive: true,
      selectedPoint: initialPoint,
    );
  }

  /// Sets or moves the currently selected location from a map tap.
  void setPoint(LatLng point) {
    if (!state.isActive) return;
    state = state.copyWith(selectedPoint: point);
  }

  /// Cancels and exits location picking mode without selecting.
  void cancel() {
    state = const LocationPickerState(isActive: false, selectedPoint: null);
  }

  /// Completes and exits location picking mode.
  void confirm() {
    state = const LocationPickerState(isActive: false, selectedPoint: null);
  }
}

/// Riverpod provider for the LocationPickerNotifier.
final locationPickerProvider =
    StateNotifierProvider<LocationPickerNotifier, LocationPickerState>((ref) {
  return LocationPickerNotifier();
});
