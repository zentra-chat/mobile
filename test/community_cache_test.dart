import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentra/data/models/index.dart';
import 'package:zentra/data/storage/community_cache.dart';

void main() {
  late Directory dir;
  late FileCommunityCache cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('community_cache_test');
    cache = FileCommunityCache.withDirectory(dir);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  test('round-trips a community list per scope', () async {
    const community = Community(
      id: 'c1',
      name: 'Test',
      iconUrl: 'https://example.com/icon.png',
      ownerId: 'u1',
      isPublic: true,
      isOpen: false,
      memberCount: 3,
      createdAt: '2025-01-01T00:00:00Z',
      updatedAt: '2025-01-02T00:00:00Z',
    );

    expect(await cache.load('inst_1:user_1'), isNull);
    await cache.save('inst_1:user_1', const [community]);

    final loaded = await cache.load('inst_1:user_1');
    expect(loaded, isNotNull);
    expect(loaded!.single.id, 'c1');
    expect(loaded.single.name, 'Test');
    expect(loaded.single.iconUrl, 'https://example.com/icon.png');
    expect(loaded.single.memberCount, 3);
    // Another instance or user never sees this scope's list.
    expect(await cache.load('inst_2:user_1'), isNull);
  });

  test('ignores a corrupt cache file', () async {
    await File(
      '${dir.path}${Platform.pathSeparator}scope.json',
    ).writeAsString('not json');
    expect(await cache.load('scope'), isNull);
  });
}
