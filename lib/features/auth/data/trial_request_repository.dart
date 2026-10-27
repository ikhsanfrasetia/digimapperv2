import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../domain/models/trial_request.dart';
import '../domain/services/device_identity_service.dart';

/// Repository for creating and reading trial request documents in Firestore `/trial_requests/{requestId}`.
///
/// Complies with Security Rules v2:
/// - Create only permitted when user is authenticated, email is verified, and payload schema is 100% compliant.
/// - Client cannot update or delete trial request documents.
class TrialRequestRepository {
  final FirebaseFirestore _firestore;

  TrialRequestRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _requestsCollection =>
      _firestore.collection('trial_requests');

  /// Submits a new trial request.
  Future<void> submitTrialRequest(TrialRequest request) async {
    // Validate duration bounds (1 to 90 days)
    if (request.requestedDurationDays < 1 ||
        request.requestedDurationDays > 90) {
      throw ArgumentError('Durasi permohonan harus antara 1 hingga 90 hari.');
    }

    // Validate installationId UUID v4 format
    final installationId = request.deviceInfo['installationId'] ?? '';
    if (!DeviceIdentityService.isValidUuidV4(installationId)) {
      throw ArgumentError('Format installationId tidak valid (harus UUID v4).');
    }

    final payload = request.toInitialCreateMap();
    debugPrint(
      '[TRIAL_DEBUG] firestore set start path=trial_requests/${request.requestId}',
    );
    debugPrint('[TRIAL_DEBUG] payload keys=${payload.keys.toList()}');

    try {
      await _requestsCollection.doc(request.requestId).set(payload);
      debugPrint('[TRIAL_DEBUG] firestore set SUCCESS');
    } on FirebaseException catch (e) {
      debugPrint(
        '[TRIAL_DEBUG] firestore set ERROR code=${e.code} message=${e.message}',
      );
      throw Exception(
        'Gagal mengirimkan permohonan lisensi trial: [${e.code}] ${e.message}',
      );
    } catch (e) {
      debugPrint('[TRIAL_DEBUG] firestore set ERROR code=unknown message=$e');
      throw Exception('Gagal mengirimkan permohonan lisensi trial: $e');
    }
  }

  /// Fetches a trial request by its document ID.
  Future<TrialRequest?> getTrialRequest(String requestId) async {
    try {
      final doc = await _requestsCollection.doc(requestId).get();
      if (!doc.exists) return null;
      return TrialRequest.fromFirestore(doc);
    } catch (e) {
      throw Exception('Gagal mengambil status permohonan: $e');
    }
  }

  /// Realtime stream of a specific trial request document.
  Stream<TrialRequest?> watchTrialRequest(String requestId) {
    return _requestsCollection.doc(requestId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return TrialRequest.fromFirestore(doc);
    });
  }

  /// Realtime stream for the latest trial request of a user.
  Stream<List<TrialRequest>> watchUserTrialRequests(String userId) {
    return _requestsCollection
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
          // Sort the complete user result locally: no composite index is needed,
          // and an arbitrary limit cannot hide a newer renewal request.
          return newestFirst(snapshot.docs.map(TrialRequest.fromFirestore));
        });
  }

  static List<TrialRequest> newestFirst(Iterable<TrialRequest> requests) {
    final sorted = requests.toList();
    sorted.sort((a, b) {
      DateTime timestamp(TrialRequest request) {
        final millis = int.tryParse(
          request.requestId.split('_').elementAtOrNull(1) ?? '',
        );
        return request.requestedAt ??
            DateTime.fromMillisecondsSinceEpoch(millis ?? 0);
      }

      final byTime = timestamp(b).compareTo(timestamp(a));
      return byTime != 0 ? byTime : b.requestId.compareTo(a.requestId);
    });
    return sorted;
  }
}
