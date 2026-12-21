import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Disk cache for remote images, keyed by URL.
///
/// Uploaded images get a new URL every time they change (the backend puts a
/// timestamp in the object name), so a cached entry is normally correct
/// forever. Entries are still revalidated at most once a day with a
/// conditional request, so an image replaced behind a stable URL is picked up
/// as well.
class ImageDiskCache {
  ImageDiskCache._();

  static final ImageDiskCache instance = ImageDiskCache._();

  /// Uses [directory] instead of the platform cache directory. For tests.
  @visibleForTesting
  ImageDiskCache.withDirectory(Directory directory) {
    _directory = Future.value(directory);
  }

  static const _revalidateAfter = Duration(hours: 24);
  static const _maxAge = Duration(days: 30);
  static const _maxBytes = 64 * 1024 * 1024;

  // No interceptors: these are CDN files, not API calls, so no auth header.
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  Future<Directory>? _directory;
  Future<void>? _pruning;
  final Map<String, Future<File?>> _downloads = {};
  final Map<String, Future<bool>> _refreshes = {};
  final Set<String> _checkedThisRun = {};

  Future<Directory> _cacheDirectory() {
    return _directory ??= _openDirectory();
  }

  Future<Directory> _openDirectory() async {
    final root = await getApplicationCacheDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}images');
    await dir.create(recursive: true);
    _pruning ??= _prune(dir);
    return dir;
  }

  /// The cached file for [url], or null when nothing is cached yet.
  Future<File?> cached(String url) async {
    final entry = await _read(url);
    if (entry == null) return null;
    unawaited(_touch(entry.file));
    return entry.file;
  }

  /// Downloads [url] and stores it, returning the stored file.
  Future<File?> download(String url) {
    final pending = _downloads[url];
    if (pending != null) return pending;
    final future = _download(url).whenComplete(() {
      _downloads.remove(url);
    });
    _downloads[url] = future;
    return future;
  }

  /// Checks the server for a newer copy of a cached [url].
  ///
  /// Returns true when the stored image was replaced. The check runs at most
  /// once per URL per app run, and only when the entry is older than a day.
  Future<bool> refresh(String url) {
    final pending = _refreshes[url];
    if (pending != null) return pending;
    if (_downloads.containsKey(url)) return Future.value(false);
    if (!_checkedThisRun.add(url)) return Future.value(false);
    final future = _refresh(url).whenComplete(() {
      _refreshes.remove(url);
    });
    _refreshes[url] = future;
    return future;
  }

  Future<File?> _download(String url) async {
    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null) return null;
      return _store(url, Uint8List.fromList(bytes), response.headers);
    } catch (e) {
      debugPrint('Failed to download image $url: $e');
      return null;
    }
  }

  Future<bool> _refresh(String url) async {
    final entry = await _read(url);
    if (entry == null) return false;
    final checkedAt = entry.checkedAt;
    if (checkedAt != null &&
        DateTime.now().difference(checkedAt) < _revalidateAfter) {
      return false;
    }
    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {
            if (entry.etag != null) HttpHeaders.ifNoneMatchHeader: entry.etag!,
            if (entry.lastModified != null)
              HttpHeaders.ifModifiedSinceHeader: entry.lastModified!,
          },
          validateStatus: (status) => status == 200 || status == 304,
        ),
      );
      if (response.statusCode == HttpStatus.notModified) {
        await _writeMeta(url, entry, checkedAt: DateTime.now());
        return false;
      }
      final bytes = response.data;
      if (bytes == null) return false;
      await _store(url, Uint8List.fromList(bytes), response.headers);
      return true;
    } catch (e) {
      debugPrint('Failed to refresh cached image $url: $e');
      return false;
    }
  }

  Future<File> _store(String url, Uint8List bytes, Headers headers) async {
    final dir = await _cacheDirectory();
    final base = _fileBase(dir, url);
    final image = File('$base.bin');
    // Written aside and renamed so readers never see a half-written file.
    final temp = File('$base.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(image.path);
    await _writeMeta(
      url,
      _Entry(
        file: image,
        etag: headers.value(HttpHeaders.etagHeader),
        lastModified: headers.value(HttpHeaders.lastModifiedHeader),
        checkedAt: DateTime.now(),
      ),
    );
    return image;
  }

  Future<_Entry?> _read(String url) async {
    try {
      final dir = await _cacheDirectory();
      final base = _fileBase(dir, url);
      final image = File('$base.bin');
      if (!await image.exists()) return null;
      var meta = <String, dynamic>{};
      final metaFile = File('$base.json');
      if (await metaFile.exists()) {
        final raw = await metaFile.readAsString();
        if (raw.isNotEmpty) {
          meta = jsonDecode(raw) as Map<String, dynamic>;
        }
      }
      final checkedAt = meta['checkedAt'];
      return _Entry(
        file: image,
        etag: meta['etag'] as String?,
        lastModified: meta['lastModified'] as String?,
        checkedAt: checkedAt is int
            ? DateTime.fromMillisecondsSinceEpoch(checkedAt)
            : null,
      );
    } catch (e) {
      debugPrint('Failed to read cached image $url: $e');
      return null;
    }
  }

  Future<void> _writeMeta(
    String url,
    _Entry entry, {
    DateTime? checkedAt,
  }) async {
    try {
      final dir = await _cacheDirectory();
      final meta = File('${_fileBase(dir, url)}.json');
      await meta.writeAsString(
        jsonEncode({
          'url': url,
          'etag': entry.etag,
          'lastModified': entry.lastModified,
          'checkedAt': (checkedAt ?? entry.checkedAt)?.millisecondsSinceEpoch,
        }),
        flush: true,
      );
    } catch (e) {
      debugPrint('Failed to write image cache metadata $url: $e');
    }
  }

  // Keeps frequently used images from being pruned for age.
  Future<void> _touch(File file) async {
    try {
      final stat = await file.stat();
      final now = DateTime.now();
      if (now.difference(stat.modified) > const Duration(days: 1)) {
        await file.setLastModified(now);
      }
    } catch (e) {
      debugPrint('Failed to touch cached image ${file.path}: $e');
    }
  }

  // Drops expired entries and trims the directory back under the size cap,
  // oldest first. Runs once per launch, off the UI path.
  Future<void> _prune(Directory dir) async {
    try {
      final now = DateTime.now();
      final images = <({File file, FileStat stat})>[];
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final isImage = entity.path.endsWith('.bin');
        final isMeta = entity.path.endsWith('.json');
        final stat = await entity.stat();
        final expired = now.difference(stat.modified) > _maxAge;
        if (!isImage && !isMeta) {
          // Leftover from an interrupted write. Old ones only, since a
          // download in flight may still own a fresh one.
          if (expired) await entity.delete();
          continue;
        }
        if (expired) {
          await entity.delete();
          continue;
        }
        if (isImage) images.add((file: entity, stat: stat));
      }

      var total = images.fold<int>(0, (sum, image) => sum + image.stat.size);
      if (total <= _maxBytes) return;
      images.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
      for (final image in images) {
        if (total <= _maxBytes) break;
        total -= image.stat.size;
        await image.file.delete();
        final meta = File(
          '${image.file.path.substring(0, image.file.path.length - 4)}.json',
        );
        if (await meta.exists()) await meta.delete();
      }
    } catch (e) {
      debugPrint('Failed to prune the image cache: $e');
    }
  }

  String _fileBase(Directory dir, String url) {
    return '${dir.path}${Platform.pathSeparator}${_hash(url)}';
  }

  // Two 32-bit hashes joined, so the name is stable across runs and platforms
  // (String.hashCode is not) and stays within filename limits for long URLs.
  String _hash(String value) {
    var fnv = 0x811c9dc5;
    var djb = 5381;
    for (final byte in utf8.encode(value)) {
      fnv = ((fnv ^ byte) * 0x01000193) & 0xFFFFFFFF;
      djb = ((djb * 33) + byte) & 0xFFFFFFFF;
    }
    return '${fnv.toRadixString(16).padLeft(8, '0')}'
        '${djb.toRadixString(16).padLeft(8, '0')}';
  }
}

class _Entry {
  const _Entry({
    required this.file,
    this.etag,
    this.lastModified,
    this.checkedAt,
  });

  final File file;
  final String? etag;
  final String? lastModified;
  final DateTime? checkedAt;
}
