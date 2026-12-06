import 'dart:async';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Immutable snapshot of real mobile device & app metadata sent to Central Backend.
class DeviceMetadata {
  final String platform; // 'ANDROID' | 'IOS' | 'OTHER'
  final String brand;
  final String model;
  final String osVersion;
  final String appVersion;
  final String serialNumber;

  const DeviceMetadata({
    required this.platform,
    required this.brand,
    required this.model,
    required this.osVersion,
    required this.appVersion,
    required this.serialNumber,
  });

  Map<String, dynamic> toBodyMap() {
    return {
      'platform': platform,
      if (brand.isNotEmpty) 'brand': brand,
      if (model.isNotEmpty) 'model': model,
      if (osVersion.isNotEmpty) 'os_version': osVersion,
      if (appVersion.isNotEmpty) 'app_version': appVersion,
      if (serialNumber.isNotEmpty) 'serial_number': serialNumber,
    };
  }

  Map<String, String> toHeaders({String? installationId}) {
    final headers = <String, String>{};
    void addHeader(String key, String? value) {
      final cleaned = sanitizeHeaderValue(value);
      if (cleaned != null && cleaned.isNotEmpty) {
        headers[key] = cleaned;
      }
    }

    addHeader('X-Device-Installation-Id', installationId);
    addHeader('X-Device-Platform', platform);
    addHeader('X-Device-Brand', brand);
    addHeader('X-Device-Model', model);
    addHeader('X-Device-Os-Version', osVersion);
    addHeader('X-Device-App-Version', appVersion);
    addHeader('X-Device-Serial', serialNumber);
    return headers;
  }

  static String? sanitizeHeaderValue(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceAll(RegExp(r'[\r\n\x00-\x1F\x7F]+'), ' ')
        .trim();
    if (cleaned.isEmpty || isInvalidLiteral(cleaned)) return null;
    return cleaned;
  }

  static bool isInvalidLiteral(String? value) {
    if (value == null) return true;
    final lower = value.trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'unknown' ||
        lower == 'null' ||
        lower == 'n/a' ||
        lower == 'none' ||
        lower == 'undefined';
  }
}

/// Collects and caches real device & app info via `device_info_plus`,
/// `package_info_plus`, and the Android `ANDROID_ID` MethodChannel.
class DeviceMetadataService {
  static const MethodChannel _deviceInfoChannel = MethodChannel(
    'com.ichsan.geotrack/device_info',
  );
  static const Duration _pluginTimeout = Duration(seconds: 3);

  static DeviceMetadata? _cached;
  static Future<DeviceMetadata>? _inFlight;
  static DeviceMetadata? _testOverride;

  @visibleForTesting
  static void setTestMetadata(DeviceMetadata? metadata) {
    _testOverride = metadata;
    _cached = metadata;
  }

  @visibleForTesting
  static void resetForTesting() {
    _testOverride = null;
    _cached = null;
    _inFlight = null;
  }

