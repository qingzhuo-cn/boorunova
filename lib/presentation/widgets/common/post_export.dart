// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/engine/booru_repository.dart';

/// 批量分享链接：优先帖子页，退回原图；去重并保持顺序。
String postsShareText(Iterable<PostSummary> posts) {
  final seen = <String>{};
  final links = <String>[];
  for (final post in posts) {
    final link = permalinkOf(post);
    if (link.isEmpty || !seen.add(link)) continue;
    links.add(link);
  }
  return links.join('\n');
}

/// 批量导出 JSON：帖子字段走持久化模型，保留完整信息。
String postsExportJson(
  Iterable<PostSummary> posts, {
  DateTime? exportedAt,
}) {
  return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
    'app': 'BooruNova',
    'version': 1,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    'posts': [for (final post in posts) post.toPost().toJson()],
  });
}
