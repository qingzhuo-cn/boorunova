// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/query_dialect.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/foundation/util/perceptual_hash.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 聚合搜索中单个站点的结果状态。
class AggregatedServerStatus {
  const AggregatedServerStatus({
    required this.serverId,
    required this.serverName,
    required this.ok,
    required this.count,
    required this.hasMore,
    this.error,
  });

  final String serverId;
  final String serverName;
  final bool ok;
  final int count;
  final bool hasMore;
  final Object? error;
}

/// 聚合搜索返回：合并后的帖子 + 每个站点自己的成功/失败状态。
class AggregatedSearchResult {
  const AggregatedSearchResult({
    required this.posts,
    required this.statuses,
  });

  final List<PostSummary> posts;
  final List<AggregatedServerStatus> statuses;

  int get successCount => statuses.where((s) => s.ok).length;
  int get failedCount => statuses.where((s) => !s.ok).length;
  bool get hasMore => statuses.any((s) => s.hasMore);
}

/// 合并多站结果：按 `serverId/postId` 去重，按分数降序。
///
/// 分数相同用 id/serverId 兜底，保证每次刷新顺序稳定；聚合搜索的「随机
/// 跳动」比「排序不完全精确」更让人困惑。
List<PostSummary> mergeAggregatedPosts(Iterable<PostSummary> posts) {
  final seen = <String>{};
  final merged = <PostSummary>[];
  for (final post in posts) {
    if (seen.add('${post.serverId}/${post.id}')) merged.add(post);
  }
  merged.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byServer = a.serverId.compareTo(b.serverId);
    return byServer != 0 ? byServer : a.id.compareTo(b.id);
  });
  return merged;
}

final RegExp _md5HexRe = RegExp(r'^[a-f0-9]{32}$');
final RegExp _urlMd5Re = RegExp(
  r'(?:^|[/_\-])([a-fA-F0-9]{32})(?:\.[a-zA-Z0-9]+|[?#]|$)',
);
final RegExp _pixivIdRe = RegExp(
  r'(?:pixiv\.net/(?:[a-z]{2}/)?artworks/|illust_id=|pximg\.net/.*?/)(\d{5,})(?:_p\d+)?',
  caseSensitive: false,
);
final RegExp _xStatusRe = RegExp(
  r'(?:twitter\.com|x\.com)/[^/]+/status/(\d+)',
  caseSensitive: false,
);

/// 提取帖子的 32 位小写 MD5：优先用 API 显式返回的 `post.md5`，其次从媒体 URL 文件名提取。
String? extractPostMd5(PostSummary post) {
  final direct = post.md5?.trim().toLowerCase();
  if (direct != null && _md5HexRe.hasMatch(direct)) return direct;
  for (final url in <String>[
    post.originalUrl,
    post.sampleUrl,
    post.thumbnailUrl,
  ]) {
    if (url.isEmpty) continue;
    final match = _urlMd5Re.firstMatch(url);
    if (match != null) return match.group(1)!.toLowerCase();
  }
  return null;
}

/// 规范化作品来源链接，使跨站镜像指向同一 Pixiv / X / 外链作品时能命中同一键。
String? normalizeSourceKey(String? rawSource) {
  final trimmed = rawSource?.trim() ?? '';
  if (trimmed.isEmpty) return null;

  final pixiv = _pixivIdRe.firstMatch(trimmed);
  if (pixiv != null) return 'pixiv:${pixiv.group(1)!}';

  final xStatus = _xStatusRe.firstMatch(trimmed);
  if (xStatus != null) return 'x:${xStatus.group(1)!}';

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  var path = uri.path;
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty || path == '/') return null;
  return 'url:$host$path';
}

/// 跨站聚合搜索去重折叠后的条目：展示最高分辨率代表帖，同时保留全部站点镜像。
class CollapsedAggregatedPost {
  const CollapsedAggregatedPost({
    required this.primary,
    required this.mirrors,
    required this.matchReason,
  });

