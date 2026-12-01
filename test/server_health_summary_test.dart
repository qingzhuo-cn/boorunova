// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/provider/server_health.dart';
import 'package:boorunova/presentation/screens/server/server_health_summary.dart';
import 'package:flutter_test/flutter_test.dart';

/// 站点健康概览（新功能迭代）：逐站状态汇总。
void main() {
  BooruServer server(String id) => BooruServer(
        id: id,
        name: id,
        baseUrl: 'https://$id.test',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      );

  test('按状态计数，异常数为被拒/错误/不可达之和', () {
    final servers = [server('a'), server('b'), server('c'), server('d')];
    final summary = summarizeServerHealth(servers, {
      'a': const ServerHealth(status: ServerHealthStatus.ok),
      'b': const ServerHealth(status: ServerHealthStatus.slow),
      'c': const ServerHealth(status: ServerHealthStatus.rejected),
      'd': const ServerHealth(status: ServerHealthStatus.unreachable),
    });

    expect(summary.healthy, 1);
    expect(summary.slow, 1);
    expect(summary.rejected, 1);
    expect(summary.unreachable, 1);
    expect(summary.issueCount, 2);
    expect(summary.hasData, isTrue);
    expect(summary.total, 4);
  });

  test('健康详情按严重程度排序，异常站点排在前面', () {
    final servers = [
      server('ok'),
      server('unknown'),
      server('bad'),
      server('slow'),
      server('rejected'),
    ];
    final ordered = sortedServersByHealth(servers, {
      'ok': const ServerHealth(status: ServerHealthStatus.ok),
      'bad': const ServerHealth(status: ServerHealthStatus.unreachable),
      'slow': const ServerHealth(status: ServerHealthStatus.slow),
      'rejected': const ServerHealth(status: ServerHealthStatus.rejected),
    });
    expect(ordered.map((s) => s.id), [
      'bad',
      'rejected',
      'slow',
      'ok',
      'unknown',
    ]);
  });

  test('未检查/检查中不冒充有结果，缺失条目算 unknown', () {
    final summary = summarizeServerHealth(
      [server('a'), server('b'), server('c')],
      {'a': const ServerHealth(status: ServerHealthStatus.checking)},
    );
    expect(summary.checking, 1);
    expect(summary.unknown, 2);
    expect(summary.hasData, isFalse);
    expect(summary.issueCount, 0);
  });
}
