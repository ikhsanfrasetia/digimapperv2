import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a user profile entity in Firestore `/users/{userId}`.
///
/// Complies with Firestore Security Rules v2:
/// - `userId`: Primary key matching Firebase Auth UID.
/// - `email`: User's authenticated email.
/// - `displayName`: User's full name.
/// - `contactPhone`: Contact telephone / WhatsApp.
/// - `role`: Hardcoded to 'USER' on client creation.
/// - `customerId`: Customer association (backend-controlled).
/// - `activeLicenseId`: Active license association (backend-controlled).
/// - `createdAt`: Timestamp when the user profile was created.
/// - `updatedAt`: Optional timestamp when modified by backend.
class UserProfile {
  final String userId;
  final String email;
  final String displayName;
  final String contactPhone;
  final String role;
  final String? customerId;
  final String? activeLicenseId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const UserProfile({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.contactPhone,
    this.role = 'USER',
    this.customerId,
    this.activeLicenseId,
    this.createdAt,
    this.updatedAt,
  });

  /// Serializes into the EXACT initial create payload required by Security Rules v2:
  /// `request.resource.data.keys().hasOnly(['userId', 'email', 'displayName', 'contactPhone', 'role', 'customerId', 'activeLicenseId', 'createdAt'])`
  Map<String, dynamic> toInitialCreateMap() {
    return {
      'userId': userId,
      'email': email,
      'displayName': displayName,
      'contactPhone': contactPhone,
      'role': 'USER',
      'customerId': null,
      'activeLicenseId': null,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  /// Serializes mutable fields for client profile update:
  /// `request.resource.data.diff(resource.data).affectedKeys().hasOnly(['displayName', 'contactPhone'])`
  Map<String, dynamic> toUpdateMap() {
    return {
      'displayName': displayName,
      'contactPhone': contactPhone,
    };
  }

  factory UserProfile.fromFirestore(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data() ?? {};
    return UserProfile.fromMap(snapshot.id, data);
  }

  factory UserProfile.fromMap(String docId, Map<String, dynamic> map) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    return UserProfile(
      userId: map['userId'] as String? ?? docId,
      email: map['email'] as String? ?? '',
      displayName: map['displayName'] as String? ?? '',
      contactPhone: map['contactPhone'] as String? ?? '',
      role: map['role'] as String? ?? 'USER',
      customerId: map['customerId'] as String?,
      activeLicenseId: map['activeLicenseId'] as String?,
      createdAt: parseTimestamp(map['createdAt']),
      updatedAt: parseTimestamp(map['updatedAt']),
    );
  }

  UserProfile copyWith({
    String? userId,
    String? email,
    String? displayName,
    String? contactPhone,
    String? role,
    String? customerId,
    String? activeLicenseId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      userId: userId ?? this.userId,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      contactPhone: contactPhone ?? this.contactPhone,
      role: role ?? this.role,
      customerId: customerId ?? this.customerId,
      activeLicenseId: activeLicenseId ?? this.activeLicenseId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
