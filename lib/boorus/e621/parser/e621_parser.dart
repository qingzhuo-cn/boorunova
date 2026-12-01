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
      // 嵌套字段可能是畸形类型（如字符串），宽容取值后不会再抛
      final file = asMap(post['file']);
      final sample = asMap(post['sample']);
      final preview = asMap(post['preview']);
      final tagsMap = asMap(post['tags']);

      final fileUrl = asStr(file['url']);
      final sampleUrl = asStr(sample['url']);
      final previewUrl = asStr(preview['url']);
      final width = asInt(file['width']);
      final height = asInt(file['height']);

      final tagGeneral = asStrList(tagsMap['general']);
      final tagArtist = asStrList(tagsMap['artist']);
      final tagCharacter = asStrList(tagsMap['character']);
      final tagCopyright = asStrList(tagsMap['copyright']);
      final tagMeta = asStrList(tagsMap['meta']);
      final tagSpecies = asStrList(tagsMap['species']);
      final tagLore = asStrList(tagsMap['lore']);

      final allTags = [
        ...tagGeneral,
        ...tagArtist,
        ...tagCharacter,
        ...tagCopyright,
        ...tagMeta,
        ...tagSpecies,
        ...tagLore,
      ];

      // 四档归一：e621 同样是 g/s/q/e，s=sensitive 并入 q。
      final rating =
          normalizeRatingFourTier(asStr(post['rating'], fallback: 'q'));
      final score = asInt(asMap(post['score'])['total']);
      final sources = asStrList(post['sources']);
      final source = sources.isNotEmpty ? sources.first : '';
      final relationships = asMap(post['relationships']);
      final parentId = asStr(relationships['parent_id']);
      final hasChildren = relationships['has_children'] == true ||
          relationships['has_active_children'] == true;
      final md5 = asStr(file['md5']).trim().toLowerCase();
      final fileExt = asStr(file['ext']).trim().toLowerCase();

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: previewUrl,
        sampleUrl: sampleUrl,
        originalUrl: fileUrl,
        tags: allTags,
        tagGeneral: [...tagGeneral, ...tagSpecies, ...tagLore],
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
