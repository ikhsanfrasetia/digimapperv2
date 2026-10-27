import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/offline_basemap_meta.dart';

class OfflineBasemapRegistry {
  static const String _indexFileName = 'basemap_meta_index.json';
  static final Map<String, Future<void>> _queues = {};
  final String? baseDirectoryPath;
  OfflineBasemapRegistry({this.baseDirectoryPath});
  static final OfflineBasemapRegistry instance = OfflineBasemapRegistry();

  Future<File> _getIndexFile() async {
    final path =
        baseDirectoryPath ??
        p.join((await getApplicationDocumentsDirectory()).path, 'basemaps');
    final directory = Directory(path);
    await directory.create(recursive: true);
    return File(p.join(path, _indexFileName));
  }

  Future<T> _locked<T>(Future<T> Function(File) operation) async {
    final file = await _getIndexFile();
    final key = p.normalize(p.absolute(file.path));
    final previous = _queues[key] ?? Future<void>.value();
    final release = Completer<void>();
    _queues[key] = release.future;
    await previous;
    try {
      // Recover an interrupted replacement before serving readers or writers.
      final backup = File('${file.path}.bak');
      if (!await file.exists() && await backup.exists()) {
        await backup.rename(file.path);
      }
      return await operation(file);
    } finally {
      release.complete();
      if (identical(_queues[key], release.future)) _queues.remove(key);
    }
  }

  Future<List<OfflineBasemapMeta>> _read(File file) async {
    if (!await file.exists()) return [];
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) {
      throw const FormatException('Index peta offline kosong/rusak.');
    }
    final json = jsonDecode(raw);
    if (json is! List) {
      throw const FormatException('Index peta offline tidak valid.');
    }
    // Fail closed on malformed entries; never replace a damaged index with []
    // or lose missing-file references during an unrelated write.
    return json
        .map(
          (item) => OfflineBasemapMeta.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<void> _write(File file, List<OfflineBasemapMeta> entries) async {
    final temporary = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    await temporary.writeAsString(
      jsonEncode(entries.map((m) => m.toJson()).toList()),
      flush: true,
    );
    if (await backup.exists()) await backup.delete();
    final hadOriginal = await file.exists();
    if (hadOriginal) await file.rename(backup.path);
    try {
      await temporary.rename(file.path);
    } catch (_) {
      if (hadOriginal && await backup.exists()) await backup.rename(file.path);
      rethrow;
    }
    // Replacement succeeded. A leftover backup is harmless and recoverable.
    try {
      if (await backup.exists()) await backup.delete();
    } catch (_) {}
  }

  Future<void> init() async {
    await _getIndexFile();
  }

  Future<List<OfflineBasemapMeta>> loadAll() => _locked((file) async {
    final all = await _read(file);
    return all.where((m) => File(m.filePath).existsSync()).toList();
  });

  Future<List<OfflineBasemapMeta>> loadByProject(String projectId) async =>
      (await loadAll()).where((m) => m.projectId == projectId).toList();
  Future<List<OfflineBasemapMeta>> getByProject(String projectId) =>
      loadByProject(projectId);
  Future<OfflineBasemapMeta?> getById(String id) async =>
      (await loadAll()).where((m) => m.id == id).firstOrNull;

  Future<void> save(OfflineBasemapMeta meta) => _locked((file) async {
    final all = await _read(file);
    final collision = all
        .where((m) => m.id == meta.id && m.projectId != meta.projectId)
        .firstOrNull;
    if (collision != null) {
      throw StateError('ID peta sudah dimiliki proyek lain.');
    }
    final path = p.normalize(p.absolute(meta.filePath));
    final existing = all
        .where(
          (m) =>
              m.projectId == meta.projectId &&
              p.equals(p.normalize(p.absolute(m.filePath)), path),
        )
        .firstOrNull;
    // Selecting/linking an existing path must retain its download identity.
    final entry = existing == null
        ? meta
        : meta.copyWith(id: existing.id, createdAt: existing.createdAt);
    await _write(file, [
      entry,
      ...all.where((m) => m.id != entry.id && m.id != meta.id),
    ]);
  });

  Future<void> register(OfflineBasemapMeta meta) => save(meta);

  /// Removing metadata can be used for compensation without deleting its file.
  Future<bool> delete(String id, {String? projectId, bool deleteFile = true}) =>
      _locked((file) async {
        final all = await _read(file);
        final target = all
            .where(
              (m) =>
                  m.id == id && (projectId == null || m.projectId == projectId),
            )
            .firstOrNull;
        if (target == null) return false;
        final remaining = all.where((m) => m.id != target.id).toList();
        final path = p.normalize(p.absolute(target.filePath));
        final shared = remaining.any(
          (m) => p.equals(p.normalize(p.absolute(m.filePath)), path),
        );
        final managed = p.isWithin(
          p.normalize(p.absolute(file.parent.path)),
          path,
        );
        await _write(file, remaining);
        try {
          if (deleteFile && managed && !shared && await File(path).exists()) {
            await File(path).delete();
          }
        } catch (_) {
          await _write(file, all);
          rethrow;
        }
        return true;
      });

  Future<bool> deleteBasemap(String id) => delete(id);
  static Future<List<OfflineBasemapMeta>> staticLoadAll() => instance.loadAll();
  static Future<List<OfflineBasemapMeta>> staticLoadByProject(
    String projectId,
  ) => instance.loadByProject(projectId);
  static Future<OfflineBasemapMeta?> staticGetById(String id) =>
      instance.getById(id);
  static Future<void> staticSave(OfflineBasemapMeta meta) =>
      instance.save(meta);
  static Future<bool> staticDelete(String id) => instance.delete(id);
}
