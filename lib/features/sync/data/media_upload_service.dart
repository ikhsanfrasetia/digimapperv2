import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../../core/network/central_api_client.dart';
import '../../auth/domain/services/device_identity_service.dart';
import '../../markers/domain/models/field_marking_photo.dart';
import '../../markers/domain/models/waypoint_photo.dart';
import '../../tracking/data/track_database.dart';

typedef PresignedPutTransport = Future<int> Function({
  required Uri uploadUrl,
  required File file,
  required int fileSize,
  required String mimeType,
  required Map<String, String> headers,
});

/// Handles 3-step presigned media upload to SeaweedFS S3 via Central Backend:
/// 1. `POST /api/v1/storage/presign-upload`
/// 2. Streaming `PUT <upload_url>` directly to SeaweedFS S3
/// 3. `POST /api/v1/storage/objects/:id/confirm`
class MediaUploadService {
  final CentralApiClient _apiClient;
  final TrackDatabase _db;
  final PresignedPutTransport _putTransport;

  MediaUploadService({
    required CentralApiClient apiClient,
    TrackDatabase? db,
    PresignedPutTransport? putTransport,
  }) : _apiClient = apiClient,
       _db = db ?? TrackDatabase.instance,
       _putTransport = putTransport ?? _defaultStreamingPut;

  static Future<int> _defaultStreamingPut({
    required Uri uploadUrl,
    required File file,
    required int fileSize,
    required String mimeType,
    required Map<String, String> headers,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.putUrl(uploadUrl);
      request.headers.set(HttpHeaders.contentTypeHeader, mimeType);
      request.headers.contentLength = fileSize;
      headers.forEach((k, v) {
        final lower = k.toLowerCase();
        if (lower != 'content-length' && lower != 'host') {
          request.headers.set(k, v);
        }
      });
      await request.addStream(file.openRead());
      final response = await request.close().timeout(const Duration(minutes: 2));
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close();
    }
  }

