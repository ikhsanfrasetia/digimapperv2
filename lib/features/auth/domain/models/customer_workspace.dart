import 'license_model.dart';

/// Workspace & subscription payload returned by `GET /api/v1/customer/workspace`.
class CustomerWorkspace {
  final String organizationId;
  final String customerName;
  final String accountType; // 'PERSONAL' | 'ENTERPRISE'
  final String status; // 'ACTIVE', 'SUSPENDED', 'EXPIRED', etc.
  final String? licenseId;
  final String? licenseKey;
  final String licenseType; // 'TRIAL' | 'COMMERCIAL'
  final String licenseStatus; // 'ACTIVE', 'EXPIRED', etc.
  final DateTime? expiresAt;
  final int offlineGraceDays;
  final List<String> features;

  const CustomerWorkspace({
    required this.organizationId,
    required this.customerName,
    this.accountType = 'PERSONAL',
    this.status = 'ACTIVE',
    this.licenseId,
    this.licenseKey,
    this.licenseType = 'TRIAL',
    this.licenseStatus = 'ACTIVE',
    this.expiresAt,
    this.offlineGraceDays = 14,
    this.features = const [
      'FEATURE_MAP_VIEW',
      'FEATURE_POINT_SURVEY',
      'FEATURE_TRACK_RECORD',
      'FEATURE_OFFLINE_STORAGE',
    ],
  });

  bool get isActive => isActiveAt(DateTime.now());

  bool isActiveAt(DateTime now) {
    final orgOk = status.toUpperCase() == 'ACTIVE';
    final licOk = licenseStatus.toUpperCase() == 'ACTIVE';
    if (!orgOk || !licOk) return false;
    if (expiresAt != null && !now.isBefore(expiresAt!)) {
      return false;
    }
    return true;
  }

  /// Hydrates a [LicenseModel] for `OfflineEntitlementService` HMAC sealing.
  LicenseModel toLicenseModel({required String userId}) {
    final effectiveLicenseId =
        (licenseId != null && licenseId!.isNotEmpty) ? licenseId! : organizationId;
    final resolvedStatus = (status.toUpperCase() == 'ACTIVE' &&
            licenseStatus.toUpperCase() == 'ACTIVE')
        ? LicenseStatus.active
        : LicenseStatus.fromString(licenseStatus);

    return LicenseModel(
      licenseId: effectiveLicenseId,
      licenseKey: (licenseKey != null && licenseKey!.isNotEmpty)
          ? licenseKey!
          : 'DM-WS-$effectiveLicenseId',
      customerId: organizationId,
      userId: userId,
      type: licenseType,
      status: resolvedStatus,
      durationDays: expiresAt != null
          ? expiresAt!.difference(DateTime.now()).inDays.clamp(1, 3650)
          : 30,
      offlineGraceDays: offlineGraceDays,
      features: features,
      expiresAt: expiresAt,
      lastVerifiedAt: DateTime.now(),
    );
  }

