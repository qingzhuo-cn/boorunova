// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/screens/server/server_grouping.dart';
import 'package:flutter_test/flutter_test.dart';

/// 站点按引擎家族分组（OPT B3）：组序=首次出现，组内保持原顺序。
void main() {
  BooruServer server(String id, BooruType type) => BooruServer(
        id: id,
        name: id,
        baseUrl: 'https://$id.test',
        type: type,
        createdAt: DateTime(2026),
      );

  test('混合家族按首次出现分组，组内顺序不变', () {
    final family = groupServersByFamily([
      server('a', BooruType.danbooru),
      server('b', BooruType.gelbooruV2),
      server('c', BooruType.danbooru),
      server('d', BooruType.moebooru),
      server('e', BooruType.gelbooruV2),
    ]);

    expect(family.map((f) => f.type), [
      BooruType.danbooru,
      BooruType.gelbooruV2,
      BooruType.moebooru,
    ]);
    expect(family[0].servers.map((s) => s.id), ['a', 'c']);
    expect(family[1].servers.map((s) => s.id), ['b', 'e']);
    expect(family[2].servers.map((s) => s.id), ['d']);
  });

  test('空列表返回空分组，未知类型也单独成组', () {
    expect(groupServersByFamily(const []), isEmpty);
    final family = groupServersByFamily([
      server('x', BooruType.unknown),
      server('y', BooruType.hydrus),
    ]);
    expect(family, hasLength(2));
    expect(family.map((f) => f.type), [BooruType.unknown, BooruType.hydrus]);
  });
}
