import 'dart:io';

import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/backup/backup_preview.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_filters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

BooruPost _post({
  required String id,
  String serverId = 's1',
  int width = 1000,
  int height = 1000,
  bool isVideo = false,
  String originalUrl = 'https://example.com/a.jpg',
  List<String> tags = const ['art'],
}) =>
    BooruPost(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://example.com/t.jpg',
      sampleUrl: originalUrl,
      originalUrl: originalUrl,
      tags: tags,
      aspectRatio: width / height,
      width: width,
      height: height,
      rating: 's',
      score: 10,
      isVideo: isVideo,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bn_collections_');
    await HiveSetup.init(dirPath: tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    HiveSetup.resetForTest();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('FavoriteCollectionsRepo supports CRUD and multi-collection membership',
      () async {
    final repo = FavoriteCollectionsRepo();
    final c1 = await repo.create('Wallpapers');
    final c2 = await repo.create('Artists');
    expect(c1, isNotNull);
    expect(c2, isNotNull);

    // 重复名称返回现有画集不重复创建
    final dup = await repo.create('wallpapers');
    expect(dup?.id, c1!.id);
    expect(repo.getAll().length, 2);

    final key = favoriteCollectionPostKey('101', 's1');
    await repo.setCollectionsForPost(key, {c1.id, c2!.id});
    expect(repo.collectionsContaining(key), {c1.id, c2.id});

    await repo.rename(c1.id, 'Phone Wallpapers');
    expect(repo.getById(c1.id)?.name, 'Phone Wallpapers');

    await repo.removePosts(c1.id, [key]);
    expect(repo.collectionsContaining(key), {c2.id});

    await repo.delete(c2.id);
    expect(repo.getAll().length, 1);
  });

  test('Smart folders and collection filters work accurately', () {
    final posts = [
      _post(id: '1', width: 1080, height: 1920), // portrait HD
      _post(id: '2', width: 2560, height: 1440), // landscape HD
      _post(
        id: '3',
        width: 1280,
        height: 720,
        isVideo: true,
        originalUrl: 'https://example.com/v.mp4',
      ),
    ];

    expect(
      filterFavorites(posts, smartFolder: SmartFavoriteFolder.portraitHd)
          .map((p) => p.id),
      ['1'],
    );
    expect(
      filterFavorites(posts, smartFolder: SmartFavoriteFolder.landscapeHd)
          .map((p) => p.id),
      ['2'],
    );
    expect(
      filterFavorites(posts, smartFolder: SmartFavoriteFolder.videos)
          .map((p) => p.id),
      ['3'],
    );
    expect(
      filterFavorites(posts, collectionPostKeys: {'s1|2', 's1|3'})
          .map((p) => p.id),
      ['2', '3'],
    );
  });

  test('Backup payload, preview, and merger preserve favorite collections', () {
    final existing = [
      FavoriteCollection(
        id: 'c1',
        name: 'Favs',
        postKeys: const ['s1|1'],
        createdAt: DateTime(2026),
      ),
    ];
    final imported = [
      FavoriteCollection(
        id: 'c1',
        name: 'Favs',
        postKeys: const ['s1|1', 's1|2'],
        createdAt: DateTime(2026),
      ),
      FavoriteCollection(
        id: 'c2',
        name: 'Videos',
        postKeys: const ['s2|9'],
        createdAt: DateTime(2026),
      ),
    ];

    final payload = buildBackupPayload(
      settings: const {},
      servers: const [],
      blockedTags: const [],
      favorites: const [],
      favoriteCollections: imported,
      searchHistory: const [],
      downloads: const [],
      history: const [],
    );
    final preview = previewBackupPayload(payload);
    expect(preview.favoriteCollections, 2);

    final merged = BackupMerger.favoriteCollections(
      existing,
      (payload['data'] as Map)['favoriteCollections'] as List,
    );
    expect(merged.items.length, 2);
    expect(merged.items.first.postKeys, ['s1|1', 's1|2']);
    expect(merged.items.last.name, 'Videos');
  });
}
