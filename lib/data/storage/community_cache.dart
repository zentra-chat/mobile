import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/index.dart';

/// Keeps the last community list on disk so the server rail can paint at
/// launch instead of waiting for the API.
abstract class CommunityCache {
  Future<List<Community>?> load(String scope);
  Future<void> save(String scope, List<Community> communities);
}

class FileCommunityCache implements CommunityCache {
  FileCommunityCache();

  /// Uses [directory] instead of the platform support directory. For tests.
  @visibleForTesting
  FileCommunityCache.withDirectory(Directory directory) {
    _directory = Future.value(directory);
  }

  Future<Directory>? _directory;

  Future<Directory> _cacheDirectory() {
    return _directory ??= _openDirectory();
  }

  Future<Directory> _openDirectory() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}communities');
    await dir.create(recursive: true);
    return dir;
  }

  File _file(Directory dir, String scope) {
    final name = scope.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return File('${dir.path}${Platform.pathSeparator}$name.json');
  }

  @override
  Future<List<Community>?> load(String scope) async {
    try {
      final file = _file(await _cacheDirectory(), scope);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.isEmpty) return null;
      final list = jsonDecode(raw) as List;
      return list
          .map((item) => Community.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Failed to read cached communities: $e');
      return null;
    }
  }

  @override
  Future<void> save(String scope, List<Community> communities) async {
    try {
      final file = _file(await _cacheDirectory(), scope);
      // Written aside and renamed so a reader never sees partial JSON.
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        jsonEncode(communities.map((community) => community.toJson()).toList()),
        flush: true,
      );
      await temp.rename(file.path);
    } catch (e) {
      debugPrint('Failed to cache communities: $e');
    }
  }
}
