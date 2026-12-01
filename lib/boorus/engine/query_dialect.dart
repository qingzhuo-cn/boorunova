// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';

/// 跨引擎查询方言转译器。
///
/// 聚合搜索或可视化高级构建器生成的标准元标签（如 `width:>=1920`、`score:>=100`、
/// `ratio:<0.85`、`order:score`），在不同图站引擎上语法不尽相同：
///  - Danbooru / e621 / Moebooru：原生支持绝大多数标准元标签；
///  - Philomena（Derpibooru / Furbooru）：使用逗号分隔、`width.gte:1920`、`score.gte:100`；
///  - Gelbooru / Rule34 / Safebooru：支持 `score:>=` / `sort:`，但不认 `ratio:`；
///  - Zerochan / KVS / Shimmie2 / Anime-Pictures：仅支持普通关键词标签，需剔除不认识的元标签避免返回空页。
String adaptQueryForEngine(String rawQuery, BooruType type) {
  final tokens = rawQuery
      .trim()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return '';

  switch (type) {
    case BooruType.danbooru:
    case BooruType.e621:
    case BooruType.sankaku:
    case BooruType.hydrus:
    case BooruType.hybooru:
    case BooruType.nozomi:
    case BooruType.unknown:
      return tokens.join(' ');

    case BooruType.szurubooru:
      final out = <String>[];
      for (final t in tokens) {
        final lower = t.toLowerCase();
        if (lower.startsWith('ratio:')) continue;
        if (lower == 'order:score') {
          out.add('sort:score');
        } else if (lower == 'order:random') {
          out.add('sort:random');
        } else if (lower == 'order:date' ||
            lower == 'order:id' ||
            lower == 'order:id_desc') {
          out.add('sort:id');
        } else {
          final cmp = RegExp(r'^(width|height|score):(>=|<=)(\d+)$')
              .firstMatch(lower);
          if (cmp != null) {
            final field = switch (cmp.group(1)!) {
              'width' => 'image-width',
              'height' => 'image-height',
              _ => 'score',
            };
            final val = cmp.group(3)!;
            out.add(cmp.group(2) == '>=' ? '$field:$val..' : '$field:..$val');
          } else {
            out.add(t);
          }
        }
      }
      return out.join(' ');

    case BooruType.moebooru:
      // Moebooru 不支持 ratio:，但支持 width/height/score/order
      return tokens
          .where((t) => !t.toLowerCase().startsWith('ratio:'))
          .join(' ');

    case BooruType.gelbooru:
    case BooruType.gelbooruV2:
    case BooruType.rule34:
    case BooruType.safebooru:
      final out = <String>[];
      for (final t in tokens) {
        final lower = t.toLowerCase();
        if (lower.startsWith('ratio:')) continue;
        if (lower == 'order:score') {
          out.add('sort:score:desc');
        } else if (lower == 'order:date' || lower == 'order:id') {
          out.add('sort:id:desc');
        } else {
          out.add(t);
        }
      }
      return out.join(' ');

    case BooruType.philomena:
      final out = <String>[];
      for (final t in tokens) {
        final lower = t.toLowerCase();
        if (lower.startsWith('order:')) continue;
        if (lower.startsWith('ratio:')) continue;
        final cmp = RegExp(r'^(width|height|score):(>=|<=|>|<)(\d+)$')
            .firstMatch(lower);
        if (cmp != null) {
          final field = cmp.group(1)!;
          final op = switch (cmp.group(2)!) {
            '>=' => 'gte',
            '<=' => 'lte',
            '>' => 'gt',
            _ => 'lt',
          };
          out.add('$field.$op:${cmp.group(3)!}');
        } else {
          out.add(t);
        }
      }
      return out.join(' ');

    case BooruType.zerochan:
    case BooruType.shimmie2:
    case BooruType.animePictures:
    case BooruType.eshuushuu:
    case BooruType.customJson:
      return tokens
          .where((t) => !t.contains(':') && !t.startsWith('-'))
          .join(' ');

    case BooruType.kvs:
      // KVS 保留 order:* 让仓库层原生排序路由消费，剔除其他图站元标签
      return tokens
          .where(
            (t) =>
                t.toLowerCase().startsWith('order:') ||
                (!t.contains(':') && !t.startsWith('-')),
          )
          .join(' ');
  }
}

/// 可视化高级搜索构建器的结构化草稿。
class AdvancedQueryDraft {
  const AdvancedQueryDraft({
    this.includeTags = const [],
    this.excludeTags = const [],
    this.orientation = 'any',
    this.minResolution = 'any',
    this.minScore = 0,
    this.mediaType = 'any',
  });

  /// 从现有查询串反解析为可视化草稿，保留已有标签与条件。
  factory AdvancedQueryDraft.parse(String raw) {
    final includes = <String>[];
    final excludes = <String>[];
    var orientation = 'any';
    var minRes = 'any';
    var minScore = 0;
    var mediaType = 'any';

    final tokens = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    for (final t in tokens) {
      final lower = t.toLowerCase();
      if (lower == 'ratio:<0.85') {
        orientation = 'portrait';
      } else if (lower == 'ratio:>1.25') {
        orientation = 'landscape';
      } else if (lower == 'ratio:0.9..1.1') {
        orientation = 'square';
      } else if (lower == 'width:>=3840') {
        minRes = 'uhd';
      } else if (lower == 'width:>=1920') {
        minRes = 'fhd';
      } else if (lower == 'width:>=1280') {
        minRes = 'hd';
      } else if (lower.startsWith('score:>=')) {
        minScore = int.tryParse(lower.substring(8)) ?? 0;
      } else if (lower == 'video') {
        mediaType = 'video';
      } else if (lower == '-video' || lower == '-animated') {
        mediaType = 'image';
      } else if (lower.startsWith('-') && t.length > 1) {
        excludes.add(t.substring(1));
      } else {
        includes.add(t);
      }
    }
    return AdvancedQueryDraft(
      includeTags: includes,
      excludeTags: excludes,
      orientation: orientation,
      minResolution: minRes,
      minScore: minScore,
      mediaType: mediaType,
    );
  }

  final List<String> includeTags;
  final List<String> excludeTags;

  /// `any` / `portrait` / `landscape` / `square`
  final String orientation;

  /// `any` / `hd` / `fhd` / `uhd`
  final String minResolution;

  /// 0 / 20 / 50 / 100 / 500
  final int minScore;

  /// `any` / `image` / `video`
  final String mediaType;

  /// 编译为标准 Booru 查询串。
  String compile() {
    final out = <String>[
      ...includeTags.where((t) => t.trim().isNotEmpty),
      ...excludeTags
          .where((t) => t.trim().isNotEmpty)
          .map((t) => t.startsWith('-') ? t : '-$t'),
      if (orientation == 'portrait') 'ratio:<0.85',
      if (orientation == 'landscape') 'ratio:>1.25',
      if (orientation == 'square') 'ratio:0.9..1.1',
      if (minResolution == 'hd') 'width:>=1280',
      if (minResolution == 'fhd') 'width:>=1920',
      if (minResolution == 'uhd') 'width:>=3840',
      if (minScore > 0) 'score:>=$minScore',
      if (mediaType == 'video') 'video',
      if (mediaType == 'image') ...['-video', '-animated'],
    ];
    return out.join(' ').trim();
  }
}