  static Future<({int size, String sha256Hex, String mimeType})>
  inspectFile(File file) async {
    final size = await file.length();
    final output = _DigestSink();
    final input = sha256.startChunkedConversion(output);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    final digest = output.value.toString();

    final ext = p.extension(file.path).toLowerCase();
    final mimeType = switch (ext) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      _ => 'image/png',
    };
    return (size: size, sha256Hex: digest, mimeType: mimeType);
  }

  /// Uploads all pending watermarked photos (`photo_*.png`) for a `FieldMarking`.
  Future<int> uploadPhotosForFieldMarking(int markingId) async {
    final pending = await _db.getPendingUploadMarkingPhotos(markingId: markingId);
    var uploaded = 0;
    for (final photo in pending) {
      if (photo.id == null) continue;
      final ok = await _uploadMarkingPhoto(photo);
      if (ok) uploaded++;
    }
    return uploaded;
  }

  /// Uploads all pending watermarked photos for a `Waypoint`.
  Future<int> uploadPhotosForWaypoint(int waypointId) async {
    final pending = await _db.getPendingUploadWaypointPhotos(waypointId: waypointId);
    var uploaded = 0;
    for (final photo in pending) {
      if (photo.id == null) continue;
      final ok = await _uploadWaypointPhoto(photo);
      if (ok) uploaded++;
    }
    return uploaded;
  }

  /// Uploads all pending marking and waypoint photos.
  Future<int> uploadAllPendingPhotos() async {
    var uploaded = 0;
    final markingPhotos = await _db.getPendingUploadMarkingPhotos();
    for (final photo in markingPhotos) {
      if (photo.id != null && await _uploadMarkingPhoto(photo)) {
        uploaded++;
      }
    }
    final wpPhotos = await _db.getPendingUploadWaypointPhotos();
    for (final photo in wpPhotos) {
      if (photo.id != null && await _uploadWaypointPhoto(photo)) {
        uploaded++;
      }
    }
    return uploaded;
  }

  Future<bool> _uploadMarkingPhoto(FieldMarkingPhoto photo) async {
    final file = File(photo.filePath);
    if (!file.existsSync()) {
      if (kDebugMode) {
        debugPrint('[MediaUpload] Missing marking photo file: ${photo.filePath}');
      }
      return false;
    }

    final result = await _performThreeStepUpload(
      file: file,
      entityKind: 'FIELD_MARKING_PHOTO',
      clientUuid: photo.uuid ?? DeviceIdentityService.generateUuidV4(),
    );

    await _db.markFieldMarkingPhotoUploaded(
      photoId: photo.id!,
      storageObjectId: result.objectId,
      remoteUrl: result.remoteUrl,
      checksumSha256: result.checksumSha256,
      fileSize: result.fileSize,
      mimeType: result.mimeType,
    );
    return true;
  }

  Future<bool> _uploadWaypointPhoto(WaypointPhoto photo) async {
    final file = File(photo.filePath);
    if (!file.existsSync()) {
      if (kDebugMode) {
        debugPrint('[MediaUpload] Missing waypoint photo file: ${photo.filePath}');
      }
      return false;
    }

    final result = await _performThreeStepUpload(
      file: file,
      entityKind: 'WAYPOINT_PHOTO',
      clientUuid: photo.uuid ?? DeviceIdentityService.generateUuidV4(),
    );

    await _db.markWaypointPhotoUploaded(
      photoId: photo.id!,
      storageObjectId: result.objectId,
      remoteUrl: result.remoteUrl,
      checksumSha256: result.checksumSha256,
      fileSize: result.fileSize,
      mimeType: result.mimeType,
    );
    return true;
  }

  Future<
    ({
      String objectId,
      String? remoteUrl,
      String checksumSha256,
      int fileSize,
      String mimeType,
    })
  >
  _performThreeStepUpload({
    required File file,
    required String entityKind,
    required String clientUuid,
  }) async {
    final info = await inspectFile(file);
    final fileName = p.basename(file.path);

    // 1. Presign upload
    final presignResp = await _apiClient.postJson(
      '/storage/presign-upload',
      body: {
        'file_name': fileName,
        'mime_type': info.mimeType,
        'file_size': info.size,
        'checksum_sha256': info.sha256Hex,
        'entity_kind': entityKind,
        'client_uuid': clientUuid,
      },
    );

    final presignData = presignResp['data'] is Map
        ? Map<String, dynamic>.from(presignResp['data'] as Map)
        : presignResp;

    final objectId = (presignData['object_id'] ??
            presignData['storage_object_id'] ??
            presignData['id'] ??
            '')
        .toString();
    final uploadUrlStr = (presignData['upload_url'] ??
            presignData['presigned_url'] ??
            presignData['url'] ??
            '')
        .toString();

    if (objectId.isEmpty || uploadUrlStr.isEmpty) {
      throw const ApiException(
        message: 'Respons presign-upload tidak menyertakan object_id atau upload_url.',
      );
    }

    final extraHeaders = <String, String>{};
    final rawHeaders = presignData['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (v != null) extraHeaders[k.toString()] = v.toString();
      });
    }

    // 2. Streaming PUT directly to SeaweedFS S3
    final putStatus = await _putTransport(
      uploadUrl: Uri.parse(uploadUrlStr),
      file: file,
      fileSize: info.size,
      mimeType: info.mimeType,
      headers: extraHeaders,
    );
    if (putStatus < 200 || putStatus >= 300) {
      throw ApiException(
        statusCode: putStatus,
        code: 'S3_UPLOAD_FAILED',
        message: 'Upload foto ke storage gagal (HTTP $putStatus).',
      );
    }

    // 3. Confirm object upload
    final confirmResp = await _apiClient.postJson(
      '/storage/objects/$objectId/confirm',
      body: {
        'checksum_sha256': info.sha256Hex,
        'file_size': info.size,
      },
    );
    final confirmData = confirmResp['data'] is Map
        ? Map<String, dynamic>.from(confirmResp['data'] as Map)
        : confirmResp;

    final remoteUrl = (confirmData['remote_url'] ??
            confirmData['url'] ??
            confirmData['download_url'] ??
            presignData['remote_url'])
        ?.toString();

    return (
      objectId: objectId,
      remoteUrl: remoteUrl,
      checksumSha256: info.sha256Hex,
      fileSize: info.size,
      mimeType: info.mimeType,
    );
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;
  Digest get value => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
