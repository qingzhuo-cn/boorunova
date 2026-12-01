// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';

/// 解析 SauceNAO `output_type=2` JSON 响应。
List<ReverseSearchMatch> parseSauceNaoJson(Object? decoded) {
  if (decoded is! Map) return const [];
  final results = decoded['results'];
  if (results is! List) return const [];

  final matches = <ReverseSearchMatch>[];
  for (final item in results) {
    if (item is! Map) continue;
    final header = item['header'] is Map
        ? Map<String, dynamic>.from(item['header'] as Map)
        : const <String, dynamic>{};
    final data = item['data'] is Map
        ? Map<String, dynamic>.from(item['data'] as Map)
        : const <String, dynamic>{};

    final sim = double.tryParse(header['similarity']?.toString() ?? '') ?? 0.0;
    final thumb = header['thumbnail']?.toString().trim();
    final indexName = header['index_name']?.toString().trim() ?? '';
    final extUrls = <String>[
      if (data['ext_urls'] is List)
        for (final u in (data['ext_urls'] as List))
          if (u != null && u.toString().trim().isNotEmpty) u.toString().trim(),
    ];
    final title = _firstNonEmpty([
      data['title'],
      data['material'],
      data['source'],
      indexName,
    ]);
    final author = _firstNonEmptyOrNull([
      data['member_name'],
      data['creator'],
      data['author_name'],
      data['twitter_user_handle'],
    ]);

    matches.add(ReverseSearchMatch(
      engine: ReverseSearchEngine.saucenao,
      similarity: sim.clamp(0.0, 100.0),
      title: title.isEmpty ? 'SauceNAO Match' : title,
      author: author,
      thumbnailUrl: (thumb != null && thumb.isNotEmpty) ? thumb : null,
      externalUrls: extUrls,
      sourceInfo: indexName.isNotEmpty ? indexName : null,
    ));
  }

  matches.sort((a, b) => b.similarity.compareTo(a.similarity));
  return matches;
}

/// 解析 Trace.moe (`api.trace.moe/search?anilistInfo`) JSON 响应。
List<ReverseSearchMatch> parseTraceMoeJson(Object? decoded) {
  if (decoded is! Map) return const [];
  final results = decoded['result'];
  if (results is! List) return const [];

  final matches = <ReverseSearchMatch>[];
  for (final item in results) {
    if (item is! Map) continue;
    final rawSim = item['similarity'];
    final simFrac = rawSim is num
        ? rawSim.toDouble()
        : (double.tryParse(rawSim?.toString() ?? '') ?? 0.0);
    final similarity = (simFrac <= 1.0 ? simFrac * 100.0 : simFrac).clamp(0.0, 100.0);

    final anilist = item['anilist'];
    String title = '';
    int? anilistId;
    if (anilist is Map) {
      anilistId = anilist['id'] is num ? (anilist['id'] as num).toInt() : null;
      final t = anilist['title'];
      if (t is Map) {
        title = _firstNonEmpty([t['native'], t['romaji'], t['english']]);
      }
    } else if (anilist is num) {
      anilistId = anilist.toInt();
    }
    if (title.isEmpty) {
      title = item['filename']?.toString().trim() ?? 'Anime Scene';
    }

    final ep = item['episode']?.toString().trim();
    final fromSec = item['from'] is num ? (item['from'] as num).round() : null;
    final infoParts = <String>[
      if (ep != null && ep.isNotEmpty) 'EP $ep',
      if (fromSec != null) _formatTimecode(fromSec),
    ];

    final urls = <String>[
      if (anilistId != null && anilistId > 0)
        'https://anilist.co/anime/$anilistId',
      if (item['video'] is String && (item['video'] as String).isNotEmpty)
        item['video'] as String,
    ];

    final thumb = item['image']?.toString().trim();
    matches.add(ReverseSearchMatch(
      engine: ReverseSearchEngine.traceMoe,
      similarity: similarity,
      title: title,
      thumbnailUrl: (thumb != null && thumb.isNotEmpty) ? thumb : null,
      externalUrls: urls,
      sourceInfo: infoParts.isEmpty ? null : infoParts.join(' · '),
    ));
  }

  matches.sort((a, b) => b.similarity.compareTo(a.similarity));
  return matches;
}

final RegExp _iqdbTableRe = RegExp(
  r'<table\b[^>]*>([\s\S]*?)</table>',
  caseSensitive: false,
);
final RegExp _iqdbSimRe = RegExp(r'(\d{1,3})%\s*similarity', caseSensitive: false);
final RegExp _iqdbDimRe = RegExp(r'(\d{2,5})\s*[×x]\s*(\d{2,5})');
final RegExp _iqdbHrefRe = RegExp(
  r'''href=["'](https?:[^"']+|//[^"']+)["']''',
  caseSensitive: false,
);
final RegExp _iqdbImgRe = RegExp(
  r'''<img\b[^>]*src=["']([^"']+)["']''',
  caseSensitive: false,
);

/// 解析 IQDB HTML 结果页。
List<ReverseSearchMatch> parseIqdbHtml(String html) {
  if (html.isEmpty || html.toLowerCase().contains('no relevant matches')) {
    return const [];
  }
  final matches = <ReverseSearchMatch>[];
  for (final m in _iqdbTableRe.allMatches(html)) {
    final block = m.group(1)!;
    final simMatch = _iqdbSimRe.firstMatch(block);
    if (simMatch == null) continue;
    final sim = double.tryParse(simMatch.group(1)!) ?? 0.0;

    final urls = <String>[];
    for (final hm in _iqdbHrefRe.allMatches(block)) {
      var u = hm.group(1)!.trim();
      if (u.startsWith('//')) u = 'https:$u';
      if (u.contains('iqdb.org')) continue;
      if (!urls.contains(u)) urls.add(u);
    }
    if (urls.isEmpty) continue;

    var thumb = _iqdbImgRe.firstMatch(block)?.group(1)?.trim();
    if (thumb != null && thumb.isNotEmpty) {
      if (thumb.startsWith('//')) {
        thumb = 'https:$thumb';
      } else if (thumb.startsWith('/')) {
        thumb = 'https://iqdb.org$thumb';
      }
    }

    final dim = _iqdbDimRe.firstMatch(block);
    final w = dim != null ? int.tryParse(dim.group(1)!) : null;
    final h = dim != null ? int.tryParse(dim.group(2)!) : null;

    final host = Uri.tryParse(urls.first)?.host ?? 'IQDB Match';
    matches.add(ReverseSearchMatch(
      engine: ReverseSearchEngine.iqdb,
      similarity: sim.clamp(0.0, 100.0),
      title: host,
      thumbnailUrl: thumb,
      externalUrls: urls,
      sourceInfo: (w != null && h != null) ? '$w×$h' : null,
      width: w,
      height: h,
    ));
  }

  matches.sort((a, b) => b.similarity.compareTo(a.similarity));
  return matches;
}

String _firstNonEmpty(List<Object?> values) {
  for (final v in values) {
    final s = v?.toString().trim() ?? '';
    if (s.isNotEmpty) return s;
  }
  return '';
}

String? _firstNonEmptyOrNull(List<Object?> values) {
  final s = _firstNonEmpty(values);
  return s.isEmpty ? null : s;
}

String _formatTimecode(int totalSec) {
  if (totalSec < 0) return '0:00';
  final m = totalSec ~/ 60;
  final s = totalSec % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
