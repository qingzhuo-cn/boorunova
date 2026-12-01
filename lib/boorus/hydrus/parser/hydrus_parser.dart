// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class HydrusParser {
  HydrusParser._();

  static String _formatMsDuration(int ms) {
    if (ms <= 0) return '';
    final totalSec = (ms / 1000).round();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final ss = s.toString().padLeft(2, '0');
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
    return '$m:$ss';
  }

  /// 提取 Hydrus 标签（兼容新版 `tags.<svc>.display_tags["0"]` 与旧版
  /// `service_names_to_statuses_to_display_tags` 两种 JSON 形态）。
  static ({
    List<String> all,
    List<String> artist,
    List<String> character,
    List<String> copyright,
    List<String> meta,
    List<String> general,
  }) _parseTags(Map<String, dynamic> meta) {
    final seen = <String>{};
    final all = <String>[];
    final artist = <String>[];
    final character = <String>[];
    final copyright = <String>[];
    final metaTags = <String>[];
    final general = <String>[];

    void addTag(String raw) {
      final t = raw.trim();
      if (t.isEmpty || !seen.add(t)) return;
      all.add(t);
      final lower = t.toLowerCase();
      if (lower.startsWith('creator:') || lower.startsWith('artist:')) {
        artist.add(t.substring(t.indexOf(':') + 1).trim());
      } else if (lower.startsWith('character:')) {
        character.add(t.substring('character:'.length).trim());
      } else if (lower.startsWith('series:') || lower.startsWith('copyright:')) {
        copyright.add(t.substring(t.indexOf(':') + 1).trim());
      } else if (lower.startsWith('meta:')) {
        metaTags.add(t.substring('meta:'.length).trim());
      } else {
        general.add(t);
      }
    }

    final tagsObj = meta['tags'];
    if (tagsObj is Map) {
      for (final svc in tagsObj.values) {
        if (svc is! Map) continue;
        final display = svc['display_tags'] ?? svc['storage_tags'];
        if (display is Map) {
          final current = display['0'];
          if (current is List) {
            for (final item in current) {
              if (item is String) addTag(item);
            }
          }
        }
      }
    }

    final legacy = meta['service_names_to_statuses_to_display_tags'] ??
        meta['service_names_to_statuses_to_tags'];
    if (legacy is Map) {
      for (final svc in legacy.values) {
        if (svc is! Map) continue;
        final current = svc['0'];
        if (current is List) {
          for (final item in current) {
            if (item is String) addTag(item);
          }
        }
      }
    }

    return (
      all: all,
      artist: artist,
      character: character,
      copyright: copyright,
      meta: metaTags,
      general: general,
    );
  }

  static List<BooruPost> parseMetadata(
    String serverId,
    String baseUrl,
    List<dynamic> metadataList,
  ) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return parseEach(metadataList, (meta) {
      final id = asStr(meta['file_id']);
      if (id.isEmpty) return BooruPost.empty;

      final width = asInt(meta['width']);
      final height = asInt(meta['height']);
      final mime = asStr(meta['mime']).toLowerCase();
      final isVideo = mime.startsWith('video/');
      final durationMs = asInt(meta['duration']);
      final duration = durationMs > 0 ? _formatMsDuration(durationMs) : null;
      final knownUrls = asStrList(meta['known_urls']);
      final source = knownUrls.isNotEmpty ? knownUrls.first : null;
      final rawHash = asStr(meta['hash']).trim().toLowerCase();
      final md5 = RegExp(r'^[a-f0-9]{32}$').hasMatch(rawHash) ? rawHash : null;

      final parsedTags = _parseTags(meta);
      final thumbUrl = '$cleanBase/get_files/thumbnail?file_id=$id';
      final fileUrl = '$cleanBase/get_files/file?file_id=$id';

      return BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumbUrl,
        sampleUrl: isVideo ? fileUrl : fileUrl,
        originalUrl: fileUrl,
        tags: parsedTags.all,
        tagGeneral: parsedTags.general,
        tagArtist: parsedTags.artist,
        tagCharacter: parsedTags.character,
        tagCopyright: parsedTags.copyright,
        tagMeta: parsedTags.meta,
        aspectRatio: width > 0 && height > 0 ? width / height : 1.0,
        width: width,
        height: height,
        rating: 'q',
        score: 0,
        source: source,
        postUrl: source ?? fileUrl,
        duration: duration,
        isVideo: isVideo,
        md5: md5,
      );
    }).where((p) => p.id.isNotEmpty).toList();
  }

  static List<String> parseTagSuggestions(List<dynamic> rawTags) {
    final out = <String>[];
    for (final item in rawTags) {
      if (item is Map) {
        final v = item['value']?.toString().trim() ?? '';
        if (v.isNotEmpty) out.add(v);
      } else if (item is String && item.trim().isNotEmpty) {
        out.add(item.trim());
      }
    }
    return out;
  }
}
