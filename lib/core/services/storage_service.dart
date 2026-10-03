import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorageService {
  static Future<String> getAppDirectory() async {
    final directory = await getApplicationDocumentsDirectory();
    return directory.path;
  }

  static Future<String> getMapsDirectory() async {
    final root = await getAppDirectory();
    final path = p.join(root, 'maps');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<String> getTracksDirectory() async {
    final root = await getAppDirectory();
    final path = p.join(root, 'tracks');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<String> getExportsDirectory() async {
    final root = await getAppDirectory();
    final path = p.join(root, 'exports');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<String> getPhotosDirectory() async {
    final root = await getAppDirectory();
    final path = p.join(root, 'field_photos');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<String> getPhotosDirectoryForMarking(int markingId) async {
    final root = await getPhotosDirectory();
    final path = p.join(root, 'marking_$markingId');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<String> getPhotosDirectoryForWaypoint(int waypointId) async {
    final root = await getPhotosDirectory();
    final path = p.join(root, 'waypoint_$waypointId');
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  /// Creates an isolated temporary directory in system temp that can be deleted after use.
  static Future<Directory> createTempDirectory([String prefix = 'digimapper_temp_']) async {
    return await Directory.systemTemp.createTemp(prefix);
  }
}
