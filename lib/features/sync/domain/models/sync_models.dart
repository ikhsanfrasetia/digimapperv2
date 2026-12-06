import 'dart:convert';

class SyncOutboxItem {
  final int? id;
  final String operationId;
  final String entityKind; // TRACK | WAYPOINT | FIELD_MARKING | LINE | POLYGON
  final String localTable;
  final int? localId;
  final String clientUuid;
  final String operation; // CREATE | UPDATE | DELETE
  final int baseVersion;
  final String? payloadJson;
  final String status; // pending | synced | conflict | failed
  final int attempts;
  final String? lastError;
  final DateTime? lastAttemptAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SyncOutboxItem({
    this.id,
    required this.operationId,
    required this.entityKind,
    required this.localTable,
    this.localId,
    required this.clientUuid,
    required this.operation,
    this.baseVersion = 0,
    this.payloadJson,
    this.status = 'pending',
    this.attempts = 0,
    this.lastError,
    this.lastAttemptAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SyncOutboxItem.fromMap(Map<String, dynamic> map) {
    return SyncOutboxItem(
      id: map['id'] as int?,
      operationId: map['operation_id'] as String,
      entityKind: map['entity_kind'] as String,
      localTable: map['local_table'] as String,
      localId: map['local_id'] as int?,
      clientUuid: map['client_uuid'] as String,
      operation: map['operation'] as String,
      baseVersion: (map['base_version'] as int?) ?? 0,
      payloadJson: map['payload_json'] as String?,
      status: (map['status'] as String?) ?? 'pending',
      attempts: (map['attempts'] as int?) ?? 0,
      lastError: map['last_error'] as String?,
      lastAttemptAt: map['last_attempt_at'] != null
          ? DateTime.tryParse(map['last_attempt_at'].toString())
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class SyncConflict {
  final String id;
  final String entityKind;
  final String clientUuid;
  final int? serverVersion;
  final int? clientVersion;
  final Map<String, dynamic> serverPayload;
  final Map<String, dynamic> clientPayload;
  final String? reason;
  final String status; // OPEN | RESOLVED
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const SyncConflict({
    required this.id,
    required this.entityKind,
    required this.clientUuid,
    this.serverVersion,
    this.clientVersion,
    this.serverPayload = const {},
    this.clientPayload = const {},
    this.reason,
    this.status = 'OPEN',
    required this.createdAt,
    this.resolvedAt,
  });

  String get displayName {
    final sName = serverPayload['name']?.toString();
    final cName = clientPayload['name']?.toString();
    return (cName != null && cName.isNotEmpty)
        ? cName
        : (sName != null && sName.isNotEmpty ? sName : clientUuid);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'entity_kind': entityKind,
      'client_uuid': clientUuid,
      'server_version': serverVersion,
      'client_version': clientVersion,
      'server_payload_json': jsonEncode(serverPayload),
      'client_payload_json': jsonEncode(clientPayload),
      'reason': reason,
      'status': status,
      'created_at': createdAt.toIso8601String(),
      'resolved_at': resolvedAt?.toIso8601String(),
    };
  }

  factory SyncConflict.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic> decodeMap(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(raw);
          if (parsed is Map) return Map<String, dynamic>.from(parsed);
        } catch (_) {}
      }
      if (raw is Map) return Map<String, dynamic>.from(raw);
      return const {};
    }

    return SyncConflict(
      id: map['id'].toString(),
      entityKind: (map['entity_kind'] ?? 'UNKNOWN').toString(),
      clientUuid: (map['client_uuid'] ?? '').toString(),
      serverVersion: (map['server_version'] as num?)?.toInt(),
      clientVersion: (map['client_version'] as num?)?.toInt(),
      serverPayload: decodeMap(map['server_payload_json']),
      clientPayload: decodeMap(map['client_payload_json']),
      reason: map['reason']?.toString(),
      status: (map['status'] ?? 'OPEN').toString(),
      createdAt: map['created_at'] != null
          ? (DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      resolvedAt: map['resolved_at'] != null
          ? DateTime.tryParse(map['resolved_at'].toString())
          : null,
    );
  }

  factory SyncConflict.fromApiJson(Map<String, dynamic> raw) {
    Map<String, dynamic> asMap(dynamic v) {
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
      return const {};
    }

    return SyncConflict(
      id: (raw['id'] ?? raw['conflict_id'] ?? '').toString(),
      entityKind: (raw['entity_kind'] ?? raw['entityKind'] ?? 'UNKNOWN')
          .toString()
          .toUpperCase(),
      clientUuid: (raw['client_uuid'] ?? raw['clientUuid'] ?? '').toString(),
      serverVersion:
          (raw['server_version'] as num?)?.toInt() ??
          (raw['serverVersion'] as num?)?.toInt(),
      clientVersion:
          (raw['client_version'] as num?)?.toInt() ??
          (raw['clientVersion'] as num?)?.toInt(),
      serverPayload: asMap(raw['server_payload'] ?? raw['serverPayload']),
      clientPayload: asMap(raw['client_payload'] ?? raw['clientPayload']),
      reason: (raw['reason'] ?? raw['message'])?.toString(),
      status: (raw['status'] ?? 'OPEN').toString().toUpperCase(),
      createdAt: raw['created_at'] != null
          ? (DateTime.tryParse(raw['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      resolvedAt: raw['resolved_at'] != null
          ? DateTime.tryParse(raw['resolved_at'].toString())
          : null,
    );
  }
}

class MobilePackage {
  final String id;
  final String name;
  final String? description;
  final String packageType; // 'BASEMAP' | 'LAYER' | 'BUNDLE'
  final String? version;
  final String? checksumSha256;
  final int? fileSize;
  final String? projectId;
  final String? localPath;
  final List<String> extractedPaths;
  final String status; // 'available' | 'downloading' | 'ready' | 'update_available' | 'error'
  final DateTime? downloadedAt;
  final DateTime updatedAt;
  final Map<String, dynamic> metadata;

  const MobilePackage({
    required this.id,
    required this.name,
    this.description,
    this.packageType = 'BUNDLE',
    this.version,
    this.checksumSha256,
    this.fileSize,
    this.projectId,
    this.localPath,
    this.extractedPaths = const [],
    this.status = 'available',
    this.downloadedAt,
    required this.updatedAt,
    this.metadata = const {},
  });

  bool get isDownloaded => status == 'ready' && extractedPaths.isNotEmpty;

  String get formattedSize {
    final s = fileSize ?? 0;
    if (s <= 0) return '-';
    if (s < 1024) return '$s B';
    if (s < 1024 * 1024) return '${(s / 1024).toStringAsFixed(1)} KB';
    return '${(s / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'package_type': packageType,
      'version': version,
      'checksum_sha256': checksumSha256,
      'file_size': fileSize,
      'project_id': projectId,
      'local_path': localPath,
      'extracted_paths_json': jsonEncode(extractedPaths),
      'status': status,
      'downloaded_at': downloadedAt?.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'metadata_json': metadata.isNotEmpty ? jsonEncode(metadata) : null,
    };
  }

  factory MobilePackage.fromMap(Map<String, dynamic> map) {
    List<String> paths = const [];
    final rawPaths = map['extracted_paths_json'];
    if (rawPaths is String && rawPaths.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPaths);
        if (decoded is List) {
          paths = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    Map<String, dynamic> meta = const {};
    final rawMeta = map['metadata_json'];
    if (rawMeta is String && rawMeta.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    return MobilePackage(
      id: map['id'].toString(),
      name: (map['name'] ?? 'Paket Peta').toString(),
      description: map['description']?.toString(),
      packageType: (map['package_type'] ?? 'BUNDLE').toString(),
      version: map['version']?.toString(),
      checksumSha256: map['checksum_sha256']?.toString(),
      fileSize: (map['file_size'] as num?)?.toInt(),
      projectId: map['project_id']?.toString(),
      localPath: map['local_path']?.toString(),
      extractedPaths: paths,
      status: (map['status'] ?? 'available').toString(),
      downloadedAt: map['downloaded_at'] != null
          ? DateTime.tryParse(map['downloaded_at'].toString())
          : null,
      updatedAt: map['updated_at'] != null
          ? (DateTime.tryParse(map['updated_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      metadata: meta,
    );
  }

  factory MobilePackage.fromApiJson(Map<String, dynamic> raw) {
    Map<String, dynamic> meta = const {};
    if (raw['metadata'] is Map) {
      meta = Map<String, dynamic>.from(raw['metadata'] as Map);
    }
    return MobilePackage(
      id: (raw['id'] ?? raw['package_id'] ?? '').toString(),
      name: (raw['name'] ?? raw['title'] ?? 'Paket Peta').toString(),
      description: raw['description']?.toString(),
      packageType:
          (raw['package_type'] ?? raw['packageType'] ?? raw['type'] ?? 'BUNDLE')
              .toString()
              .toUpperCase(),
      version: raw['version']?.toString(),
      checksumSha256:
          (raw['checksum_sha256'] ?? raw['checksum'] ?? raw['sha256'])
              ?.toString(),
      fileSize:
          (raw['file_size'] as num?)?.toInt() ??
          (raw['fileSize'] as num?)?.toInt() ??
          (raw['size_bytes'] as num?)?.toInt(),
      projectId: (raw['project_id'] ?? raw['projectId'])?.toString(),
      updatedAt: raw['updated_at'] != null
          ? (DateTime.tryParse(raw['updated_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      metadata: meta,
    );
  }

  MobilePackage copyWith({
    String? id,
    String? name,
    String? description,
    String? packageType,
    String? version,
    String? checksumSha256,
    int? fileSize,
    String? projectId,
    String? localPath,
    List<String>? extractedPaths,
    String? status,
    DateTime? downloadedAt,
    DateTime? updatedAt,
    Map<String, dynamic>? metadata,
  }) {
    return MobilePackage(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      packageType: packageType ?? this.packageType,
      version: version ?? this.version,
      checksumSha256: checksumSha256 ?? this.checksumSha256,
      fileSize: fileSize ?? this.fileSize,
      projectId: projectId ?? this.projectId,
      localPath: localPath ?? this.localPath,
      extractedPaths: extractedPaths ?? this.extractedPaths,
      status: status ?? this.status,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      metadata: metadata ?? this.metadata,
    );
  }
}

class SyncSummary {
  final int pendingCount;
  final int conflictCount;
  final DateTime? lastSyncedAt;
  final bool isSyncing;
  final String? lastError;

  const SyncSummary({
    this.pendingCount = 0,
    this.conflictCount = 0,
    this.lastSyncedAt,
    this.isSyncing = false,
    this.lastError,
  });

  SyncSummary copyWith({
    int? pendingCount,
    int? conflictCount,
    DateTime? lastSyncedAt,
    bool? isSyncing,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncSummary(
      pendingCount: pendingCount ?? this.pendingCount,
      conflictCount: conflictCount ?? this.conflictCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSyncing: isSyncing ?? this.isSyncing,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class SyncExecutionResult {
  final int pushedCount;
  final int pulledCount;
  final int conflictCount;
  final int uploadedPhotosCount;

  const SyncExecutionResult({
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.conflictCount = 0,
    this.uploadedPhotosCount = 0,
  });
}
