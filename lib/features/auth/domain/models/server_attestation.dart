/// Represents a cryptographically attested server response issued by Google Apps Script.
class ServerAttestation {
  final int schemaVersion;
  final String keyId;
  final String licenseId;
  final String userId;
  final String customerId;
  final String installationId;
  final String status;
  final int expiresAtMs;
  final int lastValidatedAtMs;
  final int offlineGraceDays;
  final List<String> features;
  final int serverTimeMs;
  final String nonce;
  final String signatureHex;

  const ServerAttestation({
    this.schemaVersion = 2,
    required this.keyId,
    required this.licenseId,
    required this.userId,
    required this.customerId,
    required this.installationId,
    required this.status,
    required this.expiresAtMs,
    required this.lastValidatedAtMs,
    required this.offlineGraceDays,
    required this.features,
    required this.serverTimeMs,
    required this.nonce,
    required this.signatureHex,
  });

  bool get isActive => status.toUpperCase() == 'ACTIVE';

  /// Serializes into a canonical Map with lexicographically sorted keys.
  Map<String, dynamic> toCanonicalMap() {
    final sortedFeatures = features.map((e) => e.trim()).toSet().toList()..sort();

    return {
      'customerId': customerId,
      'expiresAt': expiresAtMs,
      'features': sortedFeatures,
      'installationId': installationId.toLowerCase(),
      'keyId': keyId,
      'lastValidatedAt': lastValidatedAtMs,
      'licenseId': licenseId,
      'nonce': nonce,
      'offlineGraceDays': offlineGraceDays,
      'schemaVersion': schemaVersion,
      'serverTimeMs': serverTimeMs,
      'status': status.toUpperCase(),
      'userId': userId,
    };
  }

  factory ServerAttestation.fromMap(Map<String, dynamic> attestationMap, String signatureHex) {
    final rawFeatures = attestationMap['features'];
    final featuresList = <String>[];
    if (rawFeatures is List) {
      for (final f in rawFeatures) {
        if (f != null) featuresList.add(f.toString());
      }
    }

    return ServerAttestation(
      schemaVersion: (attestationMap['schemaVersion'] as num?)?.toInt() ?? 2,
      keyId: attestationMap['keyId'] as String? ?? 'k2026_v1',
      licenseId: attestationMap['licenseId'] as String? ?? '',
      userId: attestationMap['userId'] as String? ?? '',
      customerId: attestationMap['customerId'] as String? ?? '',
      installationId: (attestationMap['installationId'] as String? ?? '').toLowerCase(),
      status: attestationMap['status'] as String? ?? 'ACTIVE',
      expiresAtMs: (attestationMap['expiresAt'] as num?)?.toInt() ?? 0,
      lastValidatedAtMs: (attestationMap['lastValidatedAt'] as num?)?.toInt() ?? 0,
      offlineGraceDays: (attestationMap['offlineGraceDays'] as num?)?.toInt() ?? 14,
      features: featuresList,
      serverTimeMs: (attestationMap['serverTimeMs'] as num?)?.toInt() ?? 0,
      nonce: attestationMap['nonce'] as String? ?? '',
      signatureHex: signatureHex,
    );
  }
}
