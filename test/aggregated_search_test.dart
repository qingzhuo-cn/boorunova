// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/danbooru/danbooru.dart';
import 'package:boorunova/boorus/engine/booru_engine.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/zerochan/zerochan.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2.0 聚合搜索数据层：并发查询、逐站状态、去重排序。
void main() {
  PostSummary post(
    String id, {
    String serverId = 'a',
    int score = 0,
    String originalUrl = '',
  }) =>
      PostSummary(
        id: id,
        serverId: serverId,
        thumbnailUrl: 'https://x.test/$id.jpg',
        sampleUrl: '',
        originalUrl: originalUrl,
        tags: const [],
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: 's',
        score: score,
      );

  BooruServer server(String id) => BooruServer(
        id: id,
        name: 'Server $id',
        baseUrl: 'https://$id.test',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      );

  test('安全模式逐站过滤，不请求或展示不支持评级的引擎', () async {
    final registry = BooruRegistry()
      ..register(
          BooruType.danbooru,
          () => BooruEngine(
              booru: const Danbooru(),
              repositoryFactory: (_, {serverId}) => _FakeRepo(
                  serverId: serverId!,
                  onSearch: (_) async =>
                      const BooruPageResult(posts: [], hasMore: false))))
      ..register(
          BooruType.zerochan,
          () => BooruEngine(
              booru: const Zerochan(),
              repositoryFactory: (_, {serverId}) => throw StateError(
                  'unsupported repository must not be created')));
    final requested = <String>[];
    final service = AggregatedSearchService(
      registry: registry,
      safeMode: true,
      ratingFor: (_) => 's',
      repositoryFactory: (s) {
        requested.add(s.id);
        return _FakeRepo(
            serverId: s.id,
            onSearch: (_) async => BooruPageResult(
                posts: [post('1', serverId: s.id)], hasMore: false));
      },
    );
    final result = await service.search(
        servers: [server('a'), server('b').copyWith(type: BooruType.zerochan)],
        query: 'cat');
    expect(requested, ['a']);
    expect(result.posts.map((p) => p.serverId), ['a']);
    expect(result.statuses.map((s) => s.serverId), ['a']);
  });

  test('合并结果按复合键去重，按分数稳定降序', () {
    final merged = mergeAggregatedPosts([
      post('1', score: 3),
      post('2', score: 9),
      post('1', score: 3),
      post('1', serverId: 'b', score: 5),
    ]);
    expect(merged.map((p) => '${p.serverId}/${p.id}'), [
      'a/2',
      'b/1',
      'a/1',
    ]);
  });

  test('单站失败不拖垮其他站点，并保留逐站状态与评级', () async {
    final queries = <String, BooruQuery>{};
    final service = AggregatedSearchService(
      registry: BooruRegistry(),
      ratingFor: (s) => s.id == 'a' ? 's' : 'q',
      repositoryFactory: (s) => _FakeRepo(
        serverId: s.id,
        onSearch: (query) async {
          queries[s.id] = query;
          if (s.id == 'b') throw StateError('offline');
          return BooruPageResult(
            posts: [post('1', serverId: s.id, score: 2)],
            hasMore: true,
          );
        },
      ),
    );

    final result = await service.search(
      servers: [server('a'), server('b')],
      query: 'cat_ears',
      perServerLimit: 20,
    );

    expect(result.successCount, 1);
    expect(result.failedCount, 1);
    expect(result.posts.single.serverId, 'a');
    expect(result.statuses.first.ok, isTrue);
    expect(result.statuses.first.hasMore, isTrue);
    expect(result.statuses.last.error, isA<StateError>());
    expect(queries['a']!.rating, 's');
    expect(queries['b']!.rating, 'q');
    expect(queries['a']!.tags, 'cat_ears');
  });
}

class _FakeRepo implements BooruRepository {
  _FakeRepo({required this.serverId, required this.onSearch});

  @override
  final String serverId;

  @override
  void dispose() {}

  final Future<BooruPageResult> Function(BooruQuery query) onSearch;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) => onSearch(query);

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async => [];

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      const [];

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => const [];

  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;

  @override
  Map<String, String> get mediaHeaders => const {};
}
