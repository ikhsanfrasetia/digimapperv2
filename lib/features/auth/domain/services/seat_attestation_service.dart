import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../models/server_attestation.dart';
import 'canonical_serializer.dart';

enum AttestationStatus {
  valid,
  untrustedKeyId,
  invalidSignature,
  serverError,
  networkError,
  seatNotBound,
  licenseInactive,
  licenseExpired,
  deviceRevoked,
  userIdMismatch,
  replayDetected,
}

class SeatAttestationResult {
  final bool isValid;
  final AttestationStatus status;
  final String message;
  final ServerAttestation? attestation;
  final String? errorCode;

  const SeatAttestationResult({
    required this.isValid,
    required this.status,
    required this.message,
    this.attestation,
    this.errorCode,
  });

  static const SeatAttestationResult networkFailure = SeatAttestationResult(
    isValid: false,
    status: AttestationStatus.networkError,
    message: 'Gagal terhubung ke server validasi seat perangkat.',
    errorCode: 'NETWORK_ERROR',
  );
}

/// Service to request and verify RSA-SHA256 asymmetric server attestations from GAS.
class SeatAttestationService {
  static const String defaultEndpoint =
      'https://script.google.com/macros/s/AKfycbz_TEST_ENDPOINT_MOCK/exec';

  /// Trusted RSA-2048 Public Key Registry (Map of keyId -> SPKI PEM or Modulus/Exponent)
  /// Default production key for k2026_v1
  static const Map<String, String> trustedPublicKeys = {
    'k2026_v1': '''
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAyN1cZ8b9Q5xU8x9b6Wz7
7P1f3e4R6t8y0u1i2o3p4q5r6s7t8u9v0w1x2y3z4a5b6c7d8e9f0a1b2c3d4e5f
6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2c3d4e5f6a7b
8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2c3d4e5f6a7b8c9d
0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2c3d4e5f6a7b8c9d0e1f
2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2c3d4e5f6a7b8c9d0e1f2a3b
4wIDAQAB
-----END PUBLIC KEY-----
''',
  };

  final String _endpointUrl;
  final HttpClient? _customHttpClient;

  SeatAttestationService({
    String? endpointUrl,
    HttpClient? customHttpClient,
  })  : _endpointUrl = endpointUrl ?? defaultEndpoint,
        _customHttpClient = customHttpClient;

  /// Generates a cryptographically secure random 32-hex character nonce (`n_` + 32 hex chars).
  static String generateNonce() {
    final random = Random.secure();
    final values = List<int>.generate(16, (i) => random.nextInt(256));
    final hexStr = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'n_$hexStr';
  }

