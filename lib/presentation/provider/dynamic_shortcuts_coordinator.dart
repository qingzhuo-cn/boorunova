// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';

/// 纯函数：根据用户置顶站点与常用搜索生成最多 [maxCount] 条 Android 动态桌面快捷方式。
///
/// 隐私边界：只要开启了应用锁（[locked]）或无痕模式（[incognito]），
/// 立即返回空列表，避免在系统桌面长按菜单暴露站点名或搜索词。
List<DynamicShortcutSpec> buildDynamicShortcuts({
  required List<BooruServer> servers,
  required Set<String> pinnedIds,
  required List<SavedSearch> savedSearches,
  required bool locked,
  required bool incognito,
  int maxCount = 4,
}) {
  if (locked || incognito || maxCount <= 0) return const [];

  final out = <DynamicShortcutSpec>[];
  final usedIds = <String>{};

  // 1. 优先置顶站点，其次按顺序取前两个站点
  final orderedServers = <BooruServer>[
    for (final s in servers)
      if (pinnedIds.contains(s.id)) s,
    for (final s in servers)
      if (!pinnedIds.contains(s.id)) s,
  ];
  final serverCap = savedSearches.isEmpty ? maxCount : (maxCount >= 2 ? 2 : 1);
  for (final s in orderedServers) {
    if (out.length >= serverCap || out.length >= maxCount) break;
    final name = s.name.trim();
    if (name.isEmpty || s.id.trim().isEmpty) continue;
    final id = 'srv_${s.id}';
    if (!usedIds.add(id)) continue;
    out.add(DynamicShortcutSpec(
      id: id,
      shortLabel: _clipLabel(name, 14),
      longLabel: _clipLabel(name, 28),
      uri: Uri(
        scheme: 'boorunova',
        host: 'server',
        queryParameters: <String, String>{'id': s.id},
      ).toString(),
    ));
  }

  // 2. 其余槽位填充关注订阅 / 保存的搜索（订阅优先）
  final orderedSearches = <SavedSearch>[
    for (final q in savedSearches)
      if (q.subscribed) q,
    for (final q in savedSearches)
      if (!q.subscribed) q,
  ];
  for (final item in orderedSearches) {
    if (out.length >= maxCount) break;
    final query = item.query.trim();
    final label = item.name.trim().isNotEmpty ? item.name.trim() : query;
    if (query.isEmpty || label.isEmpty) continue;
    final id = 'srch_${item.id}';
    if (!usedIds.add(id)) continue;
    out.add(DynamicShortcutSpec(
      id: id,
      shortLabel: _clipLabel(label, 14),
      longLabel: _clipLabel(label, 28),
      uri: Uri(
        scheme: 'boorunova',
        host: 'search',
        queryParameters: <String, String>{'q': query},
      ).toString(),
    ));
  }

  return out;
}

String _clipLabel(String raw, int maxLen) {
  final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxLen) return clean;
  return '${clean.substring(0, maxLen - 1)}…';
}

/// 同步动态桌面快捷方式到原生通道（100% 离线本地计算）。
Future<void> syncDynamicShortcuts({
  required AppShortcutsPlatform platform,
  required List<BooruServer> servers,
  required Set<String> pinnedIds,
  required List<SavedSearch> savedSearches,
  required bool locked,
  required bool incognito,
}) {
  final specs = buildDynamicShortcuts(
    servers: servers,
    pinnedIds: pinnedIds,
    savedSearches: savedSearches,
    locked: locked,
    incognito: incognito,
  );
  return platform.setDynamicShortcuts(specs);
}
