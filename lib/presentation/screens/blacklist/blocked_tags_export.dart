// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';

/// 导出黑名单：带作用域，便于换机/多设备同步。
String blockedTagsExportJson(
  Iterable<BooruTag> tags, {
  DateTime? exportedAt,
}) {
  return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
    'app': 'BooruNova',
    'version': 1,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    'blockedTags': [
      for (final tag in tags)
        if (tag.name.trim().isNotEmpty) tag.toJson(),
    ],
  });
}

/// 解析黑名单导出；兼容 `blockedTags` 信封与裸标签数组。
List<BooruTag> parseBlockedTagsExport(String source) {
  final decoded = jsonDecode(source);
  final raw =
      decoded is Map<String, dynamic> ? decoded['blockedTags'] : decoded;
  if (raw is! List) throw const FormatException('blockedTags missing');
  final tags = <BooruTag>[];
  for (final item in raw) {
    if (item is! Map) continue;
    try {
      final tag = BooruTag.fromJson(Map<String, dynamic>.from(item));
      if (tag.name.trim().isNotEmpty) tags.add(tag);
    } catch (_) {}
  }
  if (tags.isEmpty) throw const FormatException('no valid blocked tags');
  return tags;
}
