import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../domain/providers/tracking_providers.dart';

/// Tells the user why tracking could not start and offers the settings page
/// where the missing prerequisite can be fixed.
void showTrackingStartFailure(
  BuildContext context,
  TrackingStartResult result,
) {
  final message = result.message;
  if (message == null) return;

  SnackBarAction? action;
  switch (result.failure) {
    case TrackingStartFailure.locationServiceDisabled:
      action = SnackBarAction(
        label: 'PENGATURAN',
        textColor: Colors.white,
        onPressed: Geolocator.openLocationSettings,
      );
    case TrackingStartFailure.locationPermissionDenied:
    case TrackingStartFailure.notificationPermissionDenied:
    case TrackingStartFailure.backgroundLocationDenied:
      action = SnackBarAction(
        label: 'PENGATURAN',
        textColor: Colors.white,
        onPressed: Geolocator.openAppSettings,
      );
    case TrackingStartFailure.batteryOptimizationNotExempt:
      action = SnackBarAction(
        label: 'IZINKAN',
        textColor: Colors.white,
        onPressed: () => Permission.ignoreBatteryOptimizations.request(),
      );
    case TrackingStartFailure.serviceStartFailed:
    case TrackingStartFailure.trialAccessDenied:
    case null:
      action = null;
  }

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.redAccent,
        duration: const Duration(seconds: 6),
        action: action,
      ),
    );
}
