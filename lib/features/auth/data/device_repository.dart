import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/models/device_model.dart';

/// Repository for reading devices from Firestore `/devices/{deviceId}`.
///
/// Complies with Security Rules v2:
/// - Client can ONLY read device where `resource.data.userId == request.auth.uid`.
/// - Client cannot create, update, or delete devices.
class DeviceRepository {
  final FirebaseFirestore _firestore;

  DeviceRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _devicesCollection =>
      _firestore.collection('devices');

  static String getDeviceId(String installationId) =>
      'dev_${installationId.trim().toLowerCase()}';

  /// Fetches a device document by its installationId.
  Future<DeviceModel?> getDevice(String installationId) async {
    if (installationId.trim().isEmpty) return null;

    final deviceId = getDeviceId(installationId);
    try {
      final doc = await _devicesCollection.doc(deviceId).get();
      if (!doc.exists) return null;
      return DeviceModel.fromFirestore(doc);
    } catch (e) {
      throw Exception('Gagal membaca data perangkat: $e');
    }
  }

  /// Realtime stream of a device document by its installationId.
  Stream<DeviceModel?> watchDevice(String installationId) {
    if (installationId.trim().isEmpty) {
      return Stream.value(null);
    }

    final deviceId = getDeviceId(installationId);
    return _devicesCollection.doc(deviceId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return DeviceModel.fromFirestore(doc);
    });
  }
}
