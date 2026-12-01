// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/post_selection.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2.0 大数据量回归：聚合合并、黑名单过滤、批量选择在几千条时仍正确。
void main() {
  PostSummary post(int i, {String serverId = 'srv'}) => PostSummary(
        id: '$i',
        serverId: serverId,
        thumbnailUrl: 'https://x.test/$i.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: ['tag_${i % 50}', if (i % 17 == 0) 'blocked'],
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: 's',
        score: i % 100,
      );

  test('5000 条多站结果去重后仍稳定排序', () {
    final input = <PostSummary>[
      for (var i = 0; i < 5000; i++) post(i, serverId: 'srv_${i % 10}'),
      for (var i = 0; i < 500; i++) post(i, serverId: 'srv_${i % 10}'),
    ];
    final merged = mergeAggregatedPosts(input);
    expect(merged.length, 5000);
    for (var i = 1; i < merged.length; i++) {
      final prev = merged[i - 1];
      final curr = merged[i];
      expect(
        prev.score > curr.score ||
            (prev.score == curr.score &&
                '${prev.serverId}/${prev.id}'
                    .compareTo('${curr.serverId}/${curr.id}') <=
                    0),
        isTrue,
      );
    }
  });

  test('5000 条帖子黑名单过滤保持正确数量', () {
    final blocked = <int, BooruTag>{
      for (var i = 0; i < 20; i++)
        i: BooruTag(name: 'tag_$i'),
    };
    final posts = [for (var i = 0; i < 5000; i++) post(i)];
    final filtered = filterBlockedPosts(posts, blocked);
    expect(filtered.length, 5000 - (5000 / 50 * 20).round());
  });

  test('5000 个选择键按列表顺序返回', () {
    final posts = [for (var i = 0; i < 5000; i++) post(i)];
    final keys = {for (var i = 0; i < 5000; i += 2) postKeyOf(posts[i])};
    final selected = selectedPostsByKeys(posts, keys);
    expect(selected.length, 2500);
    expect(selected.first.id, '0');
    expect(selected.last.id, '4998');
  });
}
