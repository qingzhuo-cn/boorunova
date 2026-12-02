// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class E621Parser {
  E621Parser._();

  static List<BooruPost> parsePosts(
    String serverId,
    List<dynamic> json, {
    String baseUrl = kE621BaseUrl,
  }) {
    return parseEach(json, (post) {
      final id = asStr(post['id']);
      // 兼容两种响应形态：
      // 1) 2026 e926/e621 新结构：files.{original,sample,preview,meta} + stats.score.total + 扁平 tags List；
      // 2) 传统结构：file/sample/preview + score.total + 分类 tags Map。
      final filesV2 = asMap(post['files']);
      final isV2 = filesV2.isNotEmpty;

      late final String fileUrl;
      late final String sampleUrl;
      late final String previewUrl;
      late final int width;
      late final int height;
      late final String md5;
      late final String fileExt;

      if (isV2) {
        final orig = asMap(filesV2['original']);
        final sample = asMap(filesV2['sample']);
        final preview = asMap(filesV2['preview']);
        final meta = asMap(filesV2['meta']);
        fileUrl = asStr(orig['url']);
        sampleUrl = asStr(sample['jpg']).isNotEmpty
            ? asStr(sample['jpg'])
            : (asStr(sample['webp']).isNotEmpty
                ? asStr(sample['webp'])
                : asStr(sample['url']));
        previewUrl = asStr(preview['jpg']).isNotEmpty
            ? asStr(preview['jpg'])
            : (asStr(preview['webp']).isNotEmpty
                ? asStr(preview['webp'])
                : asStr(preview['url']));
        width = asInt(orig['width']);
        height = asInt(orig['height']);
        md5 = asStr(meta['md5']).trim().toLowerCase();
        fileExt = asStr(meta['ext']).trim().toLowerCase();
      } else {
        final file = asMap(post['file']);
        final sample = asMap(post['sample']);
        final preview = asMap(post['preview']);
        fileUrl = asStr(file['url']);
        sampleUrl = asStr(sample['url']);
        previewUrl = asStr(preview['url']);
        width = asInt(file['width']);
        height = asInt(file['height']);
        md5 = asStr(file['md5']).trim().toLowerCase();
        fileExt = asStr(file['ext']).trim().toLowerCase();
      }

      final rawTags = post['tags'];
      final List<String> tagGeneral;
      final List<String> tagArtist;
      final List<String> tagCharacter;
      final List<String> tagCopyright;
      final List<String> tagMeta;
      final List<String> allTags;
      if (rawTags is List) {
        tagGeneral = asStrList(rawTags);
        tagArtist = const [];
        tagCharacter = const [];
        tagCopyright = const [];
        tagMeta = const [];
        allTags = tagGeneral;
      } else {
        final tagsMap = asMap(rawTags);
        final g = asStrList(tagsMap['general']);
        final species = asStrList(tagsMap['species']);
        final lore = asStrList(tagsMap['lore']);
        tagGeneral = [...g, ...species, ...lore];
        tagArtist = asStrList(tagsMap['artist']);
        tagCharacter = asStrList(tagsMap['character']);
        tagCopyright = asStrList(tagsMap['copyright']);
        tagMeta = asStrList(tagsMap['meta']);
        allTags = [
          ...g,
          ...tagArtist,
          ...tagCharacter,
          ...tagCopyright,
          ...tagMeta,
          ...species,
          ...lore,
        ];
      }

      final rawRating = asStr(post['rating'], fallback: 'q').toLowerCase();
      // 新版 e926 仍用三档 s/q/e（s=Safe）；传统四档 fixture 中 g->s, s->q。
      final rating = isV2
          ? (rawRating == 's' || rawRating == 'g'
              ? 's'
              : (rawRating == 'e' ? 'e' : 'q'))
          : normalizeRatingFourTier(rawRating);
      final statsScore = asMap(asMap(post['stats'])['score']);
      final score = statsScore.isNotEmpty
          ? asInt(statsScore['total'])
          : asInt(asMap(post['score'])['total']);
      final sources = asStrList(post['sources']);
      final source = sources.isNotEmpty ? sources.first : '';
      final relationships = asMap(post['relationships']);
      final parentId = asStr(relationships['parent_id']);
      final hasChildren = relationships['has_children'] == true ||
          relationships['has_active_children'] == true;
      final uploader = asStrOrNull(asStr(post['uploader_name']));

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: previewUrl,
        sampleUrl: sampleUrl,
        originalUrl: fileUrl,
        tags: allTags,
        tagGeneral: tagGeneral,
        tagArtist: tagArtist,
        tagCharacter: tagCharacter,
        tagCopyright: tagCopyright,
        tagMeta: tagMeta,
        aspectRatio: height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: rating,
        score: score,
        source: asStrOrNull(source),
        postUrl: id.isEmpty ? null : '$baseUrl/posts/$id',
        uploader: uploader,
        parentId: asStrOrNull(parentId),
        hasChildren: hasChildren,
        md5: asStrOrNull(md5),
        fileExt: asStrOrNull(fileExt),
      );
    });
  }

  static List<PostComment> parseComments(
    Object? payload, {
    required String fallbackPostId,
  }) {
    final list = payload is List
        ? payload
        : (payload is Map && payload['comments'] is List
            ? payload['comments'] as List
            : const []);
    final out = <PostComment>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      if (m['is_hidden'] == true) continue;
      final body = asStr(m['body']).trim();
      if (body.isEmpty) continue;
      final creator = asStr(m['creator_name']).trim().isNotEmpty
          ? asStr(m['creator_name']).trim()
          : '#${asStr(m['creator_id'])}';
      out.add(PostComment(
        id: asStr(m['id']),
        postId: asStr(m['post_id'], fallback: fallbackPostId),
        creator: creator,
        body: body,
        createdAt: DateTime.tryParse(asStr(m['created_at'])),
        score: asInt(m['score']),
      ));
    }
    return out;
  }
}