  final PostSummary primary;
  final List<PostSummary> mirrors;

  /// `'md5'` | `'source'` | `'none'`
  final String matchReason;

  int get count => mirrors.length;
}

int _compareQualityDesc(PostSummary a, PostSummary b) {
  final areaA = a.width * a.height;
  final areaB = b.width * b.height;
  if (areaA != areaB) return areaB.compareTo(areaA);
  if (a.score != b.score) return b.score.compareTo(a.score);
  final byServer = a.serverId.compareTo(b.serverId);
  return byServer != 0 ? byServer : a.id.compareTo(b.id);
}

/// 按 MD5 或规范化 Source URL 折叠跨站重复帖，保留首次出现顺序，每组选取最高清镜像为主帖。
List<CollapsedAggregatedPost> collapseAggregatedDuplicates(
  List<PostSummary> posts,
) {
  if (posts.length <= 1) {
    return [
      for (final p in posts)
        CollapsedAggregatedPost(
          primary: p,
          mirrors: [p],
          matchReason: 'none',
        ),
    ];
  }

  final groups = <List<PostSummary>>[];
  final reasons = <String>[];
  final md5ToGroup = <String, int>{};
  final sourceToGroup = <String, int>{};

  for (final post in posts) {
    final md5 = extractPostMd5(post);
    final sourceKey = normalizeSourceKey(post.source);

    int? targetIndex;
    var reason = 'none';
    if (md5 != null && md5ToGroup.containsKey(md5)) {
      targetIndex = md5ToGroup[md5];
      reason = 'md5';
    } else if (sourceKey != null && sourceToGroup.containsKey(sourceKey)) {
      targetIndex = sourceToGroup[sourceKey];
      reason = 'source';
    }

    if (targetIndex == null) {
      final idx = groups.length;
      groups.add([post]);
      reasons.add('none');
      if (md5 != null) md5ToGroup[md5] = idx;
      if (sourceKey != null) sourceToGroup[sourceKey] = idx;
    } else {
      groups[targetIndex].add(post);
      if (reasons[targetIndex] == 'none' || reason == 'md5') {
        reasons[targetIndex] = reason;
      }
      if (md5 != null) md5ToGroup.putIfAbsent(md5, () => targetIndex!);
      if (sourceKey != null) {
        sourceToGroup.putIfAbsent(sourceKey, () => targetIndex!);
      }
    }
  }

  return [
    for (var i = 0; i < groups.length; i++)
      () {
        final mirrors = List<PostSummary>.from(groups[i])
          ..sort(_compareQualityDesc);
        return CollapsedAggregatedPost(
          primary: mirrors.first,
          mirrors: mirrors,
          matchReason: mirrors.length > 1 ? reasons[i] : 'none',
        );
      }(),
  ];
}

/// 在 MD5 / Source URL 折叠基础上，进一步利用本地缓存缩略图计算出的 64 位 dHash
/// 合并视觉高度相似的跨站镜像（零额外网络请求）。
List<CollapsedAggregatedPost> collapseAggregatedDuplicatesVisual(
  List<CollapsedAggregatedPost> groups,
  Map<String, int> dHashesByPostKey, {
  int maxDistance = 8,
}) {
  if (groups.length <= 1 || dHashesByPostKey.isEmpty) return groups;

  String keyOf(PostSummary p) => '${p.serverId}/${p.id}';

  final mergedMirrors = <List<PostSummary>>[];
  final mergedHashes = <int?>[];
  final mergedReasons = <String>[];

  for (final group in groups) {
    final hash = dHashesByPostKey[keyOf(group.primary)];
    int? targetIndex;
    if (hash != null) {
      for (var i = 0; i < mergedHashes.length; i++) {
        final existing = mergedHashes[i];
        if (existing != null &&
            areVisuallySimilar(hash, existing, maxDistance: maxDistance)) {
          targetIndex = i;
          break;
        }
      }
    }
    if (targetIndex == null) {
      mergedMirrors.add(List<PostSummary>.from(group.mirrors));
      mergedHashes.add(hash);
      mergedReasons.add(group.matchReason);
    } else {
      mergedMirrors[targetIndex].addAll(group.mirrors);
      if (mergedReasons[targetIndex] == 'none') {
        mergedReasons[targetIndex] = 'visual';
      }
    }
  }

  return [
    for (var i = 0; i < mergedMirrors.length; i++)
      () {
        final mirrors = mergedMirrors[i]..sort(_compareQualityDesc);
        return CollapsedAggregatedPost(
          primary: mirrors.first,
          mirrors: mirrors,
          matchReason: mirrors.length > 1 ? mergedReasons[i] : 'none',
        );
      }(),
  ];
}

