// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';

class EshuushuuParser {
  EshuushuuParser._();

  static String _resolveUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (trimmed.startsWith('//')) {
      return cleanBase.startsWith('http://') ? 'http:$trimmed' : 'https:$trimmed';
    }
    return trimmed.startsWith('/') ? '$cleanBase$trimmed' : '$cleanBase/$trimmed';
  }

  static String _decodeHtml(String raw) => raw
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  static final RegExp _threadSplitRe = RegExp(
    r'''<div\b[^>]*class=["'][^"']*\bimage_thread\b[^"']*["'][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _threadIdRe = RegExp(
    r'''\bid=["']i(\d+)["']''',
    caseSensitive: false,
  );
  static final RegExp _imagePageIdRe = RegExp(
    r'''href=["']/image/(\d+)/?["']''',
    caseSensitive: false,
  );
  static final RegExp _fullHrefRe = RegExp(
    r'''<a\b[^>]*class=["'][^"']*\bthumb_image\b[^"']*["'][^>]*href=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _fullHrefRevRe = RegExp(
    r'''<a\b[^>]*href=["']([^"']+)["'][^>]*class=["'][^"']*\bthumb_image\b[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _fullHrefAltRe = RegExp(
    r'''<a\b[^>]*href=["'](/images/\d{4}-\d{2}-\d{2}-[^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _thumbImgRe = RegExp(
    r'''<img\b[^>]*(?:data-original|data-src|src)=["']([^"']*/images/thumbs/[^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _dimRe = RegExp(r'(\d{2,5})\s*[x×]\s*(\d{2,5})');
  static final RegExp _tagSpanRe = RegExp(
    r'''<span\b[^>]*class=["'][^"']*\btag\b[^"']*["'][^>]*>[\s\S]*?<a\b[^>]*>([^<]+)</a>''',
    caseSensitive: false,
  );
  static final RegExp _quickTagBlockRe = RegExp(
    r'''id=["']quicktag([1-4])_\d+["'][^>]*>([\s\S]*?)</dd>''',
    caseSensitive: false,
  );
  static final RegExp _nextPageRe = RegExp(
    r'''class=["'][^"']*\bnext\b[^"']*["']|rel=["']next["']''',
    caseSensitive: false,
  );

  static bool hasNextPage(String html) => _nextPageRe.hasMatch(html);

  /// 解析新版 E-Shuushuu `/api/v1/images` JSON 响应。
  static List<BooruPost> parseApiList(
    String serverId,
    String baseUrl,
    Map<String, dynamic> json, {
    int limit = 50,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final rawImages = json['images'];
    if (rawImages is! List) return const [];

    final posts = <BooruPost>[];
    final seenIds = <String>{};

    for (final item in rawImages) {
      if (posts.length >= limit) break;
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = (map['image_id'] ?? map['id'])?.toString().trim() ?? '';
      if (id.isEmpty || !seenIds.add(id)) continue;

      final originalUrl = _resolveUrl(map['url']?.toString() ?? '', cleanBase);
      final largeUrl =
          _resolveUrl(map['large_url']?.toString() ?? '', cleanBase);
      final mediumUrl =
          _resolveUrl(map['medium_url']?.toString() ?? '', cleanBase);
      final thumbnailUrl =
          _resolveUrl(map['thumbnail_url']?.toString() ?? '', cleanBase);
      final sampleUrl = largeUrl.isNotEmpty
          ? largeUrl
          : (mediumUrl.isNotEmpty ? mediumUrl : originalUrl);
      if (originalUrl.isEmpty && thumbnailUrl.isEmpty && sampleUrl.isEmpty) {
        continue;
      }

      final width = (map['width'] as num?)?.toInt() ?? 0;
      final height = (map['height'] as num?)?.toInt() ?? 0;
      final score = (map['favorites'] as num?)?.toInt() ??
          (map['num_ratings'] as num?)?.toInt() ??
          0;

      final tagGeneral = <String>[];
      final tagCopyright = <String>[];
      final tagArtist = <String>[];
      final tagCharacter = <String>[];

      final rawTags = map['tags'];
      if (rawTags is List) {
        for (final t in rawTags) {
          if (t is! Map) continue;
          final title = t['title']?.toString().trim() ?? '';
          if (title.isEmpty) continue;
          final normalized = title.replaceAll(RegExp(r'\s+'), '_');
          final typeNum = (t['type'] as num?)?.toInt();
          final typeName = t['type_name']?.toString().toLowerCase() ?? '';
          if (typeNum == 2 || typeName == 'source') {
            tagCopyright.add(normalized);
          } else if (typeNum == 3 || typeName == 'artist') {
            tagArtist.add(normalized);
          } else if (typeNum == 4 || typeName == 'character') {
            tagCharacter.add(normalized);
          } else {
            tagGeneral.add(normalized);
          }
        }
      }

      final allTags = <String>[
        ...tagArtist,
        ...tagCharacter,
        ...tagCopyright,
        ...tagGeneral,
      ];
      final user = map['user'];
      final uploader =
          user is Map ? user['username']?.toString().trim() : null;
      final source = map['source_url']?.toString().trim();
      final md5 = map['md5_hash']?.toString().trim();

      posts.add(BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumbnailUrl.isNotEmpty ? thumbnailUrl : sampleUrl,
        sampleUrl: sampleUrl.isNotEmpty ? sampleUrl : thumbnailUrl,
        originalUrl: originalUrl.isNotEmpty ? originalUrl : sampleUrl,
        tags: allTags,
        tagGeneral: tagGeneral,
        tagArtist: tagArtist,
        tagCharacter: tagCharacter,
        tagCopyright: tagCopyright,
        aspectRatio: width > 0 && height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: 's',
        score: score,
        md5: (md5 != null && md5.isNotEmpty) ? md5 : null,
        source: (source != null && source.isNotEmpty) ? source : null,
        uploader: (uploader != null && uploader.isNotEmpty) ? uploader : null,
        postUrl: cleanBase.isEmpty ? null : '$cleanBase/images/$id',
      ));
    }

    return posts;
  }

  static List<BooruPost> parseList(
    String serverId,
    String baseUrl,
    String html, {
    int limit = 50,
  }) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final matches = _threadSplitRe.allMatches(html).toList();
    if (matches.isEmpty) return const [];

    final posts = <BooruPost>[];
    final seenIds = <String>{};

    for (var i = 0; i < matches.length; i++) {
      if (posts.length >= limit) break;
      final start = matches[i].start;
      final end = i + 1 < matches.length ? matches[i + 1].start : html.length;
      final chunk = html.substring(start, end);

      final id = _threadIdRe.firstMatch(chunk)?.group(1) ??
          _imagePageIdRe.firstMatch(chunk)?.group(1) ??
          '';
      if (id.isEmpty || !seenIds.add(id)) continue;

      final fullRaw = _fullHrefRe.firstMatch(chunk)?.group(1) ??
          _fullHrefRevRe.firstMatch(chunk)?.group(1) ??
          _fullHrefAltRe.firstMatch(chunk)?.group(1) ??
          '';
      final thumbRaw = _thumbImgRe.firstMatch(chunk)?.group(1) ?? '';
      final originalUrl = _resolveUrl(fullRaw, cleanBase);
      final thumbnailUrl = _resolveUrl(thumbRaw, cleanBase);
      if (originalUrl.isEmpty && thumbnailUrl.isEmpty) continue;

      final dimMatch = _dimRe.firstMatch(chunk);
      final width = dimMatch != null ? int.tryParse(dimMatch.group(1)!) ?? 0 : 0;
      final height = dimMatch != null ? int.tryParse(dimMatch.group(2)!) ?? 0 : 0;

      final tagGeneral = <String>[];
      final tagCopyright = <String>[];
      final tagArtist = <String>[];
      final tagCharacter = <String>[];

      for (final block in _quickTagBlockRe.allMatches(chunk)) {
        final kind = block.group(1)!;
        final body = block.group(2)!;
        for (final tm in _tagSpanRe.allMatches(body)) {
          final tag = _decodeHtml(tm.group(1)!).replaceAll(RegExp(r'\s+'), '_');
          if (tag.isEmpty) continue;
          switch (kind) {
            case '2':
              tagCopyright.add(tag);
            case '3':
              tagArtist.add(tag);
            case '4':
              tagCharacter.add(tag);
            default:
              tagGeneral.add(tag);
          }
        }
      }

      if (tagGeneral.isEmpty &&
          tagCopyright.isEmpty &&
          tagArtist.isEmpty &&
          tagCharacter.isEmpty) {
        for (final tm in _tagSpanRe.allMatches(chunk)) {
          final tag = _decodeHtml(tm.group(1)!).replaceAll(RegExp(r'\s+'), '_');
          if (tag.isNotEmpty && !tagGeneral.contains(tag)) {
            tagGeneral.add(tag);
          }
        }
      }

      final allTags = <String>[
        ...tagArtist,
        ...tagCharacter,
        ...tagCopyright,
        ...tagGeneral,
      ];

      posts.add(BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumbnailUrl.isNotEmpty ? thumbnailUrl : originalUrl,
        sampleUrl: originalUrl.isNotEmpty ? originalUrl : thumbnailUrl,
        originalUrl: originalUrl.isNotEmpty ? originalUrl : thumbnailUrl,
        tags: allTags,
        tagGeneral: tagGeneral,
        tagArtist: tagArtist,
        tagCharacter: tagCharacter,
        tagCopyright: tagCopyright,
        aspectRatio: width > 0 && height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: 's',
        score: 0,
        postUrl: cleanBase.isEmpty ? null : '$cleanBase/image/$id/',
      ));
    }

    return posts;
  }
}
