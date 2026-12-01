// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/analytics/library_insights.dart';
import 'package:boorunova/data/repository/backup/backup_archive.dart';
import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/backup/backup_preview.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/smart_favorite_rules_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/pure_crypto.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

BooruPost _post(
  int id, {
  String serverId = 'srv1',
  String rating = 's',
  int score = 10,
  int width = 1000,
  int height = 1000,
  List<String> tags = const ['1girl'],
  List<String> artists = const [],
  String originalUrl = 'https://example.com/a.jpg',
}) =>
    BooruPost(
      id: '$id',
      serverId: serverId,
      rating: rating,
      score: score,
      width: width,
      height: height,
      aspectRatio: width / height,
      tags: tags,
      tagArtist: artists,
      thumbnailUrl: 'https://example.com/$id-t.jpg',
      sampleUrl: 'https://example.com/$id-s.jpg',
      originalUrl: originalUrl,
    );

void main() {
  late Directory tmpDir;

  setUpAll(() async {
    tmpDir = await Directory.systemTemp.createTemp('bn_sprint5c_');
    await HiveSetup.init(dirPath: tmpDir.path);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  group('PureCrypto standards & envelope authentication', () {
    test('FIPS 180-4 SHA-256 test vectors', () {
      expect(
        PureCrypto.sha256Hex(const []),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        PureCrypto.sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        PureCrypto.sha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('RFC 4231 HMAC-SHA256 & RFC 6070 PBKDF2-HMAC-SHA256 vectors', () {
      final mac = PureCrypto.hmacSha256(
        utf8.encode('Jefe'),
        utf8.encode('what do ya want for nothing?'),
      );
      expect(
        _hex(mac),
        '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
      );

      final dk1 = PureCrypto.pbkdf2HmacSha256(
        password: utf8.encode('password'),
        salt: utf8.encode('salt'),
        iterations: 1,
        length: 32,
      );
      expect(
        _hex(dk1),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );

      final dk2 = PureCrypto.pbkdf2HmacSha256(
        password: utf8.encode('password'),
        salt: utf8.encode('salt'),
        iterations: 2,
        length: 32,
      );
      expect(
        _hex(dk2),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
      );
    });

    test('encryptEnvelope / decryptEnvelope rejects wrong passphrase & tamper',
        () {
      final plain = utf8.encode('{"hello":"boorunova","count":42}');
      final env = PureCrypto.encryptEnvelope(
        plaintext: plain,
        passphrase: 'correct-horse-battery',
        iterations: 500,
      );
      expect(PureCrypto.isEncryptedEnvelope(env), isTrue);

      final decrypted = PureCrypto.decryptEnvelope(
        envelope: env,
        passphrase: 'correct-horse-battery',
      );
      expect(decrypted, orderedEquals(plain));

      expect(
        () => PureCrypto.decryptEnvelope(
          envelope: env,
          passphrase: 'wrong-passphrase',
        ),
        throwsFormatException,
      );

      final tampered = List<int>.of(env);
      tampered[tampered.length - 40] ^= 0x01;
      expect(
        () => PureCrypto.decryptEnvelope(
          envelope: tampered,
          passphrase: 'correct-horse-battery',
        ),
        throwsFormatException,
      );
    });
  });

  group('Backup v4 integrity, encryption & credential safety', () {
    test('v4 payload verifies integrity, detects tampering & strips credentials',
        () {
      final server = BooruServer(
        id: 'danbooru',
        name: 'Danbooru',
        baseUrl: 'https://danbooru.donmai.us',
        type: BooruType.danbooru,
        login: 'secret_user',
        apiKey: 'secret_api_key',
        createdAt: DateTime(2026),
      );
      const rule = SmartFavoriteRule(
        id: 'r1',
        name: 'Top Safe',
        includeTags: ['landscape'],
        rating: 's',
        minScore: 50,
      );
      final payload = buildBackupPayload(
        settings: const AppSettings().toJson(),
        servers: [server],
        blockedTags: const [],
        favorites: [_post(1)],
        smartRules: const [rule],
        customTagDict: const {
          'custom_tag': {'zh': '自定义标签'},
        },
        searchHistory: const [],
        downloads: const [],
        history: const [],
      );

      expect(payload['version'], 4);
      expect(verifyBackupIntegrity(payload), isTrue);

      final rawServers = (payload['data'] as Map)['servers'] as List;
      final exportedServer = rawServers.first as Map;
      expect(exportedServer.containsKey('apiKey'), isFalse);
      expect(exportedServer.containsKey('login'), isFalse);

      final preview = previewBackupPayload(payload);
      expect(preview.integrityValid, isTrue);
      expect(preview.smartRules, 1);
      expect(preview.customTagDict, 1);

      // Tampering with data must invalidate SHA-256 integrity digest.
      final tampered = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
      ((tampered['data'] as Map)['favorites'] as List).clear();
      expect(verifyBackupIntegrity(tampered), isFalse);

      // Legacy v3 backup without integritySha256 remains compatible (null).
      final legacy = Map<String, dynamic>.of(payload)
        ..['version'] = 3
        ..remove('integritySha256');
      expect(verifyBackupIntegrity(legacy), isNull);
      expect(isBackupVersionSupported(3), isTrue);
      expect(isBackupVersionSupported(4), isTrue);
      expect(isBackupVersionSupported(5), isFalse);
    });

    test('encrypted .bnbackup round-trip & selective sections', () {
      final payload = buildBackupPayload(
        settings: const AppSettings().toJson(),
        servers: const [],
        blockedTags: const [],
        favorites: [_post(10), _post(11)],
        searchHistory: const [],
        downloads: const [],
        history: const [],
        includedSections: const {kBackupSectionFavorites},
      );
      final data = payload['data'] as Map;
      expect(data.containsKey(kBackupSectionFavorites), isTrue);
      expect(data.containsKey(kBackupSectionSettings), isFalse);

      final enc = buildEncryptedBackupBytes(
        payload: payload,
        passphrase: 'my-secret-pass',
        iterations: 400,
      );
      expect(looksLikeEncryptedBackup(enc), isTrue);
      final restored =
          decodeEncryptedBackupPayload(enc, passphrase: 'my-secret-pass');
      expect(verifyBackupIntegrity(restored), isTrue);
      expect((restored['data'] as Map)[kBackupSectionFavorites], hasLength(2));
    });

    test('BackupMerger.smartRules dedupes & history cap respects configuredMax',
        () async {
      final existing = [
        const SmartFavoriteRule(id: 'r1', name: 'Wallpapers'),
      ];
      final merged = BackupMerger.smartRules(existing, [
        {'id': 'r1', 'name': 'Wallpapers'},
        {'id': 'r2', 'name': 'wallpapers'}, // case-insensitive dup name
        {'id': 'r3', 'name': 'Portraits', 'orientation': 'portrait'},
        'corrupt',
      ]);
      expect(merged.items, hasLength(2));
      expect(merged.skipped, 1);

      await HiveSetup.settingsBox.put(
        'app_settings',
        const AppSettings(historyMaxEntries: 1000).toJson(),
      );
      expect(UserHistoryRepo.configuredMaxEntries(), 1000);
    });
  });

  group('SmartFavoriteRule, sorting & TagTranslationRepo CRUD', () {
    test('matchesSmartRule & sortFavorites', () {
      final p1 = _post(
        1,
        rating: 's',
        score: 80,
        width: 2560,
        height: 1440,
        tags: const ['scenery', 'night'],
      );
      final p2 = _post(
        2,
        rating: 'e',
        score: 120,
        width: 1000,
        height: 1600,
        tags: const ['1girl', 'nsfw_tag'],
      );
      const rule = SmartFavoriteRule(
        id: 'r',
        name: 'HD Safe Landscape',
        includeTags: ['scenery'],
        excludeTags: ['nsfw_tag'],
        rating: 's',
        minScore: 50,
        orientation: 'landscape',
        downloadedOnly: true,
      );
      expect(
        matchesSmartRule(p1, rule, downloadedKeys: const {'srv1|1'}),
        isTrue,
      );
      expect(matchesSmartRule(p1, rule, downloadedKeys: const {}), isFalse);
      expect(
        matchesSmartRule(p2, rule, downloadedKeys: const {'srv1|2'}),
        isFalse,
      );

      final byScore = sortFavorites([p1, p2], FavoriteSortMode.scoreDesc);
      expect(byScore.first.id, '2');
      final byRes = sortFavorites([p1, p2], FavoriteSortMode.resolutionDesc);
      expect(byRes.first.id, '1');
      final oldest = sortFavorites([p1, p2], FavoriteSortMode.oldest);
      expect(oldest.first.id, '2');
      final shuffledA =
          sortFavorites([p1, p2], FavoriteSortMode.random, randomSeed: 7);
      final shuffledB =
          sortFavorites([p1, p2], FavoriteSortMode.random, randomSeed: 7);
      expect(
        shuffledA.map((p) => p.id).toList(),
        shuffledB.map((p) => p.id).toList(),
      );
    });

    test('TagTranslationRepo custom CRUD overrides and restores built-ins',
        () async {
      final repo = TagTranslationRepo();
      await repo.clearCustom();

      expect(repo.translate('1girl', localeCode: 'zh'), '单人女性');
      expect(repo.hasCustomEntry('1girl'), isFalse);

      await repo.upsertCustomEntry(
        tag: '1girl',
        zh: '一名少女',
        ja: '少女1人',
      );
      expect(repo.hasCustomEntry('1girl'), isTrue);
      expect(repo.translate('1girl', localeCode: 'zh'), '一名少女');
      expect(repo.getAllCustomEntries().any((e) => e.tag == '1girl'), isTrue);

      await repo.removeCustomEntry('1girl');
      expect(repo.hasCustomEntry('1girl'), isFalse);
      expect(repo.translate('1girl', localeCode: 'zh'), '单人女性');

      final count = await repo.mergeCustomMap({
        'celestial_nova': {'zh': '星穹新星', 'ko': '천체 신성'},
      });
      expect(count, 1);
      expect(repo.translate('celestial_nova', localeCode: 'zh'), '星穹新星');
      expect(repo.exportCustomMap().containsKey('celestial_nova'), isTrue);
      await repo.clearCustom();
    });
  });

  group('LibraryInsights & Co-occurring Tag Suggestions', () {
    test('respects SafeMode and CompiledBlacklist', () {
      final favs = [
        _post(
          1,
          rating: 's',
          width: 2048,
          height: 1152,
          tags: const ['scenery', 'night_sky', 'stars'],
          artists: const ['artist_a'],
        ),
        _post(
          2,
          rating: 'e',
          width: 1200,
          height: 1200,
          tags: const ['scenery', 'explicit_only_tag'],
          artists: const ['artist_e'],
        ),
        _post(
          3,
          rating: 's',
          width: 1200,
          height: 1200,
          tags: const ['scenery', 'blocked_tag'],
          artists: const ['artist_b'],
        ),
      ];
      final bl = compileBlacklist({
        1: const BooruTag(name: 'blocked_tag'),
      });

      final snap = computeLibraryInsights(
        favorites: favs,
        history: const [],
        safeMode: true,
        blacklist: bl,
      );
      expect(snap.totalFavorites, 1);
      expect(snap.highResCount, 1);
      expect(snap.ratingBreakdown['s'], 1);
      expect(snap.ratingBreakdown['e'], 0);
      expect(snap.topArtists.single.tag, 'artist_a');

      final corpus = favs.map(PostSummary.fromBooruPost).toList();
      final related = rankCooccurringTags(
        corpus: corpus,
        seedTags: const ['scenery'],
        safeMode: true,
        blacklist: bl,
      );
      final tags = related.map((r) => r.tag).toSet();
      expect(tags, containsAll(const ['night_sky', 'stars']));
      expect(tags, isNot(contains('explicit_only_tag')));
      expect(tags, isNot(contains('blocked_tag')));
    });
  });
}
