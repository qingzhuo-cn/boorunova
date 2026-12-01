// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class CustomJsonParser {
  CustomJsonParser._();

  static String _normalizeUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (cleanBase.isEmpty) return '';
    if (trimmed.startsWith('//')) {
      return cleanBase.startsWith('http://') ? 'http:$trimmed' : 'https:$trimmed';
    }
    return trimmed.startsWith('/') ? '$cleanBase$trimmed' : '$cleanBase/$trimmed';
  }

  static List<String> _parseTags(Object? raw) {
    if (raw == null) return const [];
    if (raw is String) {
      return raw
          .trim()
          .split(RegExp(r'[\s,]+'))
          .where((t) => t.isNotEmpty)
          .toList(growable: false);
    }
    if (raw is List) {
      final out = <String>[];
      for (final item in raw) {
        if (item is String && item.trim().isNotEmpty) {
          out.add(item.trim());
        } else if (item is Map) {
          final name = item['name']?.toString().trim() ??
              item['tag']?.toString().trim() ??
              '';
          if (name.isNotEmpty) out.add(name);
        }
      }
      return out;
    }
    return const [];
  }

  static List<BooruPost> parsePosts({
    required String serverId,
    required String baseUrl,
    required Object? decodedJson,
    required CustomSiteSpec spec,
  }) {
    final rawItems = extractJsonPath(decodedJson, spec.itemsPath);
    if (rawItems is! List) return const [];

    final f = spec.fields;
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;

    return parseEach(rawItems, (item) {
      final id = asStr(extractJsonPath(item, f.id));
      if (id.isEmpty) return BooruPost.empty;

      final orig = _normalizeUrl(
        asStr(extractJsonPath(item, f.originalUrl)),
        cleanBase,
      );
      final sample = _normalizeUrl(
        asStr(extractJsonPath(item, f.sampleUrl)),
        cleanBase,
      );
      final thumb = _normalizeUrl(
        asStr(extractJsonPath(item, f.thumbnailUrl)),
        cleanBase,
      );
      if (orig.isEmpty && sample.isEmpty && thumb.isEmpty) {
        return BooruPost.empty;
      }

      final width = asInt(extractJsonPath(item, f.width));
      final height = asInt(extractJsonPath(item, f.height));
      final tags = _parseTags(extractJsonPath(item, f.tags));
      final ratingRaw = asStr(extractJsonPath(item, f.rating));
      final rating = normalizeRating(ratingRaw);
      final score = asInt(extractJsonPath(item, f.score));
      final source = asStr(extractJsonPath(item, f.source));
      final explicitPostUrl = _normalizeUrl(
        asStr(extractJsonPath(item, f.postUrl)),
        cleanBase,
      );
      final postUrl = explicitPostUrl.isNotEmpty
          ? explicitPostUrl
          : (spec.postPermalinkTemplate != null &&
                  spec.postPermalinkTemplate!.isNotEmpty
              ? _normalizeUrl(
                  spec.postPermalinkTemplate!.replaceAll('{id}', id),
                  cleanBase,
                )
              : null);
      final rawVideo = extractJsonPath(item, f.isVideo);
      final isVideo = rawVideo == true ||
          rawVideo?.toString().toLowerCase() == 'true' ||
          isVideoUrl(orig) ||
          isVideoUrl(sample);
      final rawMd5 = asStr(extractJsonPath(item, f.md5)).trim().toLowerCase();
      final md5 = RegExp(r'^[a-f0-9]{32}$').hasMatch(rawMd5) ? rawMd5 : null;
      final title = asStrOrNull(asStr(extractJsonPath(item, f.title)));

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumb.isNotEmpty ? thumb : (sample.isNotEmpty ? sample : orig),
        sampleUrl: sample.isNotEmpty ? sample : (orig.isNotEmpty ? orig : thumb),
        originalUrl: orig.isNotEmpty ? orig : (sample.isNotEmpty ? sample : thumb),
        tags: tags,
        aspectRatio: width > 0 && height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: rating,
        score: score,
        source: asStrOrNull(source),
        postUrl: postUrl,
        title: title,
        isVideo: isVideo,
        md5: md5,
      );
    }).where((p) => p.id.isNotEmpty).toList();
  }

  static List<String> parseSuggestions({
    required Object? decodedJson,
    required CustomSiteSpec spec,
  }) {
    final raw = extractJsonPath(decodedJson, spec.suggestItemsPath);
    if (raw is! List) return const [];
    final out = <String>[];
    for (final item in raw) {
      if (item is String && item.trim().isNotEmpty) {
        out.add(item.trim());
      } else if (item is Map) {
        final v = extractJsonPath(item, spec.suggestItemPath)?.toString().trim() ?? '';
        if (v.isNotEmpty) out.add(v);
      }
    }
    return out;
  }
}
