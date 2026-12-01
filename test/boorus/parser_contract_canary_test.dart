// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/anime_pictures/parser/anime_pictures_parser.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/custom_json/parser/custom_json_parser.dart';
import 'package:boorunova/boorus/eshuushuu/parser/eshuushuu_parser.dart';
import 'package:boorunova/boorus/gelbooru_v2/parser/gelbooru_v2_parser.dart';
import 'package:boorunova/boorus/kvs/parser/kvs_parser.dart';
import 'package:boorunova/boorus/shimmie2/parser/shimmie2_parser.dart';
import 'package:boorunova/boorus/zerochan/parser/zerochan_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const String _cloudflareInterstitialHtml = '''
<!DOCTYPE html>
<html lang="en">
<head><title>Just a moment...</title></head>
<body>
  <div id="challenge-running">Checking if the site connection is secure</div>
  <script>window._cf_chl_opt = {cType: 'managed'};</script>
</body>
</html>
''';

void main() {
  group('Parser contract canaries: Cloudflare interstitials & malformed inputs', () {
    test('HTML scrapers return empty list cleanly on Cloudflare challenge pages', () {
      expect(
        Shimmie2Parser.parseList('s', 'https://paheal.test', _cloudflareInterstitialHtml),
        isEmpty,
      );
      expect(
        Shimmie2Parser.parsePostImage(_cloudflareInterstitialHtml, 'https://paheal.test'),
        isNull,
      );
      expect(
        KvsParser.parseList('k', 'https://kvs.test', _cloudflareInterstitialHtml),
        isEmpty,
      );
      expect(
        KvsParser.parseVideoPage(_cloudflareInterstitialHtml, baseUrl: 'https://kvs.test'),
        isNull,
      );
      expect(
        EshuushuuParser.parseList('e', 'https://e-shuushuu.test', _cloudflareInterstitialHtml),
        isEmpty,
      );
      expect(
        GelbooruV2Parser.parsePosts('g', 'https://gel.test', _cloudflareInterstitialHtml),
        isEmpty,
      );
    });

    test('JSON parsers ignore malformed or partial records without throwing', () {
      expect(
        ZerochanParser.parsePosts('z', const {'items': ['not_a_map', null, 42]}),
        isEmpty,
      );
      expect(
        AnimePicturesParser.parsePosts('a', 'https://ap.test', [
          null,
          'bad',
          {'id': '', 'small_preview': 'x.jpg'},
          {'id': 10, 'small_preview': ''},
          {
            'id': 11,
            'small_preview': '//cdn.ap.test/s.jpg',
            'big_preview': '/b.jpg',
            'width': '1920',
            'height': '1080',
            'erotics': 0,
          },
        ]).map((p) => p.id).toList(),
        ['11'],
      );
      expect(
        CustomJsonParser.parsePosts(
          serverId: 'c',
          baseUrl: 'https://custom.test',
          decodedJson: {'unexpected': 123},
          spec: CustomSiteSpec.defaultTemplate,
        ),
        isEmpty,
      );
    });
  });

  group('Parser contract canaries: drifted DOM & attribute reordering', () {
    test('Shimmie2Parser ignores JS templates and handles single-quoted/reordered attributes', () {
      const driftedHtml = '''
      <script>
        var tmpl = '<a href="/post/view/999"><img id="thumb_999" src="/fake/999"></a>';
      </script>
      <div class="shm-image-list">
        <a data-x="1" href='/post/view/4242'>
          <img alt='solo 1girl' data-src='//thumbs.paheal.test/ab/cd/hash4242' id='thumb_rand_4242' title='1girl\nblue_sky'>
        </a>
      </div>
      ''';
      final posts = Shimmie2Parser.parseList('s', 'https://paheal.test', driftedHtml);
      expect(posts.map((p) => p.id).toList(), ['4242']);
      expect(posts.single.thumbnailUrl, 'https://thumbs.paheal.test/ab/cd/hash4242');
      expect(posts.single.tags, containsAll(['1girl', 'blue_sky']));

      const detailHtml = '''
      <html><head>
        <meta content="//img.paheal.test/ab/cd/full4242" property="og:image" />
      </head></html>
      ''';
      expect(
        Shimmie2Parser.parsePostImage(detailHtml, 'https://paheal.test'),
        'https://img.paheal.test/ab/cd/full4242',
      );
    });

    test('EshuushuuParser handles reordered href/class attributes and lazy data-src thumbs', () {
      const driftedHtml = '''
      <div class="image_thread" id="i7788">
        <a href="/images/custom/2026-07-7788.png" class="thumb_image">
          <img data-src="/images/thumbs/2026-07-7788.jpeg" alt="preview" />
        </a>
        <dd>1600 x 900</dd>
        <dd id="quicktag1_7788"><span class="tag"><a href="/tags/1">blue sky</a></span></dd>
      </div>
      ''';
      final posts = EshuushuuParser.parseList('e', 'https://e-shuushuu.test', driftedHtml);
      expect(posts, hasLength(1));
      expect(posts.single.id, '7788');
      expect(posts.single.originalUrl, 'https://e-shuushuu.test/images/custom/2026-07-7788.png');
      expect(posts.single.thumbnailUrl, 'https://e-shuushuu.test/images/thumbs/2026-07-7788.jpeg');
      expect(posts.single.width, 1600);
      expect(posts.single.height, 900);
      expect(posts.single.tags, ['blue_sky']);
    });

    test('KvsParser prefers full mp4 over preview clips and unescapes JSON slashes', () {
      const html = r'''
      <script>
        var flashvars = {
          video_url: 'https:\/\/cdn.kvs.test\/get_file\/1\/480p.mp4?token=a&amp;b=2',
          video_alt_url2: 'https:\/\/cdn.kvs.test\/get_file\/1\/1080p.mp4?token=a&amp;b=2',
          video_alt_url2_text: '1080p'
        };
      </script>
      <video src="https://cdn.kvs.test/clip_preview.mp4"></video>
      ''';
      final parsed = KvsParser.parseVideoPage(html, baseUrl: 'https://kvs.test');
      expect(parsed, isNotNull);
      expect(parsed!.url, 'https://cdn.kvs.test/get_file/1/1080p.mp4?token=a&b=2');
      expect(parsed.qualities.first.label, '1080p');
    });

    test('GelbooruV2Parser parses multiline single-quoted XML posts', () {
      const xml = '''
      <posts count='12' offset='0'>
        <post
          id='551'
          file_url='https://img.gel.test/551.png'
          sample_url='https://img.gel.test/s_551.jpg'
          preview_url='https://img.gel.test/t_551.jpg'
          tags='1girl solo'
          width='1000'
          height='1500'
          rating='s'
          score='7'
        />
      </posts>
      ''';
      expect(GelbooruV2Parser.parseCount(xml), 12);
      final posts = GelbooruV2Parser.parsePosts('g', 'https://gel.test', xml);
      expect(posts, hasLength(1));
      expect(posts.single.id, '551');
      expect(posts.single.tags, containsAll(['1girl', 'solo']));
    });
  });
}
