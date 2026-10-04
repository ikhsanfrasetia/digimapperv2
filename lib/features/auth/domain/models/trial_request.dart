import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a trial request entity in Firestore `/trial_requests/{requestId}`.
///
/// Complies with Firestore Security Rules v2:
/// - `requestId`: Matches document ID.
/// - `userId`: Matches Firebase Auth UID.
/// - `contactEmail`: Matches Firebase Auth email.
/// - `status`: 'PENDING_APPROVAL', 'APPROVED', or 'REJECTED'.
/// - `notificationStatus`: 'PENDING', 'SENDING', 'SENT', or 'FAILED'.
/// - `deviceInfo`: Strict map containing deviceModel, osVersion, appVersion, installationId (UUID v4).
class TrialRequest {
  final String requestId;
  final String userId;
  final String contactEmail;
  final String customerName;
  final String estateName;
  final String contactPerson;
  final String contactPhone;
  final String purpose;
  final int requestedDurationDays;
  final DateTime? requestedAt;
  final Map<String, String> deviceInfo;
  final String status;
  final String notificationStatus;
  final int notificationAttemptCount;
  final String? notificationTokenId;
  final String? customerId;
  final String? licenseId;
  final String? rejectionReason;
  final DateTime? approvedAt;
  final DateTime? rejectedAt;

  const TrialRequest({
    required this.requestId,
    required this.userId,
    required this.contactEmail,
    required this.customerName,
    required this.estateName,
    required this.contactPerson,
    required this.contactPhone,
    required this.purpose,
    required this.requestedDurationDays,
    this.requestedAt,
    required this.deviceInfo,
    this.status = 'PENDING_APPROVAL',
    this.notificationStatus = 'PENDING',
    this.notificationAttemptCount = 0,
    this.notificationTokenId,
    this.customerId,
    this.licenseId,
    this.rejectionReason,
    this.approvedAt,
    this.rejectedAt,
  });

  /// Serializes into the EXACT initial create payload required by Security Rules v2:
  /// Keys allowed: `['requestId', 'userId', 'contactEmail', 'customerName', 'estateName', 'contactPerson', 'contactPhone', 'purpose', 'requestedDurationDays', 'requestedAt', 'deviceInfo', 'status', 'notificationStatus', 'notificationAttemptCount', 'notificationTokenId', 'customerId', 'licenseId']`
  Map<String, dynamic> toInitialCreateMap() {
    return {
      'requestId': requestId,
      'userId': userId,
      'contactEmail': contactEmail,
      'customerName': customerName,
      'estateName': estateName,
      'contactPerson': contactPerson,
      'contactPhone': contactPhone,
      'purpose': purpose,
      'requestedDurationDays': requestedDurationDays,
      'requestedAt': FieldValue.serverTimestamp(),
      'deviceInfo': {
        'deviceModel': deviceInfo['deviceModel'] ?? 'Unknown Device',
        'osVersion': deviceInfo['osVersion'] ?? '-',
        'appVersion': deviceInfo['appVersion'] ?? '1.0.0+1',
        'installationId': deviceInfo['installationId'] ?? '',
      },
      'status': 'PENDING_APPROVAL',
      'notificationStatus': 'PENDING',
      'notificationAttemptCount': 0,
      'notificationTokenId': null,
      'customerId': null,
      'licenseId': null,
    };
  }

  factory TrialRequest.fromFirestore(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data() ?? {};
    return TrialRequest.fromMap(snapshot.id, data);
  }

  factory TrialRequest.fromMap(String docId, Map<String, dynamic> map) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    final rawDevInfo = map['deviceInfo'];
    final devMap = <String, String>{};
    if (rawDevInfo is Map) {
      rawDevInfo.forEach((k, v) {
        devMap[k.toString()] = v?.toString() ?? '';
      });
    }

    return TrialRequest(
      requestId: map['requestId'] as String? ?? docId,
      userId: map['userId'] as String? ?? '',
      contactEmail: map['contactEmail'] as String? ?? '',
      customerName: map['customerName'] as String? ?? '',
      estateName: map['estateName'] as String? ?? '',
      contactPerson: map['contactPerson'] as String? ?? '',
      contactPhone: map['contactPhone'] as String? ?? '',
      purpose: map['purpose'] as String? ?? '',
      requestedDurationDays: (map['requestedDurationDays'] as num?)?.toInt() ?? 30,
      requestedAt: parseTimestamp(map['requestedAt']),
      deviceInfo: devMap,
      status: map['status'] as String? ?? 'PENDING_APPROVAL',
      notificationStatus: map['notificationStatus'] as String? ?? 'PENDING',
      notificationAttemptCount: (map['notificationAttemptCount'] as num?)?.toInt() ?? 0,
      notificationTokenId: map['notificationTokenId'] as String?,
      customerId: map['customerId'] as String?,
      licenseId: map['licenseId'] as String?,
      rejectionReason: map['rejectionReason'] as String?,
      approvedAt: parseTimestamp(map['approvedAt']),
      rejectedAt: parseTimestamp(map['rejectedAt']),
    );
  }
}
