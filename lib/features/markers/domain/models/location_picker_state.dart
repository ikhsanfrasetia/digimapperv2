import 'package:latlong2/latlong.dart';

/// State representation for the Map Tap Location Picker mode.
class LocationPickerState {
  final bool isActive;
  final LatLng? selectedPoint;

  const LocationPickerState({
    this.isActive = false,
    this.selectedPoint,
  });

  LocationPickerState copyWith({
    bool? isActive,
    LatLng? selectedPoint,
    bool clearSelectedPoint = false,
  }) {
    return LocationPickerState(
      isActive: isActive ?? this.isActive,
      selectedPoint: clearSelectedPoint ? null : (selectedPoint ?? this.selectedPoint),
    );
  }
}
