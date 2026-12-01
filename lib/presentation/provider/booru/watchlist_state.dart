// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/query_dialect.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum WatchCheckStatus {
  idle,
  checking,
  ok,
  error,
  blockedSafeMode,
  serverMissing,
}

/// 纯函数差分结果：用于确定某条订阅的新作品增量与更新后锚点。
class WatchDiff {
  const WatchDiff({
    required this.newCount,
    required this.hasMoreUnread,
    required this.latestTopPostId,
    required this.latestAnchorIds,
    this.previewThumbUrl,
  });

  final int newCount;
  final bool hasMoreUnread;
  final String? latestTopPostId;
  final List<String> latestAnchorIds;
  final String? previewThumbUrl;
}

/// 纯函数计算订阅新帖数量，覆盖首检种锚、顶帖被删锚点兜底与数值 ID 兜底。
WatchDiff computeWatchDiff({
  required SavedSearch entry,
  required List<PostSummary> fetched,
}) {
  if (fetched.isEmpty) {
    return WatchDiff(
      newCount: 0,
      hasMoreUnread: false,
      latestTopPostId: entry.lastSeenTopPostId,
      latestAnchorIds: entry.anchorPostIds,
      previewThumbUrl: entry.previewThumbUrl,
    );
  }
  final topId = fetched.first.id;
  final topAnchors = fetched.take(5).map((p) => p.id).toList(growable: false);
  final thumb = fetched.first.thumbnailUrl.isNotEmpty
      ? fetched.first.thumbnailUrl
      : entry.previewThumbUrl;

  final prevTop = entry.lastSeenTopPostId?.trim() ?? '';
  final prevAnchors = <String>{
    if (prevTop.isNotEmpty) prevTop,
    ...entry.anchorPostIds,
  };

  // 首次检查：仅建立基线锚点，不把首页 20 条全误报成未读。
  if (prevAnchors.isEmpty) {
    return WatchDiff(
      newCount: 0,
      hasMoreUnread: false,
      latestTopPostId: topId,
      latestAnchorIds: topAnchors,
      previewThumbUrl: thumb,
    );
  }

  // 1) 精确命中上次顶部 ID 或任一锚点 ID（防止顶帖被删误报整页）
  for (var i = 0; i < fetched.length; i++) {
    if (prevAnchors.contains(fetched[i].id)) {
      return WatchDiff(
        newCount: i,
        hasMoreUnread: false,
        latestTopPostId: topId,
        latestAnchorIds: topAnchors,
        previewThumbUrl: thumb,
      );
    }
  }

  // 2) 未命中锚点时，若未指定特殊排序且 ID 为递增数字，用数值比较统计新帖
  if (!hasExplicitSortOrder(entry.query)) {
    final prevNum = int.tryParse(prevTop);
    if (prevNum != null) {
      var newer = 0;
      for (final p in fetched) {
        final curNum = int.tryParse(p.id);
        if (curNum != null && curNum > prevNum) {
          newer++;
        }
      }
      final lastNum = int.tryParse(fetched.last.id);
      return WatchDiff(
        newCount: newer,
        hasMoreUnread: lastNum != null && lastNum > prevNum,
        latestTopPostId: topId,
        latestAnchorIds: topAnchors,
        previewThumbUrl: thumb,
      );
    }
  }

  // 3) 整页都是新内容
  return WatchDiff(
    newCount: fetched.length,
    hasMoreUnread: true,
    latestTopPostId: topId,
    latestAnchorIds: topAnchors,
    previewThumbUrl: thumb,
  );
}

/// 纯函数提取订阅未读精选预览（严格过滤安全模式与黑名单，每条订阅最多保留 [limit] 条）。
List<PostSummary> filterUnreadDigestPosts({
  required List<PostSummary> fetched,
  required int newCount,
  bool safeMode = false,
  CompiledBlacklist? blacklist,
  int limit = 10,
}) {
  if (newCount <= 0 || fetched.isEmpty) return const [];
  final slice = fetched.take(newCount);
  final out = <PostSummary>[];
  for (final post in slice) {
    if (safeMode && post.rating.toLowerCase() != 's') continue;
    if (blacklist != null && isPostBlocked(post, blacklist)) continue;
    out.add(post);
    if (out.length >= limit) break;
  }
  return out;
}

class WatchlistCheckEntryState {
  const WatchlistCheckEntryState({
    this.status = WatchCheckStatus.idle,
    this.hasMoreUnread = false,
    this.latestTopPostId,
    this.latestAnchorIds = const [],
    this.unreadPreviewPosts = const [],
    this.error,
  });

  final WatchCheckStatus status;
  final bool hasMoreUnread;
  final String? latestTopPostId;
  final List<String> latestAnchorIds;
  final List<PostSummary> unreadPreviewPosts;
  final Object? error;
}

typedef WatchlistRepoFactory = BooruRepository Function(BooruServer server);

/// 供测试注入假仓库工厂；生产默认使用 [BooruRegistry.createRepository]。
final watchlistRepoFactoryProvider = Provider<WatchlistRepoFactory?>((ref) {
  return null;
});

final watchlistCheckProvider =
    NotifierProvider<WatchlistNotifier, Map<String, WatchlistCheckEntryState>>(
  WatchlistNotifier.new,
);

/// 所有已订阅查询的未读总数（用于首页侧栏与角标展示）。
final totalUnreadSubscriptionsProvider = Provider<int>((ref) {
  final saved = ref.watch(savedSearchRepoProvider).getSubscribed();
  var total = 0;
  for (final e in saved) {
    total += e.unreadCount;
  }
  return total;
});

