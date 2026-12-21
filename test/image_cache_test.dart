import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentra/data/images/image_cache.dart';

void main() {
  late Directory dir;
  late HttpServer server;
  late ImageDiskCache cache;
  late String url;

  var bytes = <int>[1, 2, 3];
  var etag = '"v1"';
  final conditionalHeaders = <String?>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('image_cache_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final ifNoneMatch = request.headers.value(HttpHeaders.ifNoneMatchHeader);
      conditionalHeaders.add(ifNoneMatch);
      if (ifNoneMatch != null && ifNoneMatch == etag) {
        request.response.statusCode = HttpStatus.notModified;
        await request.response.close();
        return;
      }
      request.response.headers.set(HttpHeaders.etagHeader, etag);
      request.response.add(bytes);
      await request.response.close();
    });
    cache = ImageDiskCache.withDirectory(dir);
    url = 'http://127.0.0.1:${server.port}/icon.png';
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  // refresh() is a no-op while the sidecar says the entry is fresh, so tests
  // age it by hand.
  Future<File> ageEntry(String url) async {
    final file = await cache.cached(url);
    final meta = File('${file!.path.substring(0, file.path.length - 4)}.json');
    final json = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
    json['checkedAt'] = 0;
    await meta.writeAsString(jsonEncode(json));
    return file;
  }

  test('downloads an image and serves it from disk afterwards', () async {
    final file = await cache.download(url);
    expect(file, isNotNull);
    expect(await file!.readAsBytes(), bytes);
    expect((await cache.cached(url))?.path, file.path);
  });

  test(
    'revalidates with a conditional request and keeps the file on 304',
    () async {
      await cache.download(url);
      await ageEntry(url);

      expect(await cache.refresh(url), isFalse);
      expect(conditionalHeaders.last, etag);
    },
  );

  test('replaces the cached file when the server has a new version', () async {
    await cache.download(url);
    await ageEntry(url);
    etag = '"v2"';
    bytes = [4, 5, 6];

    // A fresh instance, since one check per URL is made per app run.
    final next = ImageDiskCache.withDirectory(dir);
    expect(await next.refresh(url), isTrue);
    final file = await next.cached(url);
    expect(await file!.readAsBytes(), bytes);
  });

  test('does not revalidate an entry that was checked recently', () async {
    await cache.download(url);
    final before = conditionalHeaders.length;

    expect(await cache.refresh(url), isFalse);
    expect(conditionalHeaders.length, before);
  });
}
