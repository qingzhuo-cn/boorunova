// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class AnimePicturesParser {
  AnimePicturesParser._();

  static final String _defaultImageHost =
      'https://images.${Uri.parse(kAnimePicturesBaseUrl).host}';

  static List<BooruPost> parsePosts(
    String serverId,
    String baseUrl,
    List<dynamic> items,
  ) {
    final posts = <BooruPost>[];
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;

    for (final raw in items) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;

      final small = _url(map['small_preview'], cleanBase);
      final medium = _url(map['medium_preview'], cleanBase);
      final big = _url(map['big_preview'], cleanBase);

      // 构造原图 URL（若响应含 md5 + ext）；缺失时退回 big_preview
      final md5 = map['md5']?.toString().trim() ?? '';
      final ext = map['ext']?.toString().trim() ?? '';
      final builtOriginal = md5.length >= 3 && ext.isNotEmpty
          ? '$_defaultImageHost/${md5.substring(0, 3)}/$md5$ext'
          : '';
      final original = builtOriginal.isNotEmpty ? builtOriginal : big;
      final sample = big.isNotEmpty ? big : (medium.isNotEmpty ? medium : original);
      final thumb = small.isNotEmpty ? small : (medium.isNotEmpty ? medium : sample);
      if (thumb.isEmpty && sample.isEmpty && original.isEmpty) continue;

      final width = _int(map['width']);
      final height = _int(map['height']);
      final aspectRatio = width > 0 && height > 0 ? width / height : 1.0;

      final erotics = _int(map['erotics']);
      final rating = erotics <= 0
          ? 's'
          : (erotics == 1 ? 'q' : 'e');

      final score = _int(map['score_number'] ?? map['score']);

      posts.add(BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumb,
        sampleUrl: sample,
        originalUrl: original,
        tags: const [],
        aspectRatio: aspectRatio,
        width: width,
        height: height,
        rating: rating,
        score: score,
        postUrl: cleanBase.isEmpty ? null : '$cleanBase/posts/$id',
      ));
    }
    return posts;
  }

  static List<String> parseSuggestions(List<dynamic> items) {
    final result = <String>[];
    for (final item in items) {
      if (item is! Map) continue;
      final tag = (item['tag'] ?? item['name'])?.toString().trim() ?? '';
      if (tag.isNotEmpty) result.add(tag);
    }
    return result;
  }

  static String _url(Object? raw, String baseUrl) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return '';
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    final host = baseUrl.isEmpty ? _defaultImageHost : baseUrl;
    return s.startsWith('/') ? '$host$s' : '$host/$s';
  }

  static int _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? 0;
    return 0;
  }
}
