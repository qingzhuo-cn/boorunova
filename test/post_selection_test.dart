// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/presentation/widgets/common/post_selection.dart';
import 'package:flutter_test/flutter_test.dart';

/// 图集批量选择（新功能迭代）：按复合键取选中项并保持顺序。
void main() {
  PostSummary post(String id, {String serverId = 'srv'}) => PostSummary(
        id: id,
        serverId: serverId,
        thumbnailUrl: '',
        sampleUrl: '',
        originalUrl: '',
        tags: const [],
        aspectRatio: 1,
        width: 1,
        height: 1,
        rating: 's',
        score: 0,
      );

  test('选中项按列表顺序返回，跨站点同 id 不误选', () {
    final posts = [post('1'), post('2', serverId: 'b'), post('3')];
    final selected = selectedPostsByKeys(posts, {'srv/3', 'srv/1'});
    expect(selected.map((p) => p.id), ['1', '3']);
  });

  test('空选择返回空列表', () {
    expect(selectedPostsByKeys([post('1')], const {}), isEmpty);
  });
}
