import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/query_dialect.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  group('Offline TagTranslationRepo', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bn_tagdict_');
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      HiveSetup.resetForTest();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('translates built-in tags across zh/ja/ko and returns null for en', () {
      final repo = TagTranslationRepo();
      expect(repo.builtinCount, greaterThan(100));
      expect(repo.translate('white_hair', localeCode: 'zh'), '白发');
      expect(repo.translate('white_hair', localeCode: 'ja'), '白髪');
      expect(repo.translate('white_hair', localeCode: 'ko'), '백발');
      expect(repo.translate('white_hair', localeCode: 'en'), isNull);
    });

    test('reverse searches English canonical tags from zh/ja/ko queries', () {
      final repo = TagTranslationRepo();
      expect(
        repo.search('白发').map((e) => e.tag),
        contains('white_hair'),
      );
      expect(
        repo.search('セーラー服').map((e) => e.tag),
        contains('serafuku'),
      );
      expect(
        repo.search('블루 아카이브').map((e) => e.tag),
        contains('blue_archive'),
      );
    });

    test('imports custom CSV and JSON dictionaries and clears cleanly', () async {
      final repo = TagTranslationRepo();
      final csvAdded = await repo.importText(
        '# comment\n'
        'tag,zh,ja,ko\n'
        'custom_cyber_blade,赛博光刃,サイバーブレード,사이버 블레이드\n',
      );
      expect(csvAdded, 1);
      expect(repo.customCount, 1);
      expect(repo.translate('custom_cyber_blade', localeCode: 'zh'), '赛博光刃');
      expect(repo.translate('custom_cyber_blade', localeCode: 'ja'), 'サイバーブレード');

      final jsonAdded = await repo.importText(
        '{"neon_halo": {"zh": "霓虹光环", "ko": "네온 헤일로"}}',
      );
      expect(jsonAdded, 1);
      expect(repo.translate('neon_halo', localeCode: 'zh'), '霓虹光环');
      expect(repo.translate('neon_halo', localeCode: 'ko'), '네온 헤일로');

      await repo.clearCustom();
      expect(repo.customCount, 0);
      expect(repo.translate('neon_halo', localeCode: 'zh'), isNull);
    });
  });

  group('Cross-engine query dialect compiler & AdvancedQueryDraft', () {
    test('adapts meta-tags cleanly across engine dialects', () {
      const q = '1girl width:>=1920 score:>=100 ratio:<0.85 order:score';
      expect(adaptQueryForEngine(q, BooruType.danbooru), q);
      expect(
        adaptQueryForEngine(q, BooruType.gelbooruV2),
        '1girl width:>=1920 score:>=100 sort:score:desc',
      );
      expect(
        adaptQueryForEngine(q, BooruType.philomena),
        '1girl width.gte:1920 score.gte:100',
      );
      expect(adaptQueryForEngine(q, BooruType.zerochan), '1girl');
      expect(adaptQueryForEngine(q, BooruType.kvs), '1girl order:score');
    });

    test('AdvancedQueryDraft parses and compiles round-trip', () {
      const draft = AdvancedQueryDraft(
        includeTags: ['hatsune_miku', 'sky'],
        excludeTags: ['chibi'],
        orientation: 'portrait',
        minResolution: 'fhd',
        minScore: 100,
        mediaType: 'image',
      );
      final compiled = draft.compile();
      expect(
        compiled,
        'hatsune_miku sky -chibi ratio:<0.85 width:>=1920 score:>=100 -video -animated',
      );
      final reparsed = AdvancedQueryDraft.parse(compiled);
      expect(reparsed.includeTags, ['hatsune_miku', 'sky']);
      expect(reparsed.excludeTags, ['chibi']);
      expect(reparsed.orientation, 'portrait');
      expect(reparsed.minResolution, 'fhd');
      expect(reparsed.minScore, 100);
      expect(reparsed.mediaType, 'image');
    });
  });
}
