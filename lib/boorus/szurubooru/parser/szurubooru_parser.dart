// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class SzurubooruParser {
  SzurubooruParser._();

  static String _resolveUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (cleanBase.isEmpty) return trimmed;
    if (trimmed.startsWith('//')) {
      return cleanBase.startsWith('http://') ? 'http:$trimmed' : 'https:$trimmed';
    }
    return trimmed.startsWith('/') ? '$cleanBase$trimmed' : '$cleanBase/$trimmed';
  }

  static String _mapSafety(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'safe':
        return 's';
      case 'sketchy':
        return 'q';
      case 'unsafe':
        return 'e';
      default:
        return 'q';
    }
  }

  static List<BooruPost> parsePosts(
    String serverId,
    String baseUrl,
    List<dynamic> results,
  ) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return parseEach(results, (post) {
      final id = asStr(post['id']);
      if (id.isEmpty) return BooruPost.empty;

      final contentUrl = _resolveUrl(asStr(post['contentUrl']), cleanBase);
      final thumbUrl = _resolveUrl(asStr(post['thumbnailUrl']), cleanBase);
      final width = asInt(post['canvasWidth']);
      final height = asInt(post['canvasHeight']);
      final rating = _mapSafety(asStr(post['safety']));
      final score = asInt(post['score']);
      final source = asStr(post['source']);
      final user = asMap(post['user']);
      final uploader = asStr(user['name']);
      final type = asStr(post['type']).toLowerCase();
      final isVideo = type == 'video' || isVideoUrl(contentUrl);
      final rawMd5 = asStr(post['checksumMD5']).trim().toLowerCase();
      final md5 = RegExp(r'^[a-f0-9]{32}$').hasMatch(rawMd5) ? rawMd5 : null;

      final allTags = <String>[];
      final tagGeneral = <String>[];
      final tagArtist = <String>[];
      final tagCharacter = <String>[];
      final tagCopyright = <String>[];
      final tagMeta = <String>[];

      final rawTags = post['tags'];
      if (rawTags is List) {
        for (final entry in rawTags) {
          String? name;
          var category = 'general';
          if (entry is String && entry.trim().isNotEmpty) {
            name = entry.trim();
          } else if (entry is Map) {
            final names = entry['names'];
            if (names is List && names.isNotEmpty) {
              name = names.first?.toString().trim();
            }
            category = (entry['category']?.toString() ?? 'general').toLowerCase();
          }
          if (name == null || name.isEmpty) continue;
          allTags.add(name);
          if (category.contains('artist') || category.contains('creator')) {
            tagArtist.add(name);
          } else if (category.contains('char')) {
            tagCharacter.add(name);
          } else if (category.contains('copy') || category.contains('series')) {
            tagCopyright.add(name);
          } else if (category.contains('meta')) {
            tagMeta.add(name);
          } else {
            tagGeneral.add(name);
          }
        }
      }

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumbUrl.isNotEmpty ? thumbUrl : contentUrl,
        sampleUrl: contentUrl.isNotEmpty ? contentUrl : thumbUrl,
        originalUrl: contentUrl.isNotEmpty ? contentUrl : thumbUrl,
        tags: allTags,
        tagGeneral: tagGeneral,
        tagArtist: tagArtist,
        tagCharacter: tagCharacter,
        tagCopyright: tagCopyright,
        tagMeta: tagMeta,
        aspectRatio: height > 0 && width > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: rating,
        score: score,
        source: asStrOrNull(source),
        postUrl: cleanBase.isEmpty ? null : '$cleanBase/post/$id',
        uploader: asStrOrNull(uploader),
        isVideo: isVideo,
        md5: md5,
      );
    }).where((p) => p.id.isNotEmpty).toList();
  }

  static List<String> parseSuggestions(List<dynamic> results) {
    final out = <String>[];
    for (final item in results) {
      if (item is! Map) continue;
      final names = item['names'];
      if (names is List && names.isNotEmpty) {
        final first = names.first?.toString().trim() ?? '';
        if (first.isNotEmpty) out.add(first);
      }
    }
    return out;
  }

  static List<BooruPool> parsePools(List<dynamic> results) {
    final out = <BooruPool>[];
    for (final item in results) {
      if (item is! Map) continue;
      final id = asStr(item['id']);
      if (id.isEmpty) continue;
      final names = item['names'];
      final name = (names is List && names.isNotEmpty)
          ? (names.first?.toString().trim() ?? 'Pool #$id')
          : 'Pool #$id';
      final desc = asStr(item['description']);
      final postCount = asInt(item['postCount']);
      final postIds = <String>[];
      final posts = item['posts'];
      if (posts is List) {
        for (final p in posts) {
          if (p is Map && p['id'] != null) {
            postIds.add(p['id'].toString());
          } else if (p != null) {
            postIds.add(p.toString());
          }
        }
      }
      out.add(BooruPool(
        id: id,
        name: name,
        description: desc,
        postCount: postCount > 0 ? postCount : postIds.length,
        postIds: postIds,
      ));
    }
    return out;
  }

  static List<PostComment> parseComments(
    List<dynamic> results, {
    required String fallbackPostId,
  }) {
    final out = <PostComment>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final body = asStr(m['text']).trim();
      if (body.isEmpty) continue;
      final user = asMap(m['user']);
      final creator = asStr(user['name']).trim().isNotEmpty
          ? asStr(user['name']).trim()
          : 'Anonymous';
      out.add(PostComment(
        id: asStr(m['id']),
        postId: asStr(m['postId'], fallback: fallbackPostId),
        creator: creator,
        body: body,
        createdAt: DateTime.tryParse(asStr(m['creationTime'])),
        score: asInt(m['score']),
      ));
    }
    return out;
  }
}
