/// Represents a trial request entity from Central Backend API (`/api/v1/trial-requests`).
class TrialRequest {
  final String requestId;
  final String userId;
  final String contactEmail;
  final String accountType; // 'PERSONAL' | 'ENTERPRISE'
  final String customerName;
  final String estateName;
  final String contactPerson;
  final String contactPhone;
  final String purpose;
  final int requestedDurationDays;
  final DateTime? requestedAt;
  final Map<String, String> deviceInfo;
  final String status; // 'PENDING_APPROVAL' | 'APPROVED' | 'REJECTED'
  final String notificationStatus;
  final int notificationAttemptCount;
  final String? notificationTokenId;
  final String? customerId;
  final String? organizationId;
  final String? licenseId;
  final String? decisionReason;
  final DateTime? approvedAt;
  final DateTime? rejectedAt;

  const TrialRequest({
    this.requestId = '',
    this.userId = '',
    this.contactEmail = '',
    this.accountType = 'PERSONAL',
    required this.customerName,
    required this.estateName,
    required this.contactPerson,
    required this.contactPhone,
    required this.purpose,
    this.requestedDurationDays = 14,
    this.requestedAt,
    this.deviceInfo = const {},
    this.status = 'PENDING_APPROVAL',
    this.notificationStatus = 'PENDING',
    this.notificationAttemptCount = 0,
    this.notificationTokenId,
    this.customerId,
    this.organizationId,
    this.licenseId,
    this.decisionReason,
    this.approvedAt,
    this.rejectedAt,
  });

  /// Alias kept for backward compatibility with UI/tests.
  String? get rejectionReason => decisionReason;

  bool get isPending => status.toUpperCase() == 'PENDING_APPROVAL';
  bool get isApproved => status.toUpperCase() == 'APPROVED';
  bool get isRejected => status.toUpperCase() == 'REJECTED';

  /// Request body for `POST /api/v1/trial-requests` matching Customer Portal.
  Map<String, dynamic> toApiCreatePayload() {
    return {
      'account_type': accountType.toUpperCase(),
      'customer_name': customerName.trim(),
      'estate_name': estateName.trim(),
      'contact_person': contactPerson.trim(),
      'contact_phone': contactPhone.trim(),
      'purpose': purpose.trim(),
      'requested_duration_days': requestedDurationDays,
    };
  }

  factory TrialRequest.fromApiJson(Map<String, dynamic> rawJson) {
    final map = rawJson['data'] is Map
        ? Map<String, dynamic>.from(rawJson['data'] as Map)
        : rawJson;
    final reqMap = map['trial_request'] is Map
        ? Map<String, dynamic>.from(map['trial_request'] as Map)
        : (map['request'] is Map
            ? Map<String, dynamic>.from(map['request'] as Map)
            : map);

    return TrialRequest.fromMap(
      (reqMap['id'] ?? reqMap['request_id'] ?? reqMap['requestId'] ?? '')
          .toString(),
      reqMap,
    );
  }

  factory TrialRequest.fromMap(String docId, Map<String, dynamic> map) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is DateTime) return val;
      if (val is String && val.trim().isNotEmpty) {
        return DateTime.tryParse(val.trim());
      }
      if (val is num) {
        return DateTime.fromMillisecondsSinceEpoch(val.toInt());
      }
      return null;
    }

    final rawDevInfo = map['deviceInfo'] ?? map['device_info'];
    final devMap = <String, String>{};
    if (rawDevInfo is Map) {
      rawDevInfo.forEach((k, v) {
        devMap[k.toString()] = v?.toString() ?? '';
      });
    }

    final reason = (map['decision_reason'] ??
            map['decisionReason'] ??
            map['rejection_reason'] ??
            map['rejectionReason'])
        ?.toString();

    return TrialRequest(
      requestId: (map['id'] ?? map['request_id'] ?? map['requestId'] ?? docId)
          .toString(),
      userId: (map['user_id'] ?? map['userId'] ?? '').toString(),
      contactEmail: (map['contact_email'] ?? map['contactEmail'] ?? map['email'] ?? '').toString(),
      accountType: (map['account_type'] ?? map['accountType'] ?? 'PERSONAL')
          .toString()
          .toUpperCase(),
      customerName: (map['customer_name'] ?? map['customerName'] ?? '').toString(),
      estateName: (map['estate_name'] ?? map['estateName'] ?? '').toString(),
      contactPerson: (map['contact_person'] ?? map['contactPerson'] ?? '').toString(),
      contactPhone: (map['contact_phone'] ?? map['contactPhone'] ?? '').toString(),
      purpose: (map['purpose'] ?? '').toString(),
      requestedDurationDays:
          (map['requested_duration_days'] as num?)?.toInt() ??
          (map['requestedDurationDays'] as num?)?.toInt() ??
          14,
      requestedAt: parseTimestamp(
        map['created_at'] ?? map['requested_at'] ?? map['requestedAt'],
      ),
      deviceInfo: devMap,
      status: (map['status'] ?? 'PENDING_APPROVAL').toString().toUpperCase(),
      notificationStatus:
          (map['notification_status'] ?? map['notificationStatus'] ?? 'PENDING')
              .toString(),
      notificationAttemptCount:
          (map['notificationAttemptCount'] as num?)?.toInt() ?? 0,
      notificationTokenId: map['notificationTokenId']?.toString(),
      customerId: (map['customer_id'] ?? map['customerId'])?.toString(),
      organizationId:
          (map['organization_id'] ?? map['organizationId'])?.toString(),
      licenseId: (map['license_id'] ?? map['licenseId'])?.toString(),
      decisionReason: (reason != null && reason.trim().isNotEmpty) ? reason : null,
      approvedAt: parseTimestamp(map['approved_at'] ?? map['approvedAt']),
      rejectedAt: parseTimestamp(map['rejected_at'] ?? map['rejectedAt']),
    );
  }
}

