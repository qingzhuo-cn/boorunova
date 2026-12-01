// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/provider/server_health.dart';

/// 站点健康概览：把逐条健康指示器汇总成一行可读数字。
class ServerHealthSummary {
  const ServerHealthSummary({
    required this.healthy,
    required this.slow,
    required this.rejected,
    required this.error,
    required this.unreachable,
    required this.checking,
    required this.unknown,
  });

  final int healthy;
  final int slow;
  final int rejected;
  final int error;
  final int unreachable;
  final int checking;
  final int unknown;

  int get total =>
      healthy + slow + rejected + error + unreachable + checking + unknown;

  int get issueCount => rejected + error + unreachable;

  /// 是否至少有一条真实检查结果（unknown/checking 不算）。
  bool get hasData => healthy + slow + rejected + error + unreachable > 0;
}

ServerHealthSummary summarizeServerHealth(
  List<BooruServer> servers,
  Map<String, ServerHealth> health,
) {
  var healthy = 0, slow = 0, rejected = 0, error = 0;
  var unreachable = 0, checking = 0, unknown = 0;
  for (final server in servers) {
    switch (health[server.id]?.status ?? ServerHealthStatus.unknown) {
      case ServerHealthStatus.ok:
        healthy++;
      case ServerHealthStatus.slow:
        slow++;
      case ServerHealthStatus.rejected:
        rejected++;
      case ServerHealthStatus.error:
        error++;
      case ServerHealthStatus.unreachable:
        unreachable++;
      case ServerHealthStatus.checking:
        checking++;
      case ServerHealthStatus.unknown:
        unknown++;
    }
  }
  return ServerHealthSummary(
    healthy: healthy,
    slow: slow,
    rejected: rejected,
    error: error,
    unreachable: unreachable,
    checking: checking,
    unknown: unknown,
  );
}

/// 严重程度排序：异常优先，健康与未检查靠后。数字越小越靠前。
int serverHealthSeverity(ServerHealthStatus status) => switch (status) {
      ServerHealthStatus.unreachable => 0,
      ServerHealthStatus.error => 1,
      ServerHealthStatus.rejected => 2,
      ServerHealthStatus.slow => 3,
      ServerHealthStatus.ok => 4,
      ServerHealthStatus.checking => 5,
      ServerHealthStatus.unknown => 6,
    };

/// 健康详情列表顺序：把需要用户处理的站点排在最前面。
List<BooruServer> sortedServersByHealth(
  List<BooruServer> servers,
  Map<String, ServerHealth> health,
) {
  final ordered = [...servers];
  ordered.sort((a, b) {
    final byStatus = serverHealthSeverity(
      health[a.id]?.status ?? ServerHealthStatus.unknown,
    ).compareTo(serverHealthSeverity(
      health[b.id]?.status ?? ServerHealthStatus.unknown,
    ));
    return byStatus != 0 ? byStatus : a.name.compareTo(b.name);
  });
  return ordered;
}
