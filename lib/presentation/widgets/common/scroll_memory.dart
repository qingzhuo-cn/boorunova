// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter/widgets.dart';

/// 列表滚动位置的存储键（OPT B3「返回位置保持」）。
///
/// 位置本身交给 Flutter 的 [PageStorage]：滚动容器挂上 [PageStorageKey]
/// 后，同一路由内重建/切换键时会自动保存旧偏移并在回来时恢复。
/// 这里只负责把「同一份内容」定义成同一个键——站点、查询与评级任一变化
/// 都是另一份列表，不能共用 A 站的位置去打开 B 站。
String homeScrollStorageKey({
  String? serverId,
  required String query,
  String? rating,
}) =>
    'home|${serverId ?? ''}|${rating ?? ''}|$query';

/// 探索页每个 tab 有自己的查询串，位置也按站点 + 查询隔离。
String exploreScrollStorageKey({
  String? serverId,
  required String query,
}) =>
    'explore|${serverId ?? ''}|$query';

/// 收藏 / 浏览历史 / 搜索历史这些不随查询变化的页面用固定键。
const PageStorageKey<String> favoritesScrollStorageKey =
    PageStorageKey<String>('favorites');
const PageStorageKey<String> historyScrollStorageKey =
    PageStorageKey<String>('history');
const PageStorageKey<String> searchHistoryScrollStorageKey =
    PageStorageKey<String>('search_history');