/// Active published trial package option from `GET /api/v1/public/trial-packages`.
class TrialPackageOption {
  final String id;
  final String name;
  final int durationDays;
  final int? maxSeats;
  final bool isDefault;
  final String status;

  const TrialPackageOption({
    this.id = '',
    required this.name,
    required this.durationDays,
    this.maxSeats,
    this.isDefault = false,
    this.status = 'PUBLISHED',
  });

  String get dropdownLabel => '$name ($durationDays Hari)';

  /// Used ONLY when `GET /api/v1/public/trial-packages` fails or device is offline.
  static const List<TrialPackageOption> defaultFallbackPackages = [
    TrialPackageOption(id: 'fallback-7', name: 'Uji Singkat', durationDays: 7),
    TrialPackageOption(
      id: 'fallback-14',
      name: 'Default Trial',
      durationDays: 14,
      isDefault: true,
    ),
    TrialPackageOption(id: 'fallback-30', name: 'Pilot Project', durationDays: 30),
    TrialPackageOption(
      id: 'fallback-60',
      name: 'Survey Musiman',
      durationDays: 60,
    ),
    TrialPackageOption(
      id: 'fallback-90',
      name: 'Maksimal Trial',
      durationDays: 90,
    ),
  ];

  static int? _parseInt(dynamic val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String && val.trim().isNotEmpty) {
      return int.tryParse(val.trim());
    }
    return null;
  }

  static bool _parseBool(dynamic val) {
    if (val is bool) return val;
    if (val is num) return val == 1;
    if (val is String) return val.trim().toLowerCase() == 'true' || val.trim() == '1';
    return false;
  }

  static TrialPackageOption? fromApiPackageJson(Map<String, dynamic> rawPkg) {
    final pkgStatus = rawPkg['status']?.toString().toUpperCase();
    if (pkgStatus != null &&
        pkgStatus.isNotEmpty &&
        pkgStatus != 'PUBLISHED' &&
        pkgStatus != 'ACTIVE') {
      return null;
    }

    final name = (rawPkg['name'] ?? rawPkg['title'] ?? '').toString().trim();
    if (name.isEmpty) return null;

    final isDefault =
        _parseBool(rawPkg['is_default']) || _parseBool(rawPkg['isDefault']);
    final id = (rawPkg['id'] ?? rawPkg['package_id'] ?? name).toString();

    int? publishedDuration;
    int? publishedMaxSeats;
    String publishedStatus = 'PUBLISHED';

    final versionsRaw = rawPkg['versions'];
    if (versionsRaw is List) {
      for (final item in versionsRaw) {
        if (item is! Map) continue;
        final v = Map<String, dynamic>.from(item);
        final vStatus = (v['status'] ?? '').toString().toUpperCase();
        if (vStatus != 'PUBLISHED') continue;
        final days = _parseInt(v['duration_days'] ?? v['durationDays']);
        if (days == null || days < 1) continue;
        publishedDuration = days;
        publishedMaxSeats = _parseInt(v['max_seats'] ?? v['maxSeats']);
        publishedStatus = vStatus;
      }
    } else {
      final fallbackDays =
          _parseInt(rawPkg['duration_days'] ?? rawPkg['durationDays']);
      if (fallbackDays != null && fallbackDays >= 1) {
        publishedDuration = fallbackDays;
        publishedMaxSeats =
            _parseInt(rawPkg['max_seats'] ?? rawPkg['maxSeats']);
      }
    }

    if (publishedDuration == null) return null;

    return TrialPackageOption(
      id: id,
      name: name,
      durationDays: publishedDuration,
      maxSeats: publishedMaxSeats,
      isDefault: isDefault,
      status: publishedStatus,
    );
  }

  static List<TrialPackageOption> parseListFromApi(Map<String, dynamic> rawJson) {
    dynamic rawList = rawJson['data'] ?? rawJson['packages'] ?? rawJson['items'];
    if (rawList is Map) {
      rawList = rawList['items'] ?? rawList['packages'] ?? rawList['data'];
    }
    if (rawList is! List) return const [];

    final byDuration = <int, TrialPackageOption>{};
    final orderedKeys = <int>[];
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final parsed = fromApiPackageJson(Map<String, dynamic>.from(entry));
      if (parsed == null) continue;
      final existing = byDuration[parsed.durationDays];
      if (existing == null) {
        byDuration[parsed.durationDays] = parsed;
        orderedKeys.add(parsed.durationDays);
      } else if (parsed.isDefault && !existing.isDefault) {
        byDuration[parsed.durationDays] = parsed;
      }
    }
    return orderedKeys.map((k) => byDuration[k]!).toList();
  }
}
