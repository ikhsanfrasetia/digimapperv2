import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/models/license_model.dart';

/// Repository for reading licenses from Firestore `/licenses/{licenseId}`.
///
/// Complies with Security Rules v2:
/// - Client can ONLY read license where `resource.data.userId == request.auth.uid`.
/// - Client cannot create, update, or delete licenses.
class LicenseRepository {
  final FirebaseFirestore _firestore;

  LicenseRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _licensesCollection =>
      _firestore.collection('licenses');

  /// Fetches a license document by its licenseId.
  Future<LicenseModel?> getLicense(String licenseId) async {
    if (licenseId.trim().isEmpty) return null;

    try {
      final doc = await _licensesCollection.doc(licenseId).get();
      if (!doc.exists) return null;
      return LicenseModel.fromMap(doc.id, doc.data() ?? const {});
    } catch (e) {
      throw Exception('Gagal membaca data lisensi: $e');
    }
  }

  /// Realtime stream of a license document by its licenseId.
  Stream<LicenseModel?> watchLicense(String licenseId) {
    if (licenseId.trim().isEmpty) {
      return Stream.value(null);
    }

    return _licensesCollection.doc(licenseId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return LicenseModel.fromMap(doc.id, doc.data() ?? const {});
    });
  }
}
