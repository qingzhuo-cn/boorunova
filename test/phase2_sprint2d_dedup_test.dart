import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/query_dialect.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:flutter_test/flutter_test.dart';

PostSummary _post({
  required String id,
  required String serverId,
  int width = 1000,
  int height = 1000,
  int score = 10,
  String? md5,
  String? source,
  String originalUrl = 'https://cdn.test/img.jpg',
}) =>
    PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://cdn.test/thumb/$id.jpg',
      sampleUrl: originalUrl,
      originalUrl: originalUrl,
      tags: const ['1girl'],
      aspectRatio: height > 0 ? width / height : 1.0,
      width: width,
      height: height,
      rating: 's',
      score: score,
      source: source,
      md5: md5,
    );

void main() {
  group('Cross-site aggregated search duplicate collapsing', () {
    test('extractPostMd5 prefers explicit md5 and falls back to URL hash', () {
      final p1 = _post(
        id: '1',
        serverId: 'dan',
        md5: 'ABCDEF0123456789ABCDEF0123456789',
      );
      expect(extractPostMd5(p1), 'abcdef0123456789abcdef0123456789');

      final p2 = _post(
        id: '2',
        serverId: 'gel',
        originalUrl:
            'https://img.gelbooru.com/images/ab/cd/0123456789abcdef0123456789abcdef.png',
      );
      expect(extractPostMd5(p2), '0123456789abcdef0123456789abcdef');

      final p3 = _post(
        id: '3',
        serverId: 'zero',
        originalUrl: 'https://static.zerochan.net/Miku.full.12345.jpg',
      );
      expect(extractPostMd5(p3), isNull);
    });

    test('normalizeSourceKey unifies Pixiv and X/Twitter mirror URLs', () {
      expect(
        normalizeSourceKey('https://www.pixiv.net/en/artworks/123456789'),
        'pixiv:123456789',
      );
      expect(
        normalizeSourceKey('https://i.pximg.net/img-original/img/2026/01/01/123456789_p0.png'),
        'pixiv:123456789',
      );
      expect(
        normalizeSourceKey('https://twitter.com/artist/status/9876543210?s=20'),
        'x:9876543210',
      );
      expect(
        normalizeSourceKey('https://x.com/artist/status/9876543210/photo/1'),
        'x:9876543210',
      );
    });

    test('collapses MD5 and source duplicates and selects highest resolution primary', () {
      const hash = '11112222333344445555666677778888';
      final lowRes = _post(
        id: '10',
        serverId: 'gel',
        width: 1200,
        height: 800,
        score: 50,
        md5: hash,
      );
      final highRes = _post(
        id: '20',
        serverId: 'dan',
        width: 3840,
        height: 2160,
        score: 40,
        md5: hash,
      );
      final pixivA = _post(
        id: '30',
        serverId: 'yandere',
        width: 1600,
        height: 900,
        score: 30,
        source: 'https://www.pixiv.net/artworks/55566677',
      );
      final pixivB = _post(
        id: '40',
        serverId: 'konachan',
        width: 2400,
        height: 1350,
        score: 25,
        source: 'https://i.pximg.net/img-original/img/2026/02/02/55566677_p0.jpg',
      );
      final unique = _post(id: '50', serverId: 'safe', width: 800, height: 800);

      final collapsed = collapseAggregatedDuplicates([
        lowRes,
        pixivA,
        highRes,
        unique,
        pixivB,
      ]);

      expect(collapsed, hasLength(3));

      // Group 0: MD5 match, highest resolution (dan 3840x2160) promoted to primary
      expect(collapsed[0].primary.id, '20');
      expect(collapsed[0].count, 2);
      expect(collapsed[0].matchReason, 'md5');
      expect(collapsed[0].mirrors.map((p) => p.serverId), ['dan', 'gel']);

      // Group 1: Pixiv source match, konachan 2400x1350 promoted to primary
      expect(collapsed[1].primary.id, '40');
      expect(collapsed[1].count, 2);
      expect(collapsed[1].matchReason, 'source');

      // Group 2: Unique post untouched
      expect(collapsed[2].primary.id, '50');
      expect(collapsed[2].count, 1);
      expect(collapsed[2].matchReason, 'none');
    });
  });

  group('Szurubooru query dialect', () {
    test('translates standard meta tags to Szurubooru syntax', () {
      expect(
        adaptQueryForEngine(
          '1girl width:>=1920 score:>=100 ratio:<0.85 order:score',
          BooruType.szurubooru,
        ),
        '1girl image-width:1920.. score:100.. sort:score',
      );
    });
  });
}
