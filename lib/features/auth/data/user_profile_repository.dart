import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/models/user_profile.dart';

/// Repository for managing user profile documents in Firestore `/users/{userId}`.
///
/// Complies with Security Rules v2:
/// - Create requires strict `hasOnly(['userId', 'email', 'displayName', 'contactPhone', 'role', 'customerId', 'activeLicenseId', 'createdAt'])`.
/// - Update only affects `displayName` and `contactPhone`.
class UserProfileRepository {
  final FirebaseFirestore _firestore;

  UserProfileRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _usersCollection =>
      _firestore.collection('users');

  /// Fetches a user profile document by UID.
  Future<UserProfile?> getUserProfile(String userId) async {
    try {
      final doc = await _usersCollection.doc(userId).get();
      if (!doc.exists) return null;
      return UserProfile.fromFirestore(doc);
    } catch (e) {
      throw Exception('Gagal mengambil data profil pengguna: $e');
    }
  }

  /// Stream of user profile updates.
  Stream<UserProfile?> watchUserProfile(String userId) {
    return _usersCollection.doc(userId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return UserProfile.fromFirestore(doc);
    });
  }

  /// Creates initial user profile strictly adhering to Security Rules v2.
  Future<void> createUserProfile(UserProfile profile) async {
    try {
      await _usersCollection.doc(profile.userId).set(
        profile.toInitialCreateMap(),
      );
    } catch (e) {
      throw Exception('Gagal membuat dokumen profil: $e');
    }
  }

  /// Updates allowed mutable fields (`displayName`, `contactPhone`).
  Future<void> updateUserProfile({
    required String userId,
    required String displayName,
    required String contactPhone,
  }) async {
    try {
      await _usersCollection.doc(userId).update({
        'displayName': displayName.trim(),
        'contactPhone': contactPhone.trim(),
      });
    } catch (e) {
      throw Exception('Gagal memperbarui profil: $e');
    }
  }
}