typedef ServerRepositoryFactory = BooruRepository Function(BooruServer server);

/// 聚合搜索服务：并发查询多个站点，单站失败不影响其他站点。
class AggregatedSearchService {
  AggregatedSearchService({
    required BooruRegistry registry,
    required String? Function(BooruServer server) ratingFor,
    ServerRepositoryFactory? repositoryFactory,
    bool safeMode = false,
  })  : _safeMode = safeMode,
        _registry = registry,
        _ratingFor = ratingFor,
        _repositoryFactory = repositoryFactory;

  final bool _safeMode;
  final BooruRegistry _registry;

  bool canSearch(BooruServer server) =>
      !_safeMode ||
      !safeModeBlocksBrowsing(
        safeMode: _safeMode,
        capabilities: effectiveCapabilitiesFor(server, _registry),
      );
  final String? Function(BooruServer server) _ratingFor;
  final ServerRepositoryFactory? _repositoryFactory;

  Future<AggregatedSearchResult> search({
    required List<BooruServer> servers,
    required String query,
    int page = 1,
    int perServerLimit = 20,
  }) async {
    servers = servers.where(canSearch).toList(growable: false);
    if (servers.isEmpty) {
      return const AggregatedSearchResult(posts: [], statuses: []);
    }
    final limit = perServerLimit.clamp(1, 100);
    final statuses = List<AggregatedServerStatus?>.filled(servers.length, null);
    final collected = <PostSummary>[];
    await Future.wait(servers.asMap().entries.map((entry) async {
      final server = entry.value;
      BooruRepository? createdRepo;
      try {
        final repo = _repositoryFactory?.call(server) ??
            (createdRepo = _registry.createRepository(
              server.type,
              baseUrl: server.baseUrl,
              serverId: server.id,
              login: server.login,
              apiKey: server.apiKey,
              customSpec: server.customSpec,
              mirrorUrls: server.mirrorUrls,
            ));
        final result = await repo.searchPosts(BooruQuery(
          tags: adaptQueryForEngine(query.trim(), server.type),
          page: page,
          limit: limit,
          rating: _ratingFor(server),
        ));
        collected.addAll(result.posts);
        statuses[entry.key] = AggregatedServerStatus(
          serverId: server.id,
          serverName: server.name,
          ok: true,
          count: result.posts.length,
          hasMore: result.hasMore,
        );
      } catch (e) {
        statuses[entry.key] = AggregatedServerStatus(
          serverId: server.id,
          serverName: server.name,
          ok: false,
          count: 0,
          hasMore: false,
          error: e,
        );
      } finally {
        createdRepo?.dispose();
      }
    }));
    return AggregatedSearchResult(
      posts: mergeAggregatedPosts(collected),
      statuses: statuses.whereType<AggregatedServerStatus>().toList(),
    );
  }
}

final aggregatedSearchServiceProvider =
    Provider<AggregatedSearchService>((ref) {
  final registry = ref.watch(booruRegistryProvider);
  final settings = ref.watch(settingsProvider);
  return AggregatedSearchService(
    registry: registry,
    safeMode: settings.safeMode,
    ratingFor: (server) => effectiveRatingForServer(
      settings: settings,
      preferences: server.preferences,
    ),
  );
});