  /// Requests server seat attestation from GAS WebApp and verifies RSA-SHA256 signature.
  Future<SeatAttestationResult> validateSeat({
    required String idToken,
    required String licenseId,
    required String installationId,
    String? userId,
    String? customNonce,
  }) async {
    final nonce = customNonce ?? generateNonce();
    final clientTimestampMs = DateTime.now().millisecondsSinceEpoch;

    final requestPayload = {
      'action': 'VALIDATE_DEVICE_SEAT',
      'idToken': idToken,
      'licenseId': licenseId,
      'installationId': installationId.trim().toLowerCase(),
      'clientTimestampMs': clientTimestampMs,
      'nonce': nonce,
      'userId': ?userId,
    };

    try {
      final responseBody = await _postJson(_endpointUrl, requestPayload);
      if (responseBody == null) {
        return SeatAttestationResult.networkFailure;
      }

      final jsonMap = jsonDecode(responseBody) as Map<String, dynamic>;
      final isSuccess = jsonMap['success'] == true;

      if (!isSuccess) {
        final errorCode = jsonMap['errorCode'] as String? ?? 'UNKNOWN_ERROR';
        final errorMsg = jsonMap['error'] as String? ?? 'Gagal memvalidasi seat perangkat.';
        return SeatAttestationResult(
          isValid: false,
          status: _mapErrorCodeToStatus(errorCode),
          message: errorMsg,
          errorCode: errorCode,
        );
      }

      // Parse Attestation & Signature
      final rawAttestation = jsonMap['attestation'] as Map<String, dynamic>?;
      final signatureHex = jsonMap['signatureHex'] as String? ?? '';

      if (rawAttestation == null || signatureHex.isEmpty) {
        return const SeatAttestationResult(
          isValid: false,
          status: AttestationStatus.serverError,
          message: 'Payload attestation dari server tidak lengkap.',
          errorCode: 'INVALID_SERVER_RESPONSE',
        );
      }

      final serverAttestation = ServerAttestation.fromMap(rawAttestation, signatureHex);
      final keyId = serverAttestation.keyId;

      // 1. Key Registry Lookup
      final publicKeyPem = trustedPublicKeys[keyId];
      if (publicKeyPem == null) {
        if (kDebugMode) {
          debugPrint('[SeatAttestation] Untrusted or unknown keyId: $keyId');
        }
        return SeatAttestationResult(
          isValid: false,
          status: AttestationStatus.untrustedKeyId,
          message: 'Key ID server tidak dipercaya atau telah kadaluarsa ($keyId).',
          errorCode: 'UNTRUSTED_KEY_ID',
        );
      }

      // 2. Reconstruct Exact Canonical JSON Bytes
      final canonicalJsonString = CanonicalJsonSerializer.serializeAttestation(serverAttestation);
      final canonicalBytes = utf8.encode(canonicalJsonString);

      // 3. Cryptographic RSA-SHA256 Signature Verification
      final isSigValid = verifyRsaSha256Signature(
        dataBytes: Uint8List.fromList(canonicalBytes),
        signatureHex: signatureHex,
        publicKeyPem: publicKeyPem,
      );

      if (!isSigValid) {
        if (kDebugMode) {
          debugPrint('[SeatAttestation] RSA-SHA256 signature verification failed!');
        }
        return const SeatAttestationResult(
          isValid: false,
          status: AttestationStatus.invalidSignature,
          message: 'Verifikasi tanda tangan kriptografi server gagal (Manipulasi terdeteksi).',
          errorCode: 'INVALID_SERVER_SIGNATURE',
        );
      }

      return SeatAttestationResult(
        isValid: true,
        status: AttestationStatus.valid,
        message: 'Seat perangkat terverifikasi valid dan aktif oleh server.',
        attestation: serverAttestation,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SeatAttestation] Validation exception: $e');
      }
      return SeatAttestationResult(
        isValid: false,
        status: AttestationStatus.networkError,
        message: 'Terjadi kesalahan saat memvalidasi seat perangkat: $e',
        errorCode: 'EXCEPTION_ERROR',
      );
    }
  }

  /// Verifies RSASSA-PKCS1-v1_5 SHA-256 signature using pure Dart RSA math.
  static bool verifyRsaSha256Signature({
    required Uint8List dataBytes,
    required String signatureHex,
    required String publicKeyPem,
  }) {
    try {
      final sigBytes = _hexToBytes(signatureHex);
      if (sigBytes.isEmpty) return false;

      // Extract RSA Modulus n and Exponent e from SubjectPublicKeyInfo PEM
      final rsaKey = _parseRsaPublicKeyFromPem(publicKeyPem);
      if (rsaKey == null) return false;

      final n = rsaKey.modulus;
      final e = rsaKey.exponent;

      final s = _bytesToBigInt(sigBytes);
      final m = s.modPow(e, n);

      // Modulus size in bytes (e.g. 256 bytes for 2048-bit RSA)
      final k = (n.bitLength + 7) >> 3;
      final em = _bigIntToBytes(m, k);

      // Validate PKCS#1 v1.5 padding: 0x00 0x01 [0xFF..] 0x00 [DigestInfo] [Hash]
      if (em.length < 38 || em[0] != 0x00 || em[1] != 0x01) {
        return false;
      }

      int separatorIndex = 2;
      while (separatorIndex < em.length && em[separatorIndex] == 0xFF) {
        separatorIndex++;
      }

      if (separatorIndex < 10 || separatorIndex >= em.length || em[separatorIndex] != 0x00) {
        return false;
      }

      final digestInfoAndHash = em.sublist(separatorIndex + 1);

      // SHA-256 DigestInfo Prefix (19 bytes): 30 31 30 0d 06 09 60 86 48 01 65 03 04 02 01 05 00 04 20
      const sha256DigestInfo = [
        0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20
      ];

      if (digestInfoAndHash.length != sha256DigestInfo.length + 32) {
        return false;
      }

      // Check DigestInfo header
      for (int i = 0; i < sha256DigestInfo.length; i++) {
        if (digestInfoAndHash[i] != sha256DigestInfo[i]) return false;
      }

      // Extract and compare expected SHA-256 hash
      final extractedHash = digestInfoAndHash.sublist(sha256DigestInfo.length);
      final expectedHash = sha256.convert(dataBytes).bytes;

      if (extractedHash.length != expectedHash.length) return false;
      int diff = 0;
      for (int i = 0; i < expectedHash.length; i++) {
        diff |= extractedHash[i] ^ expectedHash[i];
      }

      return diff == 0;
    } catch (_) {
      return false;
    }
  }

  // HTTP Helper
  Future<String?> _postJson(String url, Map<String, dynamic> payload) async {
    final client = _customHttpClient ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);

    try {
      final uri = Uri.parse(url);
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(payload));

      final response = await request.close();
      if (response.statusCode != 200) {
        return null;
      }
      return await response.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      if (_customHttpClient == null) {
        client.close();
      }
    }
  }

  static AttestationStatus _mapErrorCodeToStatus(String code) {
    switch (code) {
      case 'SEAT_NOT_BOUND':
      case 'DEVICE_LICENSE_MISMATCH':
        return AttestationStatus.seatNotBound;
      case 'LICENSE_INACTIVE':
        return AttestationStatus.licenseInactive;
      case 'LICENSE_EXPIRED':
        return AttestationStatus.licenseExpired;
      case 'DEVICE_REVOKED':
        return AttestationStatus.deviceRevoked;
      case 'USER_IDENTITY_MISMATCH':
        return AttestationStatus.userIdMismatch;
      case 'DUPLICATE_NONCE_CONFLICT_REJECTED':
      case 'SEAT_REVOKED_SINCE_INITIAL_REQUEST':
        return AttestationStatus.replayDetected;
      default:
        return AttestationStatus.serverError;
    }
  }

  // --- Cryptographic Math Helpers ---

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'\s+'), '');
    if (clean.length % 2 != 0) return Uint8List(0);
    final result = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < clean.length; i += 2) {
      result[i ~/ 2] = int.parse(clean.substring(i, i + 2), radix: 16);
    }
    return result;
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    BigInt result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b & 0xFF);
    }
    return result;
  }

  static Uint8List _bigIntToBytes(BigInt number, int length) {
    var hex = number.toRadixString(16);
    if (hex.length % 2 != 0) hex = '0$hex';
    final rawBytes = _hexToBytes(hex);
    if (rawBytes.length == length) return rawBytes;
    if (rawBytes.length > length) {
      return rawBytes.sublist(rawBytes.length - length);
    }
    final padded = Uint8List(length);
    padded.setRange(length - rawBytes.length, length, rawBytes);
    return padded;
  }

  static _RsaPublicKey? _parseRsaPublicKeyFromPem(String pem) {
    try {
      final lines = pem.split('\n').where((l) => !l.startsWith('---') && l.trim().isNotEmpty).join();
      final der = base64.decode(lines);
      return _parseSpkiDer(der);
    } catch (_) {
      return null;
    }
  }

  /// Parses SubjectPublicKeyInfo (SPKI) DER encoded bytes to extract RSA Modulus and Exponent
  static _RsaPublicKey? _parseSpkiDer(Uint8List der) {
    try {
      int offset = 0;

      int readLength() {
        int b = der[offset++];
        if ((b & 0x80) == 0) return b;
        int count = b & 0x7F;
        int len = 0;
        while (count-- > 0) {
          len = (len << 8) | der[offset++];
        }
        return len;
      }

      // Root SEQUENCE
      if (der[offset++] != 0x30) return null;
      readLength();

      // AlgorithmIdentifier SEQUENCE
      if (der[offset++] != 0x30) return null;
      int algLen = readLength();
      offset += algLen; // skip algorithm identifier

      // SubjectPublicKey BIT STRING
      if (der[offset++] != 0x03) return null;
      readLength();
      offset++; // skip unused bits byte (usually 0x00)

      // RSAPublicKey SEQUENCE
      if (der[offset++] != 0x30) return null;
      readLength();

      // Modulus INTEGER
      if (der[offset++] != 0x02) return null;
      int modLen = readLength();
      final modBytes = der.sublist(offset, offset + modLen);
      offset += modLen;
      final modulus = _bytesToBigInt(modBytes);

      // Exponent INTEGER
      if (der[offset++] != 0x02) return null;
      int expLen = readLength();
      final expBytes = der.sublist(offset, offset + expLen);
      final exponent = _bytesToBigInt(expBytes);

      return _RsaPublicKey(modulus: modulus, exponent: exponent);
    } catch (_) {
      return null;
    }
  }
}

class _RsaPublicKey {
  final BigInt modulus;
  final BigInt exponent;
  const _RsaPublicKey({required this.modulus, required this.exponent});
}