class WatchlistNotifier
    extends Notifier<Map<String, WatchlistCheckEntryState>> {
  bool _checkingAll = false;

  bool get isCheckingAll => _checkingAll;

  @override
  Map<String, WatchlistCheckEntryState> build() => const {};

  /// 并发巡检全部（或指定）订阅项：每批最多 3 路并发，复用站点仓库并在结束后释放。
  Future<void> checkAll({List<SavedSearch>? targets}) async {
    if (_checkingAll) return;
    _checkingAll = true;
    final repo = ref.read(savedSearchRepoProvider);
    final items = targets ?? repo.getSubscribed();
    if (items.isEmpty) {
      _checkingAll = false;
      return;
    }

    final servers = ref.read(userServerRepoProvider).getAll();
    final serverById = {for (final s in servers) s.id: s};
    final activeServerId = ref.read(booruPageStateProvider).serverId;
    final settings = ref.read(settingsProvider);
    final registry = ref.read(booruRegistryProvider);
    final customFactory = ref.read(watchlistRepoFactoryProvider);

    final fallbackServer = (activeServerId != null
            ? serverById[activeServerId]
            : null) ??
        (settings.defaultServerId != null
            ? serverById[settings.defaultServerId]
            : null) ??
        servers.firstOrNull;

    final createdRepos = <String, BooruRepository>{};

    BooruRepository getRepo(BooruServer server) {
      return createdRepos.putIfAbsent(server.id, () {
        if (customFactory != null) return customFactory(server);
        return registry.createRepository(
          server.type,
          baseUrl: server.baseUrl,
          serverId: server.id,
          login: server.login,
          apiKey: server.apiKey,
          customSpec: server.customSpec,
          mirrorUrls: server.mirrorUrls,
        );
      });
    }

    state = {
      ...state,
      for (final item in items)
        item.id: const WatchlistCheckEntryState(
          status: WatchCheckStatus.checking,
        ),
    };

    try {
      await CloudflareChallengeBus.runSuppressed(() async {
        for (final (start, end) in concurrencyBatches(items.length, 3)) {
          await Future.wait([
            for (var i = start; i < end; i++)
              _checkOne(
                entry: items[i],
                repo: repo,
                server: items[i].appliesToAnySite
                    ? fallbackServer
                    : serverById[items[i].serverId],
                settings: settings,
                registry: registry,
                getRepo: getRepo,
              ),
          ]);
        }
      });
    } finally {
      for (final r in createdRepos.values) {
        r.dispose();
      }
      _checkingAll = false;
      ref.invalidate(savedSearchRepoProvider);
    }
  }

  Future<void> _checkOne({
    required SavedSearch entry,
    required SavedSearchRepo repo,
    required BooruServer? server,
    required AppSettings settings,
    required BooruRegistry registry,
    required BooruRepository Function(BooruServer server) getRepo,
  }) async {
    if (server == null) {
      state = {
        ...state,
        entry.id: const WatchlistCheckEntryState(
          status: WatchCheckStatus.serverMissing,
        ),
      };
      return;
    }

    final caps = effectiveCapabilitiesFor(server, registry);
    if (safeModeBlocksBrowsing(safeMode: settings.safeMode, capabilities: caps)) {
      state = {
        ...state,
        entry.id: const WatchlistCheckEntryState(
          status: WatchCheckStatus.blockedSafeMode,
        ),
      };
      return;
    }

    try {
      final booruRepo = getRepo(server);
      final rating = effectiveRatingForServer(
        settings: settings,
        preferences: server.preferences,
        chosen: entry.rating,
      );
      final page = await booruRepo.searchPosts(
        BooruQuery(
          tags: adaptQueryForEngine(entry.query, server.type),
          page: 1,
          limit: 20,
          rating: rating,
        ),
      );
      final diff = computeWatchDiff(entry: entry, fetched: page.posts);
      final blacklist = () {
        try {
          return ref.read(compiledBlacklistProvider);
        } catch (_) {
          return null;
        }
      }();
      final previewPosts = filterUnreadDigestPosts(
        fetched: page.posts,
        newCount: diff.newCount,
        safeMode: settings.safeMode,
        blacklist: blacklist,
      );
      final isFirstSeed = (entry.lastSeenTopPostId?.isEmpty ?? true) &&
          entry.anchorPostIds.isEmpty;
      await repo.updateWatchCheck(
        entry.id,
        unreadCount: diff.newCount,
        // 首次建锚直接写入顶部 ID；非首次保持旧锚点直到用户点开/标已读，
        // 让未读角标在多次刷新间稳定保留。
        lastSeenTopPostId: isFirstSeed ? diff.latestTopPostId : null,
        anchorPostIds: isFirstSeed ? diff.latestAnchorIds : null,
        previewThumbUrl: diff.previewThumbUrl,
      );
      state = {
        ...state,
        entry.id: WatchlistCheckEntryState(
          status: WatchCheckStatus.ok,
          hasMoreUnread: diff.hasMoreUnread,
          latestTopPostId: diff.latestTopPostId,
          latestAnchorIds: diff.latestAnchorIds,
          unreadPreviewPosts: previewPosts,
        ),
      };
    } catch (e) {
      state = {
        ...state,
        entry.id: WatchlistCheckEntryState(
          status: WatchCheckStatus.error,
          error: e,
        ),
      };
    }
  }
}
