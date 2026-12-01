// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/feed_cache/feed_cache_repo.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// copyWith 的哨兵值：区分「调用方没传这个参数」（保留原值）和
/// 「调用方显式传了 null」（清空）。没有哨兵时 `error ?? this.error`
/// 会让 `error: null` 静默失效，导致一次失败后错误文案永久残留。
const Object _unset = Object();

/// BooruPageNotifier.search 在没有选中站点时写入 state 的哨兵错误。
/// UI 层（_friendlyError）据此映射为本地化文案，避免把裸异常串直接
/// 展示给用户，也避免在状态层硬编码语言。
const String kNoServerSelected = 'noServerSelected';

class BooruPageState {
  const BooruPageState({
    this.posts = const [],
    this.isLoading = false,
    this.error,
    this.currentPage = 1,
    this.hasMore = true,
    this.nextCursor,
    this.serverId,
    this.repositoryGeneration = 0,
    this.pagingFailed = false,
    this.fromCache = false,
  });

  final List<PostSummary> posts;
  final bool isLoading;

  /// 首屏 / 搜索请求的错误。为 null 表示当前结果有效。
  final String? error;
  final int currentPage;
  final bool hasMore;

  /// 下一页游标（仅支持游标的引擎会返回）。
  final String? nextCursor;
  final String? serverId;

  /// 活动仓库实例代数：每次 [BooruPageNotifier.switchServer] 替换底层仓库时递增，
  /// 使即使 `serverId` 不变（例如编辑同站 URL/凭据/镜像后重建仓库），依赖它的 Provider 也会立即刷新。
  final int repositoryGeneration;

  /// 翻页失败标记。与 [error] 分开：翻页失败时已有内容可看，
  /// 不能用首屏错误态盖掉列表，只能在列表末尾给出「重试」。
  final bool pagingFailed;

  /// 当前列表来自离线快照（网络失败时的兜底），而不是刚拿到的在线结果。
  ///
  /// UI 据此显示明确的「离线缓存」条，避免用户把旧列表当成实时内容；
  /// 一旦下一次请求成功，这个标记会被清掉。
  final bool fromCache;

