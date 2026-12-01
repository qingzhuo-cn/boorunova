// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/sqlite_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

BooruPost _favPost(String id, List<String> tags, {String rating = 's'}) =>
    BooruPost(
      id: id,
      serverId: 'srv-sql',
      thumbnailUrl: 'https://img.example.test/$id-t.jpg',
      sampleUrl: 'https://img.example.test/$id-s.jpg',
      originalUrl: 'https://img.example.test/$id-o.jpg',
      tags: tags,
      width: 1200,
      height: 1600,
      aspectRatio: 0.75,
      rating: rating,
      score: 42,
      source: 'https://artist.example.test/$id',
    );

PostSummary _histPost(String id, List<String> tags, {String rating = 's'}) =>
    PostSummary(
      id: id,
      serverId: 'srv-sql',
      thumbnailUrl: 'https://img.example.test/$id-t.jpg',
      sampleUrl: 'https://img.example.test/$id-s.jpg',
      originalUrl: 'https://img.example.test/$id-o.jpg',
      tags: tags,
      width: 1200,
      height: 1600,
      aspectRatio: 0.75,
      rating: rating,
      score: 12,
    );

void main() {
  group('BooruSqliteDatabase + FTS5 + Hive migration', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bn_v2_sqlite_');
      await HiveSetup.init(dirPath: tmp.path);
    });

    tearDown(() async {
      BooruSqliteDatabase.close();
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    test('gracefully reports inactive stats when closed', () {
      BooruSqliteDatabase.close();
      final s = BooruSqliteDatabase.stats();
      expect(s.active, isFalse);
      expect(s.favoritesCount, 0);
    });

    test('runs native SQLite3 + FTS5 favorites, history & CJK tag search',
        () async {
      // Seed Hive BEFORE opening SQLite to verify idempotent Hive -> SQLite migration.
      final favRepo = UserFavoritesRepo();
      await favRepo.toggle(_favPost('1', ['hatsune_miku', 'blue_sky']));
      await favRepo.toggle(_favPost('2', ['landscape', 'sunset'], rating: 'q'));

      final histRepo = UserHistoryRepo();
      await histRepo.add(_histPost('10', ['sakura', 'spring_breeze']));

      final opened = BooruSqliteDatabase.init(dirPath: tmp.path);
      if (!opened) {
        // Host Windows test VM lacks sqlite3.dll; verify fallback remains 100% functional.
        expect(favRepo.searchIndexed(query: 'hatsune'), hasLength(1));
        expect(histRepo.searchIndexed(query: 'sakura'), hasLength(1));
        return;
      }

      // Trigger one-time migration + FTS5 search
      final mikuHits = favRepo.searchIndexed(query: 'hatsune');
      expect(mikuHits.map((p) => p.id), ['1']);
      expect(favRepo.searchIndexed(rating: 'q').map((p) => p.id), ['2']);

      // Verify live write-through to SQLite on toggle
      await favRepo.toggle(_favPost('3', ['cyberpunk_city', 'neon_lights']));
      expect(
        favRepo.searchIndexed(query: 'cyberpunk').map((p) => p.id),
        ['3'],
      );

      // History FTS5 search
      expect(histRepo.searchIndexed(query: 'spring').map((e) => e.postId), ['10']);

      // Custom CJK tag dictionary upsert + search
      BooruSqliteDatabase.upsertCustomTagDict({
        'starry_night_sky': (zh: '璀璨星空', ja: '満天の星空', ko: '별이 빛나는 밤하늘'),
        'crystal_wings': (zh: '水晶之翼', ja: 'クリスタルウィング', ko: '수정 날개'),
      });
      final zhHits = BooruSqliteDatabase.searchCustomTags('星空');
      expect(zhHits.map((e) => e.tag), contains('starry_night_sky'));

      final stats = BooruSqliteDatabase.stats();
      expect(stats.active, isTrue);
      expect(stats.favoritesCount, 3);
      expect(stats.historyCount, 1);
      expect(stats.customTagsCount, 2);
      expect(stats.dbBytes, greaterThan(0));
    });
  });
}
