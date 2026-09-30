/// Mapping session entity tracking the lifecycle of a tree mapping run.

enum MappingSessionStatus { active, paused, finished }

class TreeMappingSession {
  final String id;
  final String projectId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final MappingSessionStatus status;
  final String positionSource;
  final int treeCount;
  final DateTime createdAt;

  const TreeMappingSession({
    required this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.startedAt,
    this.endedAt,
    this.status = MappingSessionStatus.active,
    this.positionSource = 'GNSS',
    this.treeCount = 0,
    required this.createdAt,
  });

  TreeMappingSession copyWith({
    String? id,
    String? projectId,
    DateTime? startedAt,
    DateTime? endedAt,
    MappingSessionStatus? status,
    String? positionSource,
    int? treeCount,
    DateTime? createdAt,
  }) {
    return TreeMappingSession(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      status: status ?? this.status,
      positionSource: positionSource ?? this.positionSource,
      treeCount: treeCount ?? this.treeCount,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'project_id': projectId,
      'started_at': startedAt.toIso8601String(),
      'ended_at': endedAt?.toIso8601String(),
      'status': status.name,
      'position_source': positionSource,
      'tree_count': treeCount,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory TreeMappingSession.fromMap(Map<String, dynamic> map) {
    return TreeMappingSession(
      id: map['id'] as String,
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      startedAt: DateTime.parse(map['started_at'] as String),
      endedAt: map['ended_at'] != null
          ? DateTime.parse(map['ended_at'] as String)
          : null,
      status: MappingSessionStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => MappingSessionStatus.active,
      ),
      positionSource: map['position_source'] as String? ?? 'GNSS',
      treeCount: (map['tree_count'] as int?) ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