  static Future<DeviceMetadata> getDeviceMetadata({
    String? installationId,
  }) async {
    if (_testOverride != null) return _testOverride!;
    if (_cached != null) {
      if (_cached!.serialNumber.isEmpty &&
          installationId != null &&
          installationId.trim().isNotEmpty) {
        return DeviceMetadata(
          platform: _cached!.platform,
          brand: _cached!.brand,
          model: _cached!.model,
          osVersion: _cached!.osVersion,
          appVersion: _cached!.appVersion,
          serialNumber: installationId.trim(),
        );
      }
      return _cached!;
    }
    final pending = _inFlight;
    if (pending != null) return pending;

    final future = _collect(installationId: installationId);
    _inFlight = future;
    try {
      final result = await future;
      if (result.serialNumber.isNotEmpty) {
        _cached = result;
      }
      return result;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  static Future<DeviceMetadata> _collect({String? installationId}) async {
    final appVersion = await _readAppVersion();
    final deviceInfo = DeviceInfoPlugin();

    if (!kIsWeb && Platform.isAndroid) {
      AndroidDeviceInfo? android;
      try {
        android = await deviceInfo.androidInfo.timeout(_pluginTimeout);
      } catch (_) {}

      final androidId = await _readAndroidId();
      if (android != null) {
        return buildFromAndroid(
          manufacturer: android.manufacturer,
          brand: android.brand,
          model: android.model,
          device: android.device,
          product: android.product,
          osRelease: android.version.release,
          sdkInt: android.version.sdkInt,
          serialNumber: android.serialNumber,
          androidId: androidId,
          fingerprint: android.fingerprint,
          buildId: android.id,
          hardware: android.hardware,
          appVersion: appVersion,
          installationId: installationId,
        );
      }

      return DeviceMetadata(
        platform: 'ANDROID',
        brand: 'Android',
        model: 'Android Device',
        osVersion: 'Android',
        appVersion: appVersion,
        serialNumber: _firstValidSerial([androidId, installationId]) ?? '',
      );
    }

    if (!kIsWeb && Platform.isIOS) {
      IosDeviceInfo? ios;
      try {
        ios = await deviceInfo.iosInfo.timeout(_pluginTimeout);
      } catch (_) {}

      if (ios != null) {
        return buildFromIos(
          model: ios.model,
          utsnameMachine: ios.utsname.machine,
          systemVersion: ios.systemVersion,
          identifierForVendor: ios.identifierForVendor,
          appVersion: appVersion,
          installationId: installationId,
        );
      }

      return DeviceMetadata(
        platform: 'IOS',
        brand: 'Apple',
        model: 'iPhone',
        osVersion: 'iOS',
        appVersion: appVersion,
        serialNumber: _firstValidSerial([installationId]) ?? '',
      );
    }

    final osVer = DeviceMetadata.sanitizeHeaderValue(
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    );
    return DeviceMetadata(
      platform: 'OTHER',
      brand: Platform.operatingSystem,
      model: Platform.localHostname.isNotEmpty
          ? Platform.localHostname
          : Platform.operatingSystem,
      osVersion: osVer ?? Platform.operatingSystem,
      appVersion: appVersion,
      serialNumber: _firstValidSerial([installationId]) ?? '',
    );
  }

  /// Pure builder for Android device fields (exposed for unit testing).
  static DeviceMetadata buildFromAndroid({
    required String manufacturer,
    required String brand,
    required String model,
    String device = '',
    String product = '',
    required String osRelease,
    required int sdkInt,
    required String serialNumber,
    String? androidId,
    required String fingerprint,
    required String buildId,
    required String hardware,
    required String appVersion,
    String? installationId,
  }) {
    final rawBrand = !DeviceMetadata.isInvalidLiteral(manufacturer)
        ? manufacturer.trim()
        : (!DeviceMetadata.isInvalidLiteral(brand) ? brand.trim() : 'Android');
    final formattedBrand = _capitalizeIfLowercase(rawBrand);

    final resolvedModel =
        _firstValid([model, device, product]) ?? 'Android Device';

    final rel = osRelease.trim();
    final osVer = (rel.isNotEmpty && sdkInt > 0)
        ? 'Android $rel (API $sdkInt)'
        : (rel.isNotEmpty
              ? 'Android $rel'
              : (sdkInt > 0 ? 'Android API $sdkInt' : 'Android'));

    final resolvedSerial = _firstValidSerial([
          serialNumber,
          androidId,
          fingerprint,
          buildId,
          hardware,
          installationId,
        ]) ??
        '';

    return DeviceMetadata(
      platform: 'ANDROID',
      brand: formattedBrand,
      model: resolvedModel,
      osVersion: osVer,
      appVersion: appVersion,
      serialNumber: resolvedSerial,
    );
  }

  /// Pure builder for iOS device fields (exposed for unit testing).
  static DeviceMetadata buildFromIos({
    required String model,
    required String utsnameMachine,
    required String systemVersion,
    String? identifierForVendor,
    required String appVersion,
    String? installationId,
  }) {
    final resolvedModel =
        _firstValid([utsnameMachine, model]) ?? 'iOS Device';
    final ver = systemVersion.trim();
    return DeviceMetadata(
      platform: 'IOS',
      brand: 'Apple',
      model: resolvedModel,
      osVersion: ver.isNotEmpty ? 'iOS $ver' : 'iOS',
      appVersion: appVersion,
      serialNumber:
          _firstValidSerial([identifierForVendor, installationId]) ?? '',
    );
  }

  static Future<String> _readAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform().timeout(_pluginTimeout);
      final ver = info.version.trim();
      final build = info.buildNumber.trim();
      if (ver.isNotEmpty && build.isNotEmpty) return '$ver+$build';
      if (ver.isNotEmpty) return ver;
    } catch (_) {}
    return '1.0.2+3';
  }

  static Future<String?> _readAndroidId() async {
    try {
      final id = await _deviceInfoChannel
          .invokeMethod<String>('getAndroidId')
          .timeout(_pluginTimeout);
      if (!DeviceMetadata.isInvalidLiteral(id)) {
        return id!.trim();
      }
    } catch (_) {}
    return null;
  }

  static String? _firstValid(List<String?> candidates) {
    for (final c in candidates) {
      final cleaned = DeviceMetadata.sanitizeHeaderValue(c);
      if (cleaned != null) return cleaned;
    }
    return null;
  }

  static String? _firstValidSerial(List<String?> candidates) {
    for (final c in candidates) {
      final cleaned = DeviceMetadata.sanitizeHeaderValue(c);
      if (cleaned == null) continue;
      // Reject well-known placeholder serials
      if (cleaned == '00000000' || cleaned == '9774d56d682e549c') continue;
      return cleaned;
    }
    return null;
  }

  static String _capitalizeIfLowercase(String value) {
    if (value.isEmpty) return value;
    if (value == value.toLowerCase()) {
      return '${value[0].toUpperCase()}${value.substring(1)}';
    }
    return value;
  }
}
