// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/presentation/widgets/common/post_export.dart';

/// 收藏批量分享链接：优先帖子页，退回原图地址；去重并保持顺序。
String favoriteShareText(List<BooruPost> posts) =>
    postsShareText(posts.map(PostSummary.fromBooruPost));

/// 收藏导出 JSON：保留帖子原始字段，方便备份/迁移。
String favoritesExportJson(
  List<BooruPost> posts, {
  DateTime? exportedAt,
}) =>
    postsExportJson(
      posts.map(PostSummary.fromBooruPost),
      exportedAt: exportedAt,
    );

/// 解析收藏导出 JSON；兼容导出信封与裸帖子数组。
///
/// 无效条目跳过；一条都解析不出来时抛 [FormatException]，让 UI 显示
/// 「文件格式不正确」，而不是静默导入 0 条。
List<BooruPost> parseFavoritesExport(String source) {
  final decoded = jsonDecode(source);
  final raw = decoded is Map<String, dynamic> ? decoded['posts'] : decoded;
  if (raw is! List) throw const FormatException('posts missing');
  final posts = <BooruPost>[];
  for (final item in raw) {
    if (item is! Map) continue;
    try {
      posts.add(BooruPost.fromJson(Map<String, dynamic>.from(item)));
    } catch (_) {}
  }
  if (posts.isEmpty) throw const FormatException('no valid posts');
  return posts;
}

/// 导入合并：同站点同帖子 id 视为重复，保留已有收藏顺序。
List<BooruPost> mergeFavoriteImports(
  List<BooruPost> existing,
  List<BooruPost> imported,
) {
  final seen = {for (final p in existing) '${p.serverId}|${p.id}'};
  return [
    ...existing,
    for (final p in imported)
      if (seen.add('${p.serverId}|${p.id}')) p,
  ];
}
