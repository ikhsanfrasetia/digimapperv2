import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/navigation_session.dart';
import '../models/navigation_target.dart';
import '../services/navigation_calculator.dart';

class NavigationSessionNotifier extends StateNotifier<NavigationSession> {
  NavigationSessionNotifier() : super(NavigationSession.initial());

  void startNavigation(
    NavigationTarget target, {
    double arrivalRadius = 10.0,
    LatLng? currentPosition,
  }) {
    state = NavigationSession.start(
      target: target,
      initialPosition: currentPosition,
      arrivalRadiusMeters: arrivalRadius,
    );
  }

  void updateLocation({
    required LatLng newPosition,
    double speedMps = 0.0,
    double headingOrCourse = 0.0,
  }) {
    state = state.updateLocation(
      newPosition: newPosition,
      speedMps: speedMps,
      headingOrCourse: headingOrCourse,
    );
  }

  void updateHeading(double headingOrCourse) {
    if (!state.isActive || state.target == null || state.currentPosition == null) return;
    final relAngle = NavigationCalculator.calculateRelativeAngle(state.targetBearingDegrees, headingOrCourse);
    state = state.copyWith(relativeArrowAngleDegrees: relAngle);
  }

  void pauseNavigation() {
    if (state.status == NavigationStatus.navigating) {
      state = state.copyWith(status: NavigationStatus.paused);
    }
  }

  void resumeNavigation() {
    if (state.status == NavigationStatus.paused) {
      state = state.copyWith(status: NavigationStatus.navigating);
    }
  }

  void cancelNavigation() {
    state = NavigationSession.initial();
  }

  void setArrivalRadius(double radius) {
    state = state.copyWith(arrivalRadiusMeters: radius);
    if (state.currentPosition != null && state.target != null) {
      final dist = NavigationCalculator.calculateDistance(state.currentPosition!, state.target!.latLng);
      if (dist <= radius) {
        state = state.copyWith(status: NavigationStatus.arrived);
      }
    }
  }
}

final navigationSessionProvider = StateNotifierProvider<NavigationSessionNotifier, NavigationSession>((ref) {
  return NavigationSessionNotifier();
});
