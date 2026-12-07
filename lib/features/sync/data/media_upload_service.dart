import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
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
  /// Maximum file size per uploaded photo (strictly `< 300 KB`).
  static const int maxUploadBytes = 300 * 1024;
  static const List<int> _targetMaxDimensions = [1600, 1280, 1024, 800, 640, 480];
  static const List<int> _jpegQualities = [85, 72, 60, 48, 36, 25];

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

  /// Compresses image bytes to JPEG strictly below [maxBytes] (default 300 KB).
  /// Returns `null` if [rawBytes] cannot be decoded as an image.
  static Uint8List? compressImageBytesUnderLimit(
    Uint8List rawBytes, {
    int maxBytes = maxUploadBytes,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return null;

    // Preserve original size on the first pass if already <= 1600px, otherwise
    // step down the longest edge while reducing JPEG quality until < maxBytes.
    final origMaxDim = decoded.width >= decoded.height ? decoded.width : decoded.height;
    final candidateDims = <int>[
      if (origMaxDim < _targetMaxDimensions.first) origMaxDim,
      ..._targetMaxDimensions.where((d) => d <= origMaxDim),
    ];

    Uint8List? bestAttempt;
    for (final maxDim in candidateDims) {
      final img.Image working;
      if (origMaxDim <= maxDim) {
        working = decoded;
      } else if (decoded.width >= decoded.height) {
        working = img.copyResize(
          decoded,
          width: maxDim,
          interpolation: img.Interpolation.average,
        );
      } else {
        working = img.copyResize(
          decoded,
          height: maxDim,
          interpolation: img.Interpolation.average,
        );
      }

      for (final quality in _jpegQualities) {
        final encoded = img.encodeJpg(
          working,
          quality: quality,
          chroma: img.JpegChroma.yuv420,
        );
        bestAttempt = encoded;
        if (encoded.length < maxBytes) {
          return encoded;
        }
      }
    }

    return bestAttempt;
  }

  Future<({File file, String uploadFileName, bool isTemporary})>
  _prepareUploadFile(File originalFile) async {
    final originalSize = await originalFile.length();
    if (originalSize < maxUploadBytes) {
      return (
        file: originalFile,
        uploadFileName: p.basename(originalFile.path),
        isTemporary: false,
      );
    }

    final rawBytes = await originalFile.readAsBytes();
    final compressed = await Isolate.run(
      () => compressImageBytesUnderLimit(rawBytes, maxBytes: maxUploadBytes),
    );
    if (compressed == null || compressed.length >= maxUploadBytes) {
      throw const ApiException(
        code: 'MEDIA_TOO_LARGE',
        message: 'Foto melebihi batas 300 KB dan gagal dikompresi.',
      );
    }

    final baseName = p.basenameWithoutExtension(originalFile.path);
    final tempName =
        'digimapper_upload_${DateTime.now().microsecondsSinceEpoch}_$baseName.jpg';
    final tempFile = File(p.join(Directory.systemTemp.path, tempName));
    await tempFile.writeAsBytes(compressed, flush: true);

    if (kDebugMode) {
      debugPrint(
        '[MediaUpload] Compressed $baseName: ${(originalSize / 1024).toStringAsFixed(1)} KB -> ${(compressed.length / 1024).toStringAsFixed(1)} KB',
      );
    }

    return (
      file: tempFile,
      uploadFileName: '$baseName.jpg',
      isTemporary: true,
    );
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
    final prepared = await _prepareUploadFile(file);
    try {
      final info = await inspectFile(prepared.file);
      final fileName = prepared.uploadFileName;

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
        file: prepared.file,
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
    } finally {
      if (prepared.isTemporary) {
        try {
          if (prepared.file.existsSync()) {
            await prepared.file.delete();
          }
        } catch (_) {}
      }
    }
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
