import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_settings.dart';

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier();
});

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier() : super(AppSettings.defaultSettings()) {
    _loadSettings();
  }

  static const _keyMinAccuracy = 'min_accuracy';
  static const _keyDistanceFilter = 'distance_filter';
  static const _keyDeviation = 'deviation';
  static const _keyMaxTreeCountingDistance = 'max_tree_counting_distance';
  static const _keySameTreeAssociationRadius = 'same_tree_association_radius';

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    state = AppSettings(
      minAccuracy: prefs.getDouble(_keyMinAccuracy) ?? 10.0,
      distanceFilter: prefs.getInt(_keyDistanceFilter) ?? 5,
      deviation: prefs.getDouble(_keyDeviation) ?? 20.0,
      maxTreeCountingDistanceMeters: prefs.getDouble(_keyMaxTreeCountingDistance) ?? 7.0,
      sameTreeAssociationRadius: prefs.getDouble(_keySameTreeAssociationRadius) ?? 2.0,
    );
  }

  Future<void> setMinAccuracy(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyMinAccuracy, value);
    state = state.copyWith(minAccuracy: value);
  }

  Future<void> setDistanceFilter(int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyDistanceFilter, value);
    state = state.copyWith(distanceFilter: value);
  }

  Future<void> setDeviation(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyDeviation, value);
    state = state.copyWith(deviation: value);
  }

  Future<void> setMaxTreeCountingDistance(double value) async {
    final prefs = await SharedPreferences.getInstance();
    final clamped = value.clamp(1.0, 15.0);
    await prefs.setDouble(_keyMaxTreeCountingDistance, clamped);
    state = state.copyWith(maxTreeCountingDistanceMeters: clamped);
  }

  Future<void> setSameTreeAssociationRadius(double value) async {
    final prefs = await SharedPreferences.getInstance();
    final clamped = value.clamp(0.5, 5.0);
    await prefs.setDouble(_keySameTreeAssociationRadius, clamped);
    state = state.copyWith(sameTreeAssociationRadius: clamped);
  }
}
