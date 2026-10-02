import 'package:flutter/foundation.dart';
import '../../tracking/data/track_database.dart';
import '../domain/models/estate.dart';
import '../domain/models/afdeling.dart';
import '../domain/models/block.dart';

/// Repository responsible for Plantation Hierarchy CRUD operations.
///
/// Manages Estate → Afdeling → Block hierarchy within project scope.
/// All operations are project-isolated — entities always belong
/// to a specific project via `project_id` foreign key.
///
/// This repository follows the same pattern as [ProjectRepository]:
/// a thin layer over [TrackDatabase] that adds business logging
/// and encapsulates database access.
class PlantationRepository {
  final TrackDatabase _db;

  PlantationRepository({TrackDatabase? db})
      : _db = db ?? TrackDatabase.instance;

  // ==================== ESTATE OPERATIONS ====================

  /// Retrieves all estates belonging to the specified project.
  Future<List<Estate>> getEstatesByProject(String projectId) async {
    return await _db.getEstatesByProject(projectId);
  }

  /// Retrieves a specific estate by its UUID.
  Future<Estate?> getEstateById(String id) async {
    return await _db.getEstateById(id);
  }

  /// Inserts a new estate into the database.
  Future<void> insertEstate(Estate estate) async {
    await _db.insertEstate(estate);
    debugPrint('[PlantationRepository] Inserted estate: ${estate.id} (${estate.name})');
  }

  /// Updates an existing estate's metadata.
  Future<int> updateEstate(Estate estate) async {
    final updated = estate.copyWith(updatedAt: DateTime.now());
    final count = await _db.updateEstate(updated);
    debugPrint('[PlantationRepository] Updated estate: ${estate.id}, affected rows: $count');
    return count;
  }

  /// Deletes an estate and its entire subtree (afdelings + blocks via CASCADE).
  Future<void> deleteEstate(String id) async {
    await _db.deleteEstate(id);
    debugPrint('[PlantationRepository] Deleted estate: $id (cascade: afdelings, blocks)');
  }

  // ==================== AFDELING OPERATIONS ====================

  /// Retrieves all afdelings belonging to a specific estate.
  Future<List<Afdeling>> getAfdelingsByEstate(String estateId) async {
    return await _db.getAfdelingsByEstate(estateId);
  }

  /// Retrieves all afdelings in a project (flat list, all estates).
  Future<List<Afdeling>> getAfdelingsByProject(String projectId) async {
    return await _db.getAfdelingsByProject(projectId);
  }

  /// Retrieves a specific afdeling by its UUID.
  Future<Afdeling?> getAfdelingById(String id) async {
    return await _db.getAfdelingById(id);
  }

  /// Inserts a new afdeling into the database.
  Future<void> insertAfdeling(Afdeling afdeling) async {
    await _db.insertAfdeling(afdeling);
    debugPrint('[PlantationRepository] Inserted afdeling: ${afdeling.id} (${afdeling.name})');
  }

  /// Updates an existing afdeling's metadata.
  Future<int> updateAfdeling(Afdeling afdeling) async {
    final updated = afdeling.copyWith(updatedAt: DateTime.now());
    final count = await _db.updateAfdeling(updated);
    debugPrint('[PlantationRepository] Updated afdeling: ${afdeling.id}, affected rows: $count');
    return count;
  }

  /// Deletes an afdeling and its blocks (via CASCADE).
  Future<void> deleteAfdeling(String id) async {
    await _db.deleteAfdeling(id);
    debugPrint('[PlantationRepository] Deleted afdeling: $id (cascade: blocks)');
  }

  // ==================== BLOCK OPERATIONS ====================

  /// Retrieves all blocks belonging to a specific afdeling.
  Future<List<Block>> getBlocksByAfdeling(String afdelingId) async {
    return await _db.getBlocksByAfdeling(afdelingId);
  }

  /// Retrieves all blocks in a project (flat list, all afdelings).
  Future<List<Block>> getBlocksByProject(String projectId) async {
    return await _db.getBlocksByProject(projectId);
  }

  /// Retrieves a specific block by its UUID.
  Future<Block?> getBlockById(String id) async {
    return await _db.getBlockById(id);
  }

  /// Inserts a new block into the database.
  Future<void> insertBlock(Block block) async {
    await _db.insertBlock(block);
    debugPrint('[PlantationRepository] Inserted block: ${block.id} (${block.code})');
  }

  /// Updates an existing block's metadata.
  Future<int> updateBlock(Block block) async {
    final updated = block.copyWith(updatedAt: DateTime.now());
    final count = await _db.updateBlock(updated);
    debugPrint('[PlantationRepository] Updated block: ${block.id}, affected rows: $count');
    return count;
  }

  /// Deletes a single block.
  Future<void> deleteBlock(String id) async {
    await _db.deleteBlock(id);
    debugPrint('[PlantationRepository] Deleted block: $id');
  }

  // ==================== HIERARCHY QUERIES ====================

  /// Returns the full hierarchy tree for a project:
  /// List of estates, each with its afdelings, each with its blocks.
  ///
  /// This is a convenience method for rendering the full tree view.
  /// It performs 3 queries total (not N+1).
  Future<List<EstateWithChildren>> getHierarchyByProject(String projectId) async {
    final estates = await _db.getEstatesByProject(projectId);
    final afdelings = await _db.getAfdelingsByProject(projectId);
    final blocks = await _db.getBlocksByProject(projectId);

    // Group afdelings by estate_id
    final afdelingsByEstate = <String, List<Afdeling>>{};
    for (final afd in afdelings) {
      afdelingsByEstate.putIfAbsent(afd.estateId, () => []).add(afd);
    }

    // Group blocks by afdeling_id
    final blocksByAfdeling = <String, List<Block>>{};
    for (final blk in blocks) {
      blocksByAfdeling.putIfAbsent(blk.afdelingId, () => []).add(blk);
    }

    return estates.map((estate) {
      final estateAfdelings = afdelingsByEstate[estate.id] ?? [];
      return EstateWithChildren(
        estate: estate,
        afdelings: estateAfdelings.map((afd) {
          return AfdelingWithBlocks(
            afdeling: afd,
            blocks: blocksByAfdeling[afd.id] ?? [],
          );
        }).toList(),
      );
    }).toList();
  }
}

/// Projection of an Estate with its child Afdelings (each with Blocks).
///
/// Used for tree-view rendering without N+1 queries.
class EstateWithChildren {
  final Estate estate;
  final List<AfdelingWithBlocks> afdelings;

  const EstateWithChildren({
    required this.estate,
    required this.afdelings,
  });

  /// Total block count across all afdelings.
  int get totalBlocks => afdelings.fold(0, (sum, a) => sum + a.blocks.length);
}

/// Projection of an Afdeling with its child Blocks.
class AfdelingWithBlocks {
  final Afdeling afdeling;
  final List<Block> blocks;

  const AfdelingWithBlocks({
    required this.afdeling,
    required this.blocks,
  });
}
