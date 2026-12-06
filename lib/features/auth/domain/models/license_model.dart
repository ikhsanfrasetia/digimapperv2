enum LicenseStatus {
  active,
  expired,
  suspended,
  revoked,
  unknown;

  static LicenseStatus fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'ACTIVE':
        return LicenseStatus.active;
      case 'EXPIRED':
        return LicenseStatus.expired;
      case 'SUSPENDED':
        return LicenseStatus.suspended;
      case 'REVOKED':
        return LicenseStatus.revoked;
      default:
        return LicenseStatus.unknown;
    }
  }

  String toDbString() {
    switch (this) {
      case LicenseStatus.active:
        return 'ACTIVE';
      case LicenseStatus.expired:
        return 'EXPIRED';
      case LicenseStatus.suspended:
        return 'SUSPENDED';
      case LicenseStatus.revoked:
        return 'REVOKED';
      case LicenseStatus.unknown:
        return 'UNKNOWN';
    }
  }
}

/// Represents a license/subscription entity used for online and offline entitlement gating.
class LicenseModel {
  final String licenseId;
  final String licenseKey;
  final String customerId;
  final String userId;
  final String type; // e.g. 'TRIAL', 'COMMERCIAL'
  final LicenseStatus status;
  final int durationDays;
  final int offlineGraceDays;
  final List<String> features;
  final DateTime? issuedAt;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final DateTime? lastVerifiedAt;

  const LicenseModel({
    required this.licenseId,
    required this.licenseKey,
    required this.customerId,
    required this.userId,
    this.type = 'TRIAL',
    this.status = LicenseStatus.active,
    this.durationDays = 30,
    this.offlineGraceDays = 14,
    this.features = const [
      'FEATURE_MAP_VIEW',
      'FEATURE_POINT_SURVEY',
      'FEATURE_TRACK_RECORD',
      'FEATURE_OFFLINE_STORAGE',
    ],
    this.issuedAt,
    this.startsAt,
    this.expiresAt,
    this.lastVerifiedAt,
  });

  /// Checks whether the license is currently valid (Active and not expired by date).
  bool get isValid => isValidAt(DateTime.now());

  bool get isTrial => type.toUpperCase() == 'TRIAL';

  bool isExpiredAt(DateTime now) =>
      expiresAt != null && !now.isBefore(expiresAt!);

  bool isValidAt(DateTime now) {
    if (status != LicenseStatus.active) return false;
    if (isTrial && expiresAt == null) return false;
    if (expiresAt == null) return true;
    return now.isBefore(expiresAt!);
  }

  /// Calculates remaining days before expiration.
  int get remainingDays {
    if (expiresAt == null) return 0;
    final diff = expiresAt!.difference(DateTime.now()).inDays;
    return diff < 0 ? 0 : diff;
  }

  factory LicenseModel.fromMap(String docId, Map<String, dynamic> map) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is DateTime) return val;
      if (val is String) return DateTime.tryParse(val);
      if (val is num) return DateTime.fromMillisecondsSinceEpoch(val.toInt());
      return null;
    }

    final rawFeatures = map['features'];
    final featuresList = <String>[];
    if (rawFeatures is List) {
      for (final f in rawFeatures) {
        if (f != null) featuresList.add(f.toString());
      }
    }

    return LicenseModel(
      licenseId: (map['license_id'] ?? map['licenseId'] ?? docId).toString(),
      licenseKey: (map['license_key'] ?? map['licenseKey'] ?? '').toString(),
      customerId: (map['customer_id'] ?? map['customerId'] ?? '').toString(),
      userId: (map['user_id'] ?? map['userId'] ?? '').toString(),
      type: (map['type'] ?? 'TRIAL').toString(),
      status: LicenseStatus.fromString(map['status']?.toString()),
      durationDays:
          (map['duration_days'] as num?)?.toInt() ??
          (map['durationDays'] as num?)?.toInt() ??
          30,
      offlineGraceDays:
          (map['offline_grace_days'] as num?)?.toInt() ??
          (map['offlineGraceDays'] as num?)?.toInt() ??
          14,
      features: featuresList.isNotEmpty
          ? featuresList
          : const [
              'FEATURE_MAP_VIEW',
              'FEATURE_POINT_SURVEY',
              'FEATURE_TRACK_RECORD',
              'FEATURE_OFFLINE_STORAGE',
            ],
      issuedAt: parseTimestamp(map['issued_at'] ?? map['issuedAt']),
      startsAt: parseTimestamp(map['starts_at'] ?? map['startsAt']),
      expiresAt: parseTimestamp(map['expires_at'] ?? map['expiresAt']),
      lastVerifiedAt: parseTimestamp(
        map['last_verified_at'] ?? map['lastVerifiedAt'],
      ),
    );
  }
}