  BooruPageState copyWith({
    List<PostSummary>? posts,
    bool? isLoading,
    Object? error = _unset,
    int? currentPage,
    bool? hasMore,
    Object? nextCursor = _unset,
    Object? serverId = _unset,
    int? repositoryGeneration,
    bool? pagingFailed,
    bool? fromCache,
  }) {
    return BooruPageState(
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      error: identical(error, _unset) ? this.error : error as String?,
      currentPage: currentPage ?? this.currentPage,
      hasMore: hasMore ?? this.hasMore,
      nextCursor: identical(nextCursor, _unset)
          ? this.nextCursor
          : nextCursor as String?,
      serverId:
          identical(serverId, _unset) ? this.serverId : serverId as String?,
      repositoryGeneration: repositoryGeneration ?? this.repositoryGeneration,
      pagingFailed: pagingFailed ?? this.pagingFailed,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

class BooruPageNotifier extends StateNotifier<BooruPageState> {
  BooruPageNotifier() : super(const BooruPageState());

  BooruRepository? _repo;
  String _currentQuery = '';
  String? _currentRating;
  ServerPreferences _activePreferences = const ServerPreferences();
  int _requestSeq = 0;
  CancelToken? _activeCancelToken;

  CancelToken _nextCancelToken() {
    final prev = _activeCancelToken;
    if (prev != null && !prev.isCancelled) {
      prev.cancel('superseded');
    }
    final next = CancelToken();
    _activeCancelToken = next;
    return next;
  }

  @override
  void dispose() {
    final active = _activeCancelToken;
    if (active != null && !active.isCancelled) {
      active.cancel('disposed');
    }
    _activeCancelToken = null;
    super.dispose();
  }

  BooruRepository? get repository => _repo;
  String get currentQuery => _currentQuery;
  String? get currentRating => _currentRating;

  final FeedCacheRepo _feedCache = FeedCacheRepo();

  /// 快照身份：站点 + 查询 + 评级。三项任一变化都是另一份列表。
  String get _cacheKey =>
      '${_repo?.serverId ?? ''}|$_currentQuery|${_currentRating ?? ''}';

  Future<void> _saveFeedCache(List<PostSummary> posts) async {
    try {
      await _feedCache.save(_cacheKey, posts);
    } catch (_) {
      // 离线快照是尽力而为的缓存：写盘失败绝不能掉进网络请求 catch 块，
      // 否则会把刚拉取成功的在线结果覆盖成错误态或旧缓存。
    }
  }

  CachedFeed? _loadFeedCache() => _feedCache.load(_cacheKey);

  /// 切换站点。[rating] 由调用方给出「本次浏览应当使用的评级」
  /// （安全模式下就是安全档），传 null 表示沿用当前评级。
  Future<void> switchServer(
    BooruRepository repo, {
    String? rating,
    ServerPreferences preferences = const ServerPreferences(),
  }) async {
    _repo = repo;
    _activePreferences = preferences;
    if (rating != null) _currentRating = rating;
    final seq = ++_requestSeq;
    final token = _nextCancelToken();
    // 清空旧站点内容并进入加载态，让切换立即有反馈；
    // serverId 变化会驱动 UI 滚动回顶
    state = state.copyWith(
      posts: const [],
      isLoading: true,
      error: null,
      currentPage: 1,
      nextCursor: null,
      serverId: repo.serverId,
      repositoryGeneration: state.repositoryGeneration + 1,
      pagingFailed: false,
      fromCache: false,
    );
    try {
      final result = await repo.searchPosts(BooruQuery(
        tags: _activePreferences.mergeImplicitTags(_currentQuery),
        page: 1,
        limit: _activePreferences.pageLimit ?? 20,
        rating: _currentRating,
        cancelToken: token,
      ));
      if (seq != _requestSeq || !mounted) return;
      state = state.copyWith(
        posts: result.posts,
        isLoading: false,
        error: null,
        hasMore: result.hasMore,
        nextCursor: result.nextCursor,
        currentPage: 1,
        fromCache: false,
      );
      await _saveFeedCache(result.posts);
    } catch (e) {
      if (seq != _requestSeq || !mounted) return;
      if (e is DioException && e.type == DioExceptionType.cancel) return;
      final cached = _loadFeedCache();
      if (cached != null) {
        state = state.copyWith(
          posts: cached.posts,
          isLoading: false,
          error: null,
          hasMore: false,
          nextCursor: null,
          currentPage: 1,
          pagingFailed: false,
          fromCache: true,
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          error: e.toString(),
          pagingFailed: false,
          fromCache: false,
        );
      }
    }
  }

  Future<void> search(
    String query, {
    String? rating,
    ServerPreferences? preferences,
  }) async {
    if (_repo == null) {
      state = state.copyWith(
        isLoading: false,
        error: kNoServerSelected,
        pagingFailed: false,
      );
      return;
    }
    if (preferences != null) _activePreferences = preferences;
    _currentQuery = query;
    _currentRating = rating;
    final seq = ++_requestSeq;
    final token = _nextCancelToken();
    state = state.copyWith(
      posts: const [],
      isLoading: true,
      error: null,
      currentPage: 1,
      nextCursor: null,
      pagingFailed: false,
      fromCache: false,
    );
    try {
      final result = await _repo!.searchPosts(BooruQuery(
        tags: _activePreferences.mergeImplicitTags(query),
        page: 1,
        limit: _activePreferences.pageLimit ?? 20,
        rating: rating,
        cancelToken: token,
      ));
      if (seq != _requestSeq || !mounted) return;
      state = state.copyWith(
        posts: result.posts,
        isLoading: false,
        // 显式传 null：成功时必须清掉上一次的错误，否则空结果会被
        // 渲染成过期错误页。
        error: null,
        hasMore: result.hasMore,
        nextCursor: result.nextCursor,
        currentPage: 1,
        fromCache: false,
      );
      await _saveFeedCache(result.posts);
    } catch (e) {
      if (seq != _requestSeq || !mounted) return;
      if (e is DioException && e.type == DioExceptionType.cancel) return;
      final cached = _loadFeedCache();
      if (cached != null) {
        state = state.copyWith(
          posts: cached.posts,
          isLoading: false,
          error: null,
          hasMore: false,
          nextCursor: null,
          currentPage: 1,
          pagingFailed: false,
          fromCache: true,
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          error: e.toString(),
          pagingFailed: false,
          fromCache: false,
        );
      }
    }
  }

  Future<void> refresh() {
    return search(_currentQuery, rating: _currentRating);
  }

  Future<void> loadMore() async {
    if (_repo == null || state.isLoading || !state.hasMore) return;
    // 上一次翻页失败后不再自动重试：滚动事件会持续触发 loadMore，
    // 无节制地打一个已经失败的站点。改为等用户显式点「重试」。
    if (state.pagingFailed) return;
    final seq = ++_requestSeq;
    final token = _nextCancelToken();
    final nextPage = state.currentPage + 1;
    final cursor = state.nextCursor;
    state = state.copyWith(isLoading: true);
    try {
      final result = await _repo!.searchPosts(BooruQuery(
        tags: _activePreferences.mergeImplicitTags(_currentQuery),
        page: nextPage,
        limit: _activePreferences.pageLimit ?? 20,
        rating: _currentRating,
        cursor: cursor,
        cancelToken: token,
      ));
      if (seq != _requestSeq || !mounted) return;
      // 追加前按 postKeyOf 去重：offset 型分页（danbooru/gelbooru 系/moebooru）
      // 在翻页期间有新投稿时，同一帖会同时出现在两页，于是同一路由里出现
      // 两个相同 Hero tag —— 打开详情或长按预览会直接抛
      // "multiple heroes that share the same tag"。
      final seen = state.posts.map(postKeyOf).toSet();
      final appended = <PostSummary>[];
      for (final post in result.posts) {
        if (seen.add(postKeyOf(post))) appended.add(post);
      }
      // 熔断：这一页有内容、但去重后没有一条是新的（引擎 offset/pid 退化
      // 成「永远返回同一页」）时，继续翻页就是无限爬页。此前页码照常前进、
      // hasMore 照常为真，坏掉的引擎会被一直打下去。
      final stalled = result.posts.isNotEmpty && appended.isEmpty;
      final combined = [...state.posts, ...appended];
      state = state.copyWith(
        posts: combined,
        isLoading: false,
        hasMore: result.hasMore && !stalled,
        nextCursor: result.nextCursor,
        currentPage: nextPage,
        pagingFailed: false,
        fromCache: false,
      );
      await _saveFeedCache(combined);
    } catch (e) {
      if (seq != _requestSeq || !mounted) return;
      if (e is DioException && e.type == DioExceptionType.cancel) return;
      // 已有内容保留，只标记翻页失败；currentPage 不前进，
      // 用户点重试时仍拉同一页。
      state = state.copyWith(isLoading: false, pagingFailed: true);
    }
  }

  /// 翻页失败后的手动重试：清标记后重拉当前页。
  Future<void> retryLoadMore() async {
    if (_repo == null || state.isLoading) return;
    state = state.copyWith(pagingFailed: false);
    await loadMore();
  }
}

final booruPageStateProvider =
    StateNotifierProvider<BooruPageNotifier, BooruPageState>((ref) {
  return BooruPageNotifier();
});
