// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';

/// 一个引擎家族及其站点（保持传入顺序：置顶/用户排序不会被分组打乱）。
class ServerFamily {
  const ServerFamily({required this.type, required this.servers});

  final BooruType type;
  final List<BooruServer> servers;
}

/// 按引擎类型分组，组顺序 = 该家族第一次出现的位置。
///
/// 纯函数便于穷举：混合家族、同一家族多站点、空列表、未知类型。
List<ServerFamily> groupServersByFamily(List<BooruServer> servers) {
  final order = <BooruType>[];
  final byType = <BooruType, List<BooruServer>>{};
  for (final server in servers) {
    final list = byType.putIfAbsent(server.type, () {
      order.add(server.type);
      return <BooruServer>[];
    });
    list.add(server);
  }
  return [
    for (final type in order)
      ServerFamily(type: type, servers: byType[type]!),
  ];
}
