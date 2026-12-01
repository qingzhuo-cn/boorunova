// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

class PhilomenaParser {
  PhilomenaParser._();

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

      final reps = map['representations'] is Map
          ? Map<String, dynamic>.from(map['representations'] as Map)
          : const <String, dynamic>{};
      final original = _url(reps['full'] ?? map['view_url'], cleanBase);
      final sample = _url(
        reps['large'] ?? reps['medium'] ?? reps['tall'] ?? original,
        cleanBase,
      );
      final thumb = _url(
        reps['thumb'] ?? reps['thumb_small'] ?? reps['small'] ?? sample,
        cleanBase,
      );
      if (thumb.isEmpty && sample.isEmpty && original.isEmpty) continue;

      final width = _int(map['width']);
      final height = _int(map['height']);
      final rawAspect = _double(map['aspect_ratio']);
      final aspectRatio = rawAspect > 0
          ? rawAspect
          : (width > 0 && height > 0 ? width / height : 1.0);

      final tags = map['tags'] is List
          ? (map['tags'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
          : const <String>[];

      final artistTags = <String>[];
      final generalTags = <String>[];
      var rating = 'q';
      for (final tag in tags) {
        final lower = tag.toLowerCase();
        if (lower.startsWith('artist:')) {
          artistTags.add(tag.substring('artist:'.length).trim());
        } else {
          generalTags.add(tag);
        }
        if (lower == 'explicit' || lower == 'grimdark') {
          rating = 'e';
        } else if (lower == 'questionable' || lower == 'suggestive') {
          if (rating != 'e') rating = 'q';
        } else if (lower == 'safe') {
          if (rating != 'e') rating = 's';
        }
      }

      final format = (map['format']?.toString() ?? '').toLowerCase();
      final mime = (map['mime_type']?.toString() ?? '').toLowerCase();
      final isVideo = format == 'webm' ||
          format == 'mp4' ||
          mime.startsWith('video/') ||
          isVideoUrl(original);

      final durationSec = _double(map['duration']);
      final duration = durationSec > 0 ? _formatSeconds(durationSec.round()) : null;

      final sourceUrls = map['source_urls'] is List
          ? (map['source_urls'] as List).whereType<String>().toList()
          : const <String>[];
      final source = (map['source_url']?.toString().trim().isNotEmpty ?? false)
          ? map['source_url'].toString().trim()
          : (sourceUrls.isNotEmpty ? sourceUrls.first : null);

      posts.add(BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: thumb.isNotEmpty ? thumb : sample,
        sampleUrl: sample.isNotEmpty ? sample : original,
        originalUrl: original.isNotEmpty ? original : sample,
        tags: tags,
        tagArtist: artistTags,
        tagGeneral: generalTags,
        aspectRatio: aspectRatio,
        width: width,
        height: height,
        rating: rating,
        score: _int(map['score']),
        source: source,
        postUrl: cleanBase.isEmpty ? null : '$cleanBase/images/$id',
        uploader: map['uploader']?.toString(),
        duration: duration,
        isVideo: isVideo,
      ));
    }
    return posts;
  }

  static List<String> parseSuggestions(List<dynamic> items) {
    final result = <String>[];
    for (final item in items) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      if (name.isNotEmpty) result.add(name);
    }
    return result;
  }

  static List<PostComment> parseComments(
    List<dynamic> items, {
    required String fallbackPostId,
  }) {
    final out = <PostComment>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final body = (m['body']?.toString() ?? '').trim();
      if (body.isEmpty) continue;
      out.add(PostComment(
        id: m['id']?.toString() ?? '',
        postId: m['image_id']?.toString() ?? fallbackPostId,
        creator: (m['author']?.toString().trim().isNotEmpty ?? false)
            ? m['author'].toString().trim()
            : 'Anonymous',
        body: body,
        createdAt: DateTime.tryParse(m['created_at']?.toString() ?? ''),
        score: _int(m['score']),
      ));
    }
    return out;
  }

  static String _url(Object? raw, String baseUrl) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return '';
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    if (baseUrl.isEmpty) return s;
    return s.startsWith('/') ? '$baseUrl$s' : '$baseUrl/$s';
  }

  static int _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? 0;
    return 0;
  }

  static double _double(Object? v) {
    if (v is num) {
      final d = v.toDouble();
      return d.isFinite ? d : 0;
    }
    if (v is String) {
      final d = double.tryParse(v.trim()) ?? 0;
      return d.isFinite ? d : 0;
    }
    return 0;
  }

  static String _formatSeconds(int total) {
    final mins = total ~/ 60;
    final secs = total % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }
}
