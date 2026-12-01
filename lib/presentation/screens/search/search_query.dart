// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

/// 把热门标签接到当前查询后面，形成组合搜索草稿。
///
/// 已包含该标签时不重复追加；空查询直接返回标签。大小写不敏感去重，
/// 因为 booru 标签本身通常小写，但用户可能手输过大写。
String composeSearchQuery(String current, String tag) {
  final next = tag.trim();
  final base = current.trim();
  if (next.isEmpty) return base;
  if (base.isEmpty) return next;
  final tokens = base.split(RegExp(r'\s+'));
  if (tokens.any((t) => t.toLowerCase() == next.toLowerCase())) return base;
  return '$base $next';
}