  factory CustomerWorkspace.fromApiJson(Map<String, dynamic> rawJson) {
    final data = rawJson['data'] is Map
        ? Map<String, dynamic>.from(rawJson['data'] as Map)
        : rawJson;

    final orgMap = data['organization'] is Map
        ? Map<String, dynamic>.from(data['organization'] as Map)
        : (data['workspace'] is Map
            ? Map<String, dynamic>.from(data['workspace'] as Map)
            : data);

    final subMap = data['subscription'] is Map
        ? Map<String, dynamic>.from(data['subscription'] as Map)
        : (data['license'] is Map
            ? Map<String, dynamic>.from(data['license'] as Map)
            : (data['entitlement'] is Map
                ? Map<String, dynamic>.from(data['entitlement'] as Map)
                : data));

    DateTime? parseDate(dynamic val) {
      if (val is String && val.trim().isNotEmpty) {
        return DateTime.tryParse(val.trim());
      }
      if (val is num) {
        return DateTime.fromMillisecondsSinceEpoch(val.toInt());
      }
      return null;
    }

    int? parseInt(dynamic val) {
      if (val is int) return val;
      if (val is num) return val.toInt();
      if (val is String && val.trim().isNotEmpty) {
        return int.tryParse(val.trim());
      }
      return null;
    }

    final rawFeatures = subMap['features'] ?? data['features'] ?? data['permissions'];
    final featureList = <String>[];
    if (rawFeatures is List) {
      for (final f in rawFeatures) {
        if (f != null && f.toString().trim().isNotEmpty) {
          featureList.add(f.toString().trim());
        }
      }
    }

    final orgId = (orgMap['organization_id'] ??
            orgMap['organizationId'] ??
            orgMap['id'] ??
            data['organization_id'] ??
            data['organizationId'] ??
            subMap['organization_id'] ??
            data['id'] ??
            '')
        .toString();

    final rawOrgStatus = (orgMap['organization_status'] ??
            orgMap['org_status'] ??
            orgMap['status'] ??
            data['organization_status'])
        ?.toString()
        .toUpperCase();
    final rawSubStatus = (subMap['subscription_status'] ??
            subMap['subscriptionStatus'] ??
            subMap['status'] ??
            data['subscription_status'] ??
            data['subscriptionStatus'] ??
            data['license_status'] ??
            data['licenseStatus'])
        ?.toString()
        .toUpperCase();

    final licStatus = (rawSubStatus != null && rawSubStatus.isNotEmpty)
        ? rawSubStatus
        : (rawOrgStatus != null && rawOrgStatus.isNotEmpty
            ? rawOrgStatus
            : 'ACTIVE');
    final isOrgBlocked = rawOrgStatus == 'SUSPENDED' ||
        rawOrgStatus == 'REVOKED' ||
        rawOrgStatus == 'DISABLED' ||
        rawOrgStatus == 'DELETED';
    final workspaceStatus = (licStatus == 'ACTIVE' && !isOrgBlocked)
        ? 'ACTIVE'
        : (rawOrgStatus ?? licStatus);

    final rawType = (subMap['type'] ??
            subMap['subscription_type'] ??
            subMap['plan_type'] ??
            subMap['plan_code'] ??
            subMap['plan'] ??
            data['subscription_type'] ??
            data['plan_type'] ??
            data['license_type'] ??
            (subMap['is_trial'] == false || data['is_trial'] == false
                ? 'COMMERCIAL'
                : 'TRIAL'))
        .toString()
        .toUpperCase();

    return CustomerWorkspace(
      organizationId: orgId,
      customerName: (orgMap['name'] ??
              orgMap['customer_name'] ??
              orgMap['customerName'] ??
              data['customer_name'] ??
              'Workspace DigiMapper')
          .toString(),
      accountType: (orgMap['account_type'] ??
              orgMap['accountType'] ??
              data['account_type'] ??
              'PERSONAL')
          .toString()
          .toUpperCase(),
      status: workspaceStatus,
      licenseId: (subMap['license_id'] ??
              subMap['licenseId'] ??
              subMap['subscription_id'] ??
              subMap['id'] ??
              data['license_id'] ??
              data['subscription_id'])
          ?.toString(),
      licenseKey: (subMap['license_key'] ?? subMap['licenseKey'])?.toString(),
      licenseType: rawType.contains('TRIAL') ? 'TRIAL' : rawType,
      licenseStatus: licStatus,
      expiresAt: parseDate(
        subMap['ends_at'] ??
            subMap['endsAt'] ??
            subMap['expires_at'] ??
            subMap['expiresAt'] ??
            subMap['trial_ends_at'] ??
            subMap['trialEndsAt'] ??
            subMap['current_period_end'] ??
            subMap['currentPeriodEnd'] ??
            data['ends_at'] ??
            data['endsAt'] ??
            data['expires_at'] ??
            data['expiresAt'] ??
            data['trial_ends_at'] ??
            data['trialEndsAt'] ??
            data['current_period_end'],
      ),
      offlineGraceDays:
          parseInt(subMap['offline_grace_days'] ?? subMap['offlineGraceDays']) ??
          14,
      features: featureList.isNotEmpty
          ? featureList
          : const [
              'FEATURE_MAP_VIEW',
              'FEATURE_POINT_SURVEY',
              'FEATURE_TRACK_RECORD',
              'FEATURE_OFFLINE_STORAGE',
            ],
    );
  }
}
