import 'package:cloud_firestore/cloud_firestore.dart';

enum DeviceStatus {
  active,
  revoked,
  unknown;

  static DeviceStatus fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'ACTIVE':
        return DeviceStatus.active;
      case 'REVOKED':
        return DeviceStatus.revoked;
      default:
        return DeviceStatus.unknown;
    }
  }

  String toDbString() {
    switch (this) {
      case DeviceStatus.active:
        return 'ACTIVE';
      case DeviceStatus.revoked:
        return 'REVOKED';
      case DeviceStatus.unknown:
        return 'UNKNOWN';
    }
  }
}

/// Represents a registered device in Firestore `/devices/{deviceId}`.
class DeviceModel {
  final String deviceId;
  final String installationId;
  final String userId;
  final String customerId;
  final String? licenseId;
  final String deviceModel;
  final String osVersion;
  final String appVersion;
  final DeviceStatus status;
  final DateTime? registeredAt;
  final DateTime? lastActiveAt;
  final DateTime? updatedAt;

  const DeviceModel({
    required this.deviceId,
    required this.installationId,
    required this.userId,
    required this.customerId,
    this.licenseId,
    this.deviceModel = 'Unknown Device',
    this.osVersion = '-',
    this.appVersion = '1.0.0+1',
    this.status = DeviceStatus.active,
    this.registeredAt,
    this.lastActiveAt,
    this.updatedAt,
  });

  bool get isActive => status == DeviceStatus.active;

  factory DeviceModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data() ?? {};
    return DeviceModel.fromMap(snapshot.id, data);
  }

  factory DeviceModel.fromMap(String docId, Map<String, dynamic> map) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    return DeviceModel(
      deviceId: map['deviceId'] as String? ?? docId,
      installationId: map['installationId'] as String? ?? '',
      userId: map['userId'] as String? ?? '',
      customerId: map['customerId'] as String? ?? '',
      licenseId: map['licenseId'] as String?,
      deviceModel: map['deviceModel'] as String? ?? 'Unknown Device',
      osVersion: map['osVersion'] as String? ?? '-',
      appVersion: map['appVersion'] as String? ?? '1.0.0+1',
      status: DeviceStatus.fromString(map['status'] as String?),
      registeredAt: parseTimestamp(map['registeredAt']),
      lastActiveAt: parseTimestamp(map['lastActiveAt']),
      updatedAt: parseTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'deviceId': deviceId,
      'installationId': installationId,
      'userId': userId,
      'customerId': customerId,
      'licenseId': licenseId,
      'deviceModel': deviceModel,
      'osVersion': osVersion,
      'appVersion': appVersion,
      'status': status.toDbString(),
      'registeredAt': registeredAt?.toIso8601String(),
      'lastActiveAt': lastActiveAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }
}
