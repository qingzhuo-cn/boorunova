// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/download_progress.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/glass.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/media/comic_strip_reader.dart';
import 'package:boorunova/presentation/widgets/media/manga_spread_reader.dart';
import 'package:boorunova/presentation/widgets/media/post_notes_overlay.dart';
import 'package:boorunova/presentation/widgets/media/resolved_image.dart';
import 'package:boorunova/presentation/widgets/media/resolved_video.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:boorunova/presentation/widgets/media/viewer_filmstrip.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

class PostViewer extends ConsumerStatefulWidget {
  const PostViewer({
    super.key,
    required this.posts,
    required this.initialIndex,
    this.followHomeFeed = false,
    this.poolId,
    this.poolName,
    this.poolServerId,
    this.initialReadingMode,
  });

  final List<PostSummary> posts;
  final int initialIndex;

  /// 为 true 时订阅首页列表状态，翻到末尾附近自动续拉下一页（无限画廊）。
  final bool followHomeFeed;

  /// 从图集进入时传入，翻页时自动防抖保存阅读进度。
  final String? poolId;
  final String? poolName;
  final String? poolServerId;
  final String? initialReadingMode;

  @override
  ConsumerState<PostViewer> createState() => _PostViewerState();
}

class _PostViewerState extends ConsumerState<PostViewer>
    with TickerProviderStateMixin {
  late PageController _pageController;
  late int _currentIndex;
  bool _saving = false;

  /// 界面（顶栏/信息层）是否可见：点按隐藏后看图更沉浸。
  bool _chromeVisible = true;
  bool _infoVisible = false;
  bool _notesVisible = false;
  final Map<String, List<PostNote>> _notesCache = {};
  final Set<String> _notesLoading = {};
  bool _slideshowPlaying = false;
  Timer? _slideshowTimer;
  Timer? _poolProgressTimer;
  late String _readingMode;
  int _lastWheelPageMs = 0;

  /// 本次会话内已解析的真实下载地址（键为 postKeyOf），供进度图标查询。
  ///
  /// 视频站/paheal 的媒体地址要异步解析，与 downloadUrlOf 的同步结果不同，
  /// 不缓存的话进度图标永远对不上进度记录（恒为不确定态）。
  final Map<String, String> _resolvedDownloadUrls = {};
  final Map<String, int> _imageAttempts = {};

  /// 已发起预加载的预览图 URL。同一张图来回翻页时不重复发请求；
  /// 真正的内存/磁盘缓存仍由 ExtendedImage 的 ImageProvider 负责。
  final Set<String> _preloadedUrls = {};
  int _preloadGeneration = 0;

  /// 手势动作的无障碍播报文本（liveRegion 的 label）。
  ///
  /// 双击缩放 / 长按收藏都不会改变任何可见控件的状态，读屏用户对这类手势
  /// 完全无感。把动作结果写进一个 liveRegion，label 变化时由系统朗读。
  String _gestureFeedback = '';

  // 跟手下滑 dismiss 状态
  final _dragOffset = ValueNotifier<double>(0);

  // 每页独立的缩放控制器，避免 PageView 翻页过渡期间相邻页共享同一缩放矩阵。
  final Map<int, TransformationController> _zoomControllers = {};
  Offset? _doubleTapLocalPosition;
  bool _zoomed = false;

  /// 放大超过阈值后当前页切原图解码；未放大时按视口宽度解码，避免
  /// 6000×5000 原图一打开就吃掉上百 MB。
  bool _highRes = false;
  double _zoomDecodeTier = 1.0;

  /// 路由/Hero 飞行是否结束。飞行期间只显示已解码的缩略图，结束后才切
  /// sample/original，避免大图解码和 Hero 动画抢同一帧。
  bool _heroSettled = false;
  Animation<double>? _routeAnimation;
  void Function(AnimationStatus)? _routeStatusListener;

  TransformationController _zoomControllerFor(int index) {
    return _zoomControllers.putIfAbsent(index, () {
      final controller = TransformationController();
      controller.addListener(_onZoomChanged);
      return controller;
    });
  }

  TransformationController get _activeZoomController =>
      _zoomControllerFor(_currentIndex);

  void _pruneZoomControllers(int current) {
    final stale = _zoomControllers.keys
        .where((idx) => (idx - current).abs() > 2)
        .toList();
    for (final idx in stale) {
      final controller = _zoomControllers.remove(idx);
      controller?.removeListener(_onZoomChanged);
      controller?.dispose();
    }
  }

  /// 是否处于放大状态。
  ///
  /// 必须以**变换矩阵**为准：双指捏合不会经过 [_zoomed] 这个双击标记，
  /// 只看标记会把"用户捏合放大"当成未放大。也不能拿 `Matrix4.identity()`
  /// 做 == 比较——Matrix4 没有值相等语义，比出来恒为 false。
  bool get _isZoomed {
    final storage = _activeZoomController.value.storage;
    // 2D 仿射的 x/y 缩放项
    return (storage[0] - 1).abs() > 0.01 || (storage[5] - 1).abs() > 0.01;
  }

  late final AnimationController _springController;
  Animation<double>? _springAnim;
  VoidCallback? _springListener;

  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnim;
  VoidCallback? _zoomAnimListener;

  static const _dismissThreshold = 140.0; // 超过此位移松手即关闭
  final Set<String> _checkedStreamingKeys = <String>{};

  Future<void> _enforceStreamingPlayQuota(PostSummary post) async {
    final server = ref.read(userServerRepoProvider).getById(post.serverId);
    if (server?.type != BooruType.kvs) return;
    final key = postKeyOf(post);
    if (_checkedStreamingKeys.contains(key)) return;
    _checkedStreamingKeys.add(key);
    final allowed = await EntitlementGate.checkStreamingSitePlay(context);
    if (!allowed && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  List<PostSummary> _activePosts({required bool watch}) {
    if (!widget.followHomeFeed || widget.posts.isEmpty) return widget.posts;
    final pageState = watch
        ? ref.watch(booruPageStateProvider)
        : ref.read(booruPageStateProvider);
    final blocked = watch
        ? ref.watch(tagsBlockerStateProvider)
        : ref.read(tagsBlockerStateProvider);
    final initialServerId = widget.posts.first.serverId;
    if (pageState.serverId != initialServerId || pageState.posts.isEmpty) {
      return widget.posts;
    }
    final filtered = filterBlockedPosts(pageState.posts, blocked);
    if (filtered.length < widget.posts.length) return widget.posts;
    return filtered;
  }

  void _maybeLoadMoreForGallery(int index, int length) {
    if (!widget.followHomeFeed) return;
    if (index >= length - 3) {
      unawaited(ref.read(booruPageStateProvider.notifier).loadMore());
    }
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.black,
    ));
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _currentIndex = widget.initialIndex;
    _readingMode = widget.initialReadingMode ??
        ref.read(settingsProvider).viewerReadingMode;
    _pageController = PageController(initialPage: _currentIndex);
    // 初始化当前页缩放控制器
    _zoomControllerFor(_currentIndex);
    _trackHistory(widget.posts[_currentIndex]);
    // 首帧后再预取相邻页：建树阶段调用 precacheImage 会拿不到已挂载的
    // MediaQuery/Localizations，且会拖慢首帧。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final posts = _activePosts(watch: false);
      unawaited(_preloadAround(_currentIndex));
      _maybeLoadMoreForGallery(_currentIndex, posts.length);
      unawaited(_enforceStreamingPlayQuota(posts[_currentIndex]));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeAnimation != null) return;
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null) {
      _heroSettled = true;
      return;
    }
    _routeAnimation = animation;
    void listener(AnimationStatus status) {
      if (status != AnimationStatus.completed || !mounted) return;
      final routeAnimation = _routeAnimation;
      if (routeAnimation != null) routeAnimation.removeStatusListener(listener);
      setState(() => _heroSettled = true);
    }

    _routeStatusListener = listener;
    animation.addStatusListener(listener);
    if (animation.status == AnimationStatus.completed) {
      // 例如路由动画已在挂载前完成（减少动画/热重载）：下一帧直接落定。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_heroSettled) setState(() => _heroSettled = true);
      });
    }
  }

  void _stepZoom(double factor) {
    final controller = _activeZoomController;
    final currentScale = controller.value.getMaxScaleOnAxis();
    final nextScale = (currentScale * factor).clamp(1.0, 5.0);
    if ((nextScale - 1.0).abs() < 0.05) {
      _resetZoom();
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final cx = size.width / 2;
    final cy = size.height / 2;
    final m = Matrix4.identity()
      ..translate(cx, cy)
      ..scale(nextScale)
      ..translate(-cx, -cy);
    controller.value = m;
  }

  void _onZoomChanged() {
    if (!mounted) return;
    final scale = _activeZoomController.value.getMaxScaleOnAxis();
    final zoomed = _isZoomed;
    final highRes = shouldLoadViewerOriginal(scale);
    final tier = viewerZoomDecodeTier(scale);
    if (zoomed != _zoomed || highRes != _highRes || tier != _zoomDecodeTier) {
      setState(() {
        _zoomed = zoomed;
        _highRes = highRes;
        _zoomDecodeTier = tier;
      });
    }
  }

  /// 更新 liveRegion 文本。相同文本不重复触发——liveRegion 只在 label
  /// 变化时朗读，而双击/长按的结果文案天然在两种状态间交替。
  void _announce(String message) {
    if (!mounted || _gestureFeedback == message) return;
    setState(() => _gestureFeedback = message);
  }

  @override
  void dispose() {
    ++_preloadGeneration;
    _slideshowTimer?.cancel();
    _poolProgressTimer?.cancel();
    final routeAnimation = _routeAnimation;
    final routeListener = _routeStatusListener;
    if (routeAnimation != null && routeListener != null) {
      routeAnimation.removeStatusListener(routeListener);
    }
    if (_zoomAnim != null && _zoomAnimListener != null) {
      _zoomAnim!.removeListener(_zoomAnimListener!);
    }
    _zoomAnimController.dispose();
    for (final controller in _zoomControllers.values) {
      controller.removeListener(_onZoomChanged);
      controller.dispose();
    }
    _zoomControllers.clear();
    _springController.dispose();
    _dragOffset.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ));
    _pageController.dispose();
    super.dispose();
  }

  void _schedulePoolProgressSave(PostSummary post, int index) {
    final poolId = widget.poolId;
    if (poolId == null || poolId.isEmpty) return;
    _poolProgressTimer?.cancel();
    _poolProgressTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      try {
        ref.read(poolProgressRepoProvider).save(PoolProgress(
              poolId: poolId,
              serverId: widget.poolServerId ?? post.serverId,
              postId: post.id,
              index: index,
              updatedAt: DateTime.now(),
            ));
      } catch (_) {}
    });
  }

  void _onActiveIndexChanged(int index, List<PostSummary> posts) {
    if (index < 0 || index >= posts.length) return;
    if (_currentIndex != index) {
      setState(() => _currentIndex = index);
    }
    _resetZoom();
    _pruneZoomControllers(index);
    _trackHistory(posts[index]);
    _schedulePoolProgressSave(posts[index], index);
    unawaited(_enforceStreamingPlayQuota(posts[index]));
    unawaited(_preloadAround(index));
    _maybeLoadMoreForGallery(index, posts.length);
  }

  void _jumpToIndex(int index, List<PostSummary> posts) {
    if (index < 0 || index >= posts.length) return;
    if (_readingMode == 'pager' && _pageController.hasClients) {
      _pageController.jumpToPage(index);
    } else {
      _onActiveIndexChanged(index, posts);
    }
  }

  void _cycleSlideshowInterval() {
    const presets = <int>[2, 3, 5, 10];
    final current = ref.read(settingsProvider).slideshowInterval;
    final idx = presets.indexOf(current);
    final next = presets[(idx + 1) % presets.length];
    unawaited(ref.read(settingsProvider.notifier).setSlideshowInterval(next));
    if (_slideshowPlaying) {
      _slideshowTimer?.cancel();
      _slideshowTimer = Timer.periodic(
        Duration(seconds: next),
        (_) => _advanceSlideshow(),
      );
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (ctrl || _isZoomed) {
      final controller = _activeZoomController;
      final currentScale = controller.value.getMaxScaleOnAxis();
      final factor = dy < 0 ? 1.15 : (1 / 1.15);
      final targetScale = (currentScale * factor).clamp(1.0, 5.0);
      if ((targetScale - currentScale).abs() < 0.001) return;
      if (targetScale <= 1.01) {
        controller.value = Matrix4.identity();
        return;
      }
      final ratio = targetScale / currentScale;
      final focal = event.localPosition;
      final next = controller.value.clone();
      next.leftTranslate(focal.dx * (1 - ratio), focal.dy * (1 - ratio));
      next.scale(ratio, ratio);
      controller.value = next;
      return;
    }
    if (_readingMode != 'webtoonStrip') {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastWheelPageMs < 180) return;
      _lastWheelPageMs = now;
      _stepPage(dy > 0 ? 1 : -1);
    }
  }

  void _toggleSlideshow() {
    if (_slideshowPlaying) {
      _slideshowTimer?.cancel();
      setState(() => _slideshowPlaying = false);
    } else {
      final interval = ref.read(settingsProvider).slideshowInterval;
      _slideshowTimer = Timer.periodic(
        Duration(seconds: interval),
        (_) => _advanceSlideshow(),
      );
      setState(() => _slideshowPlaying = true);
    }
  }

  /// 幻灯片前进一张；到末尾后回到第一张并继续播放（循环），兼容全部 4 种阅读模式。
  void _advanceSlideshow() {
    final posts = _activePosts(watch: false);
    if (!mounted || posts.length <= 1) return;
    final next = slideshowNextIndex(_currentIndex, posts.length);
    if (_readingMode != 'pager') {
      _onActiveIndexChanged(next, posts);
      return;
    }
    if (!_pageController.hasClients) return;
    if (next == 0 && _currentIndex != 0) {
      _pageController.jumpToPage(0);
    } else {
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    }
  }

  void _stepPage(int delta) {
    final posts = _activePosts(watch: false);
    if (posts.length <= 1) return;
    if (_readingMode == 'webtoonStrip') {
      final target = (_currentIndex + delta).clamp(0, posts.length - 1);
      if (target != _currentIndex) _onActiveIndexChanged(target, posts);
      return;
    }
    if (_readingMode == 'mangaLtr' || _readingMode == 'mangaRtl') {
      final spreads = buildMangaSpreads(
        posts,
        firstPageSolo: ref.read(settingsProvider).mangaFirstPageSolo,
      );
      if (spreads.length <= 1) return;
      final curSpread = spreadIndexForPost(spreads, _currentIndex);
      final nextSpread = (curSpread + delta).clamp(0, spreads.length - 1);
      if (nextSpread != curSpread) {
        _onActiveIndexChanged(spreads[nextSpread].firstIndex, posts);
      }
      return;
    }
    if (!_pageController.hasClients) return;
    final target = (_currentIndex + delta).clamp(0, posts.length - 1);
    if (target == _currentIndex) return;
    final reduce = ref.read(settingsProvider).reduceAnimations;
    if (reduce) {
      _pageController.jumpToPage(target);
    } else {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 当前页前后各预取 N 张（N 来自设置，0 表示关闭）。
  ///
  /// 预取地址必须与 itemBuilder 显示地址完全一致：同一张图才会命中同一份
  /// 缓存；视频帖不预取（播放地址需要异步解析，提前拉只会浪费流量）。
  Future<void> _preloadAround(int index) async {
    final generation = ++_preloadGeneration;
    if (!mounted) return;
    final posts = _activePosts(watch: false);
    final settings = ref.read(settingsProvider);
    final count = settings.viewerPreloadCount;
    if (count <= 0) return;
    final servers = ref.read(userServerRepoProvider);
    final configRevision = ref.read(serverConfigRevisionProvider).value ?? 0;
    final decodeWidth = imageDecodeWidth(
      logicalWidth: MediaQuery.sizeOf(context).width,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    for (final i in viewerPreloadIndices(index, posts.length, count: count)) {
      final post = posts[i];
      if (isVideoPost(post)) continue;
      var url = previewUrlOf(
        post,
        preferOriginal: previewQualityFor(
              settings,
              servers.preferencesOf(post.serverId),
            ) ==
            'original',
      );
      final repository = ref.read(mediaRepositoryProvider(post.serverId));
      if (post.originalUrl.isEmpty &&
          post.sampleUrl.isEmpty &&
          (post.postUrl?.isNotEmpty ?? false)) {
        url = await resolveImageMedia(
              post,
              repository,
              configRevision: configRevision,
            ) ??
            '';
      }
      if (!mounted || generation != _preloadGeneration) return;
      if (url.isEmpty) continue;
      final cacheKey = '$url@$decodeWidth';
      if (!_preloadedUrls.add(cacheKey)) continue;
      unawaited(
        precacheImage(
          ExtendedResizeImage.resizeIfNeeded(
            provider: ExtendedNetworkImageProvider(
              url,
              cache: true,
              headers: mediaRequestHeaders(post, repository, url),
            ),
            cacheWidth: decodeWidth,
          ),
          context,
          onError: (_, __) {},
        ),
      );
    }
  }

  void _trackHistory(PostSummary post) {
    if (ref.read(settingsProvider).incognitoMode) return;
    ref.read(userHistoryRepoProvider).add(post);
  }

  void _retryImage(PostSummary post) {
    setState(() {
      final key = postKeyOf(post);
      _imageAttempts[key] = (_imageAttempts[key] ?? 0) + 1;
    });
  }

  Widget _directImageError(PostSummary post) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image, color: Colors.white54, size: 48),
            const SizedBox(height: 12),
            Text(
              T.actionFailed,
              style: const TextStyle(color: Colors.white70),
            ),
            TextButton.icon(
              onPressed: () => _retryImage(post),
              icon: const Icon(Icons.refresh, color: Colors.white70),
              label: Text(
                T.retry,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final posts = _activePosts(watch: true);
    final safeIndex = _currentIndex.clamp(0, posts.length - 1);
    final post = posts[safeIndex];
    final favRepo = ref.watch(userFavoritesRepoProvider);
    final isFav = favRepo.isFavorite(post.id, serverId: post.serverId);
    final isVideo = isVideoPost(post);
    // 翻页方向：true=横向翻页（纵轴留给下滑关闭），false=纵向翻页（横轴留给侧滑关闭）
    final horizontalPages = ref.watch(
      settingsProvider.select((s) => s.viewerSwipeMode),
    );
    final zoomed = _isZoomed;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _stepPage(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _stepPage(1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            _toggleFavorite(post),
        const SingleActivator(LogicalKeyboardKey.keyD): () {
          if (!_saving) unawaited(_download(post));
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (!_saving) unawaited(_download(post));
        },
        const SingleActivator(LogicalKeyboardKey.keyC, control: true): () {
          final url = permalinkOf(post);
          if (url.isNotEmpty) {
            Clipboard.setData(ClipboardData(text: url));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(T.copiedLink)),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.equal): () => _stepZoom(1.25),
        const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
            _stepZoom(1.25),
        const SingleActivator(LogicalKeyboardKey.minus): () => _stepZoom(0.8),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
            _stepZoom(0.8),
        const SingleActivator(LogicalKeyboardKey.keyI): () =>
            setState(() => _infoVisible = !_infoVisible),
        const SingleActivator(LogicalKeyboardKey.keyN): () {
          if (!isVideo &&
              ref.read(mediaRepositoryProvider(post.serverId))
                  is PostNotesRepository) {
            unawaited(_toggleNotes(post));
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyH): () => setState(() {
              _chromeVisible = !_chromeVisible;
              if (!_chromeVisible) _infoVisible = false;
            }),
        const SingleActivator(LogicalKeyboardKey.digit0): _resetZoom,
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (posts.length > 1 && !isVideo) _toggleSlideshow();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ValueListenableBuilder<double>(
          valueListenable: _dragOffset,
          builder: (context, offset, child) {
            final fade = 1.0 - (offset.abs() / 400).clamp(0.0, 1.0);
            return Opacity(opacity: fade, child: child);
          },
          child: IgnorePointer(
            ignoring: !_chromeVisible,
            child: AnimatedOpacity(
              opacity: _chromeVisible ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: GlassContainer(
                borderRadius: BorderRadius.zero,
                tint: Colors.black,
                child: AppBar(
                  backgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  title: Text(
                    '${safeIndex + 1} / ${posts.length}',
                    style: const TextStyle(fontSize: 14),
                  ),
                  actions: [
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      tooltip: T.moreActions,
                      onSelected: (action) {
                        switch (action) {
                          case 'slideshow':
                            _toggleSlideshow();
                          case 'readingMode':
                            unawaited(_pickReadingMode());
                          case 'compare':
                            final nextIdx = (safeIndex + 1) % posts.length;
                            unawaited(context.push('/post/compare', extra: {
                              'posts': posts,
                              'initialLeftIndex': safeIndex,
                              'initialRightIndex': nextIdx,
                            }));
                          case 'collection':
                            unawaited(showCollectionPickerSheet(
                              context,
                              ref,
                              posts: [post.toPost()],
                            ));
                          case 'notes':
                            unawaited(_toggleNotes(post));
                          case 'share':
                            _share(post);
                          case 'shareImage':
                            unawaited(sharePostImageFile(
                              context,
                              post,
                              ref.read(mediaRepositoryProvider(post.serverId)),
                            ));
                          case 'reverseSearch':
                            unawaited(showReverseImageSearchSheet(context, post));
                          case 'wallpaper':
                            unawaited(context.push('/wallpaper', extra: post));
                          case 'fit':
                            _toggleFit();
                          case 'info':
                            setState(() => _infoVisible = !_infoVisible);
                          case 'details':
                            _showDetails(context, post);
                        }
                      },
                      itemBuilder: (context) {
                        final canNotes = !isVideo &&
                            ref.read(mediaRepositoryProvider(post.serverId))
                                is PostNotesRepository;
                        return [
                          PopupMenuItem(
                            value: 'collection',
                            child: Text(T.collectionAssign),
                          ),
                          if (canNotes)
                            PopupMenuItem(
                              value: 'notes',
                              child: Text(
                                _notesVisible
                                    ? T.viewerNotesHide
                                    : T.viewerNotes,
                              ),
                            ),
                          if (posts.length > 1 && !isVideo)
                            PopupMenuItem(
                              value: 'readingMode',
                              child: Text(T.readingModeSection),
                            ),
                          if (posts.length > 1 && !isVideo)
                            PopupMenuItem(
                              value: 'compare',
                              child: Text(T.compareWithNext),
                            ),
                          if (posts.length > 1 && !isVideo)
                            PopupMenuItem(
                              value: 'slideshow',
                              child: Text(
                                _slideshowPlaying
                                    ? T.stopSlideshow
                                    : T.autoSlideshow,
                              ),
                            ),
                          if (!isVideo)
                            PopupMenuItem(
                              value: 'shareImage',
                              child: Text(T.shareImage),
                            ),
                          PopupMenuItem(
                            value: 'share',
                            child: Text(T.share),
                          ),
                          if (!isVideo)
                            PopupMenuItem(
                              value: 'reverseSearch',
                              child: Text(T.reverseImageSearch),
                            ),
                          if (!isVideo)
                            PopupMenuItem(
                              value: 'wallpaper',
                              child: Text(T.setAsWallpaper),
                            ),
                          if (!isVideo)
                            PopupMenuItem(
                              value: 'fit',
                              child: Text(T.viewerFit),
                            ),
                          PopupMenuItem(
                            value: 'info',
                            child: Text(T.viewerInfoLayer),
                          ),
                          PopupMenuItem(
                            value: 'details',
                            child: Text(T.postDetails),
                          ),
                        ];
                      },
                    ),
                    IconButton(
                      icon: _saving
                          ? _DownloadProgressIcon(
                              post: post,
                              resolvedUrl:
                                  _resolvedDownloadUrls[postKeyOf(post)],
                            )
                          : const Icon(Icons.download_outlined),
                      tooltip: T.downloads,
                      onPressed: _saving ? null : () => _download(post),
                    ),
                    IconButton(
                      icon: Icon(
                        isFav ? Icons.favorite : Icons.favorite_border,
                        color: isFav ? Colors.red : Colors.white,
                      ),
                      tooltip: T.favorites,
                      // 按钮态不弹提示：图标翻转本身就是反馈，
                      // 长按/双击才需要 snackbar 确认（手势没有可见的视觉变化）
                      onPressed: () => _toggleFavorite(post, notify: false),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      // 手势接线：四个设置项此前只有 tapAction / swipeDownAction 生效，
      // doubleTapAction 与 longPressAction 声明了但没有任何消费点。
      //
      // 长按此前被 _toggleSlideshow 无条件抢占，用户把长按设成「收藏」
      // 实际行为却是切幻灯片 —— 语义直接冲突。这里改为按设置分发，
      // 幻灯片移交给 AppBar 上的显式按钮（本来就有）。
      // 放大后必须让出 dismiss 手势：否则用户想在放大图里上下平移，
      // 结果被"下滑关闭"劫持，一拖就把查看器关掉了。
      // 手势动作（双击缩放 / 长按收藏）没有任何可见的控件状态变化，读屏
      // 用户对这类操作完全无感；把动作结果写进一个 liveRegion，label 变化
      // 时由系统朗读。修复前这两个手势对读屏完全不可见。
      body: Listener(
        onPointerSignal: _handlePointerSignal,
        child: Stack(
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            label: _gestureFeedback,
            child: GestureDetector(
              onLongPress: () => _onLongPress(post),
              onDoubleTapDown: (details) =>
                  _doubleTapLocalPosition = details.localPosition,
              onDoubleTap: () => _onDoubleTap(post),
              onVerticalDragStart: horizontalPages && !zoomed
                  ? (_) => _springController.stop()
                  : null,
              onVerticalDragUpdate: horizontalPages && !zoomed
                  ? (d) => _dragOffset.value += d.delta.dy
                  : null,
              onVerticalDragEnd: horizontalPages && !zoomed
                  ? (d) => _onDragEnd(d, post)
                  : null,
              onHorizontalDragStart: !horizontalPages && !zoomed
                  ? (_) => _springController.stop()
                  : null,
              onHorizontalDragUpdate: !horizontalPages && !zoomed
                  ? (d) => _dragOffset.value += d.delta.dx
                  : null,
              onHorizontalDragEnd: !horizontalPages && !zoomed
                  ? (d) => _onDragEnd(d, post)
                  : null,
              child: ValueListenableBuilder<double>(
                valueListenable: _dragOffset,
                builder: (context, offset, child) {
                  final progress = (offset.abs() / 400).clamp(0.0, 1.0);
                  return Container(
                    color: Colors.black.withOpacity(1.0 - 0.9 * progress),
                    child: Transform.translate(
                      offset: horizontalPages
                          ? Offset(0, offset)
                          : Offset(offset, 0),
                      child: Transform.scale(
                        scale: 1.0 - 0.12 * progress,
                        child: child,
                      ),
                    ),
                  );
                },
                child: _readingMode == 'webtoonStrip' && posts.length > 1
                    ? ComicStripReader(
                        posts: posts,
                        currentIndex: safeIndex,
                        gap: ref.watch(
                          settingsProvider.select((s) => s.webtoonStripGap),
                        ),
                        onPageIndexChanged: (idx) =>
                            _onActiveIndexChanged(idx, posts),
                        onTapPost: _onTap,
                        onLoadMore: widget.followHomeFeed &&
                                ref.watch(
                                  booruPageStateProvider
                                      .select((s) => s.hasMore),
                                )
                            ? () => ref
                                .read(booruPageStateProvider.notifier)
                                .loadMore()
                            : null,
                      )
                    : (_readingMode == 'mangaLtr' ||
                                _readingMode == 'mangaRtl') &&
                            posts.length > 1
                        ? MangaSpreadReader(
                            posts: posts,
                            currentIndex: safeIndex,
                            rtl: _readingMode == 'mangaRtl',
                            firstPageSolo: ref.watch(
                              settingsProvider
                                  .select((s) => s.mangaFirstPageSolo),
                            ),
                            onPageIndexChanged: (idx) =>
                                _onActiveIndexChanged(idx, posts),
                            onTapPost: _onTap,
                            onLoadMore: widget.followHomeFeed &&
                                    ref.watch(
                                      booruPageStateProvider
                                          .select((s) => s.hasMore),
                                    )
                                ? () => ref
                                    .read(booruPageStateProvider.notifier)
                                    .loadMore()
                                : null,
                          )
                        : PageView.builder(
                  scrollDirection: horizontalPages
                      ? Axis.horizontal
                      : Axis.vertical,
                  controller: _pageController,
                  itemCount: posts.length,
                  onPageChanged: (index) => _onActiveIndexChanged(index, posts),
                  itemBuilder: (context, index) {
                    final p = posts[index];
                    final pageZoomController = _zoomControllerFor(index);
                    // 预览画质按**这条帖子所属站点**的偏好取（§6.4）
                    final url = previewUrlOf(
                      p,
                      preferOriginal: previewQualityFor(
                            ref.watch(settingsProvider),
                            ref
                                .watch(userServerRepoProvider)
                                .preferencesOf(p.serverId),
                          ) ==
                          'original',
                    );
                    final isVideo = isVideoPost(p);
                    // 未放大按视口解码；放大到阈值后当前页改用原图。只对当前页
                    // 生效，避免整个画廊一起切原图。
                    final showOriginal = _highRes && index == safeIndex;
                    final imageUrl = showOriginal && p.originalUrl.isNotEmpty
                        ? p.originalUrl
                        : url;
                    final decodeWidth = imageDecodeWidthWithinPixels(
                      logicalWidth: MediaQuery.sizeOf(context).width,
                      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                      scale: showOriginal ? _zoomDecodeTier : 1,
                      aspectRatio: p.aspectRatio,
                      maxPixels: showOriginal && _zoomDecodeTier >= 4.0
                          ? 24000000
                          : 16000000,
                    );
                    final heroUrl = viewerHeroImageUrl(
                      post: p,
                      previewUrl: imageUrl,
                      settled: _heroSettled,
                    );
                    final heroDecodeWidth = _heroSettled
                        ? decodeWidth
                        : imageDecodeWidth(
                            logicalWidth: MediaQuery.sizeOf(context).width /
                                ref.read(settingsProvider).gridColumns,
                            devicePixelRatio:
                                MediaQuery.devicePixelRatioOf(context),
                          );

                    if (isVideo) {
                      return Center(
                        child: Hero(
                          tag: 'post_${p.serverId}_${p.id}',
                          child: ResolvedVideo(post: p),
                        ),
                      );
                    }

                    if (isUgoiraPost(p)) {
                      return Center(
                        child: Hero(
                          tag: 'post_${p.serverId}_${p.id}',
                          child: UgoiraPlayer(post: p),
                        ),
                      );
                    }

                    return GestureDetector(
                      onTap: () => _onTap(p),
                      child: InteractiveViewer(
                        transformationController: pageZoomController,
                        minScale: 1.0,
                        maxScale: 5.0,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Center(
                              child: Hero(
                            tag: 'post_${p.serverId}_${p.id}',
                            flightShuttleBuilder: (flightContext, animation,
                                direction, fromContext, toContext) {
                              // 飞行阶段复用列表里已解码的缩略图；不要用 sample
                              // 参与飞行，否则大图解码会和动画抢帧。
                              final width = imageDecodeWidth(
                                logicalWidth:
                                    MediaQuery.sizeOf(flightContext).width /
                                        ref.read(settingsProvider).gridColumns,
                                devicePixelRatio: MediaQuery.devicePixelRatioOf(
                                    flightContext),
                              );
                              return ExtendedImage.network(
                                p.thumbnailUrl,
                                headers: mediaRequestHeaders(
                                  p,
                                  ref.read(mediaRepositoryProvider(p.serverId)),
                                  p.thumbnailUrl,
                                ),
                                fit: BoxFit.contain,
                                cache: true,
                                cacheWidth: width,
                                gaplessPlayback: true,
                              );
                            },
                            child: p.originalUrl.isEmpty &&
                                    p.sampleUrl.isEmpty &&
                                    (p.postUrl?.isNotEmpty ?? false)
                                ? ResolvedImage(
                                    post: p,
                                    fit:
                                        ref.watch(settingsProvider).viewerFit ==
                                                'cover'
                                            ? BoxFit.cover
                                            : BoxFit.contain,
                                    cacheWidth: decodeWidth,
                                  )
                                : ExtendedImage.network(
                                    heroUrl,
                                    key: ValueKey(
                                      '${postKeyOf(p)}/${_imageAttempts[postKeyOf(p)] ?? 0}',
                                    ),
                                    headers: mediaRequestHeaders(
                                      p,
                                      ref.watch(
                                        mediaRepositoryProvider(p.serverId),
                                      ),
                                      heroUrl,
                                    ),
                                    fit:
                                        ref.watch(settingsProvider).viewerFit ==
                                                'cover'
                                            ? BoxFit.cover
                                            : BoxFit.contain,
                                    cache: true,
                                    cacheWidth: heroDecodeWidth,
                                    gaplessPlayback: true,
                                    loadStateChanged: (state) {
                                      if (state.extendedImageLoadState ==
                                          LoadState.loading) {
                                        return const Center(
                                          child: CircularProgressIndicator(
                                              color: Colors.white),
                                        );
                                      }
                                      if (state.extendedImageLoadState ==
                                          LoadState.failed) {
                                        return _directImageError(p);
                                      }
                                      return state.completedWidget;
                                    },
                                  ),
                          ),
                        ),
                            if (_notesVisible &&
                                (_notesCache[postKeyOf(p)]?.isNotEmpty ??
                                    false))
                              Positioned.fill(
                                child: PostNotesOverlay(
                                  notes: _notesCache[postKeyOf(p)]!,
                                  imageWidth: p.width,
                                  imageHeight: p.height,
                                  fit: ref.watch(settingsProvider).viewerFit ==
                                          'cover'
                                      ? BoxFit.cover
                                      : BoxFit.contain,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (_infoVisible) _buildInfoOverlay(context, post),
          if (_slideshowPlaying && !_infoVisible)
            Positioned(
              left: 0,
              right: 0,
              bottom: (ref.watch(settingsProvider
                          .select((s) => s.viewerFilmstripVisible)) &&
                      _chromeVisible &&
                      posts.length > 1)
                  ? 84
                  : 20,
              child: SafeArea(
                top: false,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.74),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.slideshow_rounded,
                          color: Colors.amberAccent,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _cycleSlideshowInterval,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              '${ref.watch(settingsProvider.select((s) => s.slideshowInterval))}s',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: _toggleSlideshow,
                          child: const Icon(
                            Icons.stop_circle_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (posts.length > 1 &&
              _chromeVisible &&
              !_infoVisible &&
              !isVideo &&
              ref.watch(
                settingsProvider.select((s) => s.viewerFilmstripVisible),
              ))
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: ViewerFilmstrip(
                  posts: posts,
                  currentIndex: safeIndex,
                  onSelect: (idx) => _jumpToIndex(idx, posts),
                ),
              ),
            ),
        ],
      ),
      ),
        ),
      ),
    );
  }

  Future<void> _pickReadingMode() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (value, label, icon) in [
              ('pager', T.readingModePager, Icons.view_carousel_outlined),
              ('webtoonStrip', T.readingModeStrip, Icons.view_day_outlined),
              ('mangaLtr', T.readingModeMangaLtr, Icons.menu_book_outlined),
              ('mangaRtl', T.readingModeMangaRtl, Icons.auto_stories_outlined),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                trailing: _readingMode == value
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(ctx).pop(value),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted || chosen == _readingMode) return;
    setState(() => _readingMode = chosen);
    unawaited(
      ref.read(settingsProvider.notifier).setViewerReadingMode(chosen),
    );
  }

  /// 单击：按 tapAction 分发（详情 / 隐藏界面 / 无操作）。
  void _onTap(PostSummary post) {
    switch (ref.read(settingsProvider).tapAction) {
      case 'detail':
        _showDetails(context, post);
      case 'hideUi':
        setState(() {
          _chromeVisible = !_chromeVisible;
          if (!_chromeVisible) _infoVisible = false;
        });
      default:
        break;
    }
  }

  /// 填充方式：完整显示 ↔ 铺满裁切（记住选择）。
  void _toggleFit() {
    final current = ref.read(settingsProvider).viewerFit;
    ref
        .read(settingsProvider.notifier)
        .setViewerFit(current == 'cover' ? 'contain' : 'cover');
  }

  /// 开关图内翻译注释层：首次开启时按需拉取当前帖子的注释并缓存。
  Future<void> _toggleNotes(PostSummary post) async {
    if (_notesVisible) {
      setState(() => _notesVisible = false);
      return;
    }
    final key = postKeyOf(post);
    if (_notesCache.containsKey(key)) {
      final cached = _notesCache[key]!;
      if (cached.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.viewerNotesEmpty)),
        );
        return;
      }
      setState(() => _notesVisible = true);
      return;
    }
    if (_notesLoading.contains(key)) return;
    final repo = ref.read(mediaRepositoryProvider(post.serverId));
    if (repo is! PostNotesRepository) return;
    _notesLoading.add(key);
    try {
      final notes = await (repo as PostNotesRepository).fetchNotes(post.id);
      _notesCache[key] = notes;
      if (!mounted) return;
      if (notes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.viewerNotesEmpty)),
        );
      } else {
        setState(() => _notesVisible = true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.friendlyError(e))),
        );
      }
    } finally {
      _notesLoading.remove(key);
    }
  }

  /// 信息层：标题 / 时长 / 尺寸 / 评分 / 评级 + 标签 + 来源，可一键进详情。
  Widget _buildInfoOverlay(BuildContext context, PostSummary post) {
    final isVideo = isVideoPost(post);
    final categorized = <String>[
      ...post.tagArtist,
      ...post.tagCopyright,
      ...post.tagGeneral,
    ];
    final tags = (categorized.isNotEmpty ? categorized : post.tags)
        .take(14)
        .toList();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.72),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isVideo) ...[
                Text(
                  videoDisplayTitle(post),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  if (post.duration != null && post.duration!.isNotEmpty)
                    _infoChip(Icons.schedule_outlined, post.duration!),
                  if (post.width > 0 && post.height > 0)
                    _infoChip(Icons.straighten, '${post.width}×${post.height}'),
                  if (!isVideo || post.score != 0)
                    _infoChip(Icons.star_outline, '${post.score}'),
                  _infoChip(Icons.shield_outlined, post.rating.toUpperCase()),
                ],
              ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  tags.join('  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
              Row(
                children: [
                  if (post.source != null && post.source!.isNotEmpty)
                    Expanded(
                      child: Text(
                        '${T.viewerInfoSource}: ${post.source}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 11),
                      ),
                    )
                  else
                    const Spacer(),
                  TextButton(
                    onPressed: () => _showDetails(context, post),
                    child: Text(T.postDetails),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoChip(IconData icon, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white70),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      );

  /// 长按：按 longPressAction 设置分发。
  /// 幻灯片不再占用长按，改由 AppBar 按钮触发。
  void _onLongPress(PostSummary post) {
    switch (ref.read(settingsProvider).longPressAction) {
      case 'fav':
        _toggleFavorite(post);
      case 'none':
        break;
      default:
        // 未知值退化为无操作，不做猜测性行为
        break;
    }
  }

  /// 双击：按 doubleTapAction 设置分发（缩放 / 收藏）。
  void _onDoubleTap(PostSummary post) {
    switch (ref.read(settingsProvider).doubleTapAction) {
      case 'zoom':
        final willZoom = !_isZoomed;
        _toggleZoom();
        // 放大/还原没有读屏可见的反馈，补一条 liveRegion 播报；带上倍率，
        // 重复双击时文本会变化，liveRegion 才会再次朗读。
        _announce('${T.actionZoom} ${willZoom ? '2.5x' : '1x'}');
      case 'fav':
        // _toggleFavorite 在 notify=true 的手势路径里已经负责播报结果。
        _toggleFavorite(post);
      default:
        break;
    }
  }

  /// 双击缩放：以点击点为中心在 1x 与 2.5x 之间平滑过渡。
  void _toggleZoom() {
    final controller = _activeZoomController;
    final size = MediaQuery.sizeOf(context);
    final focal = _doubleTapLocalPosition ?? Offset(size.width / 2, size.height / 2);
    final target = _isZoomed
        ? Matrix4.identity()
        : computeDoubleTapZoomMatrix(
            focalPoint: focal,
            viewport: size,
            scale: 2.5,
          );
    if (_zoomAnim != null && _zoomAnimListener != null) {
      _zoomAnim!.removeListener(_zoomAnimListener!);
    }
    if (ref.read(settingsProvider).reduceAnimations) {
      controller.value = target;
      return;
    }
    _zoomAnim = Matrix4Tween(begin: controller.value, end: target).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimListener = () => controller.value = _zoomAnim!.value;
    _zoomAnim!.addListener(_zoomAnimListener!);
    _zoomAnimController.forward(from: 0);
  }

  /// 翻页后复位缩放：否则新一页或滑回旧页会保留残留的放大倍率。
  void _resetZoom() {
    _zoomAnimController.stop();
    _zoomed = false;
    _highRes = false;
    _zoomDecodeTier = 1.0;
    for (final controller in _zoomControllers.values) {
      if (controller.value != Matrix4.identity()) {
        controller.value = Matrix4.identity();
      }
    }
  }

  /// 切换收藏。[notify] 为 true 时弹 snackbar 确认——手势触发时用，
  /// 因为手势没有像按钮图标那样明显的视觉反馈。
  Future<void> _toggleFavorite(PostSummary post, {bool notify = true}) async {
    // messenger 在 await 之前取好：await 之后组件可能已销毁，不能再碰 context。
    final messenger = ScaffoldMessenger.of(context);
    final result = await togglePostFavorite(context, ref, post);
    if (!mounted || !notify) return;
    final message =
        result.isFavorited ? T.addedToFavoritesShort : T.removedFromFavorites;
    // AppBar 心形图标有可见的状态翻转；长按/双击手势没有，读屏用户完全
    // 不知道刚才发生了什么。手势路径（notify=true）额外播报一条 liveRegion。
    _announce(message);
    if (!result.remoteFailed) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  void _onDragEnd(DragEndDetails details, PostSummary post) {
    final offset = _dragOffset.value;
    final velocity = details.primaryVelocity ?? 0;
    // 下滑动作按设置分发。纵向翻页模式下纵轴被 PageView 占用，
    // 此时该设置不生效——这是翻页轴的固有限制，不是 bug，
    // 但必须让用户知道，而不是静默忽略。
    if (velocity > 900 &&
        offset.abs() < _dismissThreshold &&
        ref.read(settingsProvider).swipeDownAction == 'detail') {
      _springBack();
      _showDetails(context, post);
      return;
    }
    // 位移过阈值或甩速足够：顺势关闭（方向不符合设置就弹回去）
    if (offset.abs() > _dismissThreshold || velocity.abs() > 1200) {
      if (_dismissDirectionAllowed(offset, velocity)) {
        Navigator.of(context).pop();
      } else {
        _springBack();
      }
      return;
    }
    _springBack();
  }

  /// 关闭方向是否被设置允许。
  ///
  /// 只对「竖向翻页模式下的纵向拖拽」有意义；横向翻页时横轴是翻页手势，
  /// 这里的 down/up 没有对应语义，一律放行（维持原行为）。
  bool _dismissDirectionAllowed(double offset, double velocity) {
    final settings = ref.read(settingsProvider);
    if (!settings.viewerSwipeMode) return true;
    final direction = settings.dismissDirection;
    if (direction == 'both') return true;
    final sign = offset.abs() > 8 ? offset.sign : velocity.sign;
    if (sign == 0) return true;
    return direction == 'down' ? sign > 0 : sign < 0;
  }

  void _springBack() {
    if (_springListener != null && _springAnim != null) {
      _springAnim!.removeListener(_springListener!);
    }
    _springAnim = Tween(begin: _dragOffset.value, end: 0.0).animate(
      CurvedAnimation(parent: _springController, curve: Curves.easeOutCubic),
    );
    _springListener = () => _dragOffset.value = _springAnim!.value;
    _springAnim!.addListener(_springListener!);
    _springController.forward(from: 0);
  }

  void _share(PostSummary post) {
    final postUrl = permalinkOf(post);
    if (postUrl.isEmpty) return;
    Share.share(postUrl);
  }

  Future<void> _download(PostSummary post) async {
    if (_saving) return;
    final isVideoOrGif = isVideoPost(post) ||
        const <String>{'gif', 'zip', 'mp4', 'webm'}
            .contains(post.fileExt?.toLowerCase());
    if (!await EntitlementGate.checkSingleDownload(
      context,
      isVideoOrGif: isVideoOrGif,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final settings = ref.read(settingsProvider);
    final prefs = ref.read(userServerRepoProvider).preferencesOf(post.serverId);
    final repository = ref.read(mediaRepositoryProvider(post.serverId));
    final progressNotifier = ref.read(downloadProgressProvider.notifier);
    String? url;
    try {
      // 视频站/paheal 系的帖子要先解析真实地址，否则会下到缩略图。
      // 解析结果下面会按 post 缓存给进度图标，让图标查的 URL 与这里实际下载的
      // 完全一致（此前图标查同步的 downloadUrlOf，视频帖永远对不上进度记录）。
      url = await resolveDownloadUrl(
        post,
        repository,
        preferSample: downloadQualityFor(settings, prefs) == 'sample',
      );
      if (url.isEmpty || !mounted) return;

      progressNotifier.start(url, post.id);
      setState(() {
        _resolvedDownloadUrls[postKeyOf(post)] = url!;
      });

      final serverName =
          ref.read(userServerRepoProvider).getById(post.serverId)?.name ?? '';
      final result = await ImageDownloader.downloadImage(
        url,
        postId: post.id,
        namespace: post.serverId,
        headers: mediaRequestHeaders(post, repository, url),
        width: post.width,
        height: post.height,
        // postId 一起传：同一媒体地址被两个帖子下载时才不会互相打断
        onProgress: (p) => progressNotifier.update(url!, p, postId: post.id),
        // 限流时别让进度条一动不动地干等：明确说清为什么等、会自动继续
        onRetryWait: (retryIn) {
          if (mounted) showRateLimitNotice(context, retryIn);
        },
        downloadPath: settings.downloadPath,
        downloadSubdir: prefs.downloadSubdir,
        filenameTemplate: settings.downloadFilenameTemplate,
        templateContext: downloadTemplateContextFor(post, siteName: serverName),
        tagSidecar: settings.downloadTagSidecar,
      );

      if (result.success) {
        progressNotifier.complete(url, postId: post.id);
      } else {
        progressNotifier.fail(url, result.error ?? '', postId: post.id);
      }

      if (mounted) {
        // 四态各自说话：已保存过 / 已存相册但记录失败 / 权限拒绝 / 失败。
        final message = downloadResultMessage(result);
        final resolvedUrl = url;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 3),
            action: result.failure == DownloadFailure.playlist
                ? SnackBarAction(
                    label: T.openExternalPlayer,
                    onPressed: () {
                      if (mounted) showStreamHandoffSheet(context, resolvedUrl);
                    },
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      if (url != null && url.isNotEmpty) {
        progressNotifier.fail(url, e.toString(), postId: post.id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(T.friendlyError(e)),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _showDetails(BuildContext context, PostSummary post) {
    // 带上来源标记：详情页据此改成「pop 回本查看器」，而不是新建一个
    // 重建出来的画廊（那会把用户当前的画廊与位置丢掉）。
    context.push('/post/${post.id}/detail',
        extra: <String, dynamic>{'post': post, 'fromViewer': true});
  }
}

class _DownloadProgressIcon extends ConsumerWidget {
  const _DownloadProgressIcon({required this.post, this.resolvedUrl});
  final PostSummary post;

  /// [_PostViewerState._download] 解析并缓存的真实下载地址。
  ///
  /// 为 null 时退回同步的 downloadUrlOf（纯图片站两者一致）。视频站/paheal
  /// 只有解析后的地址才对得上进度记录，传 null 会退回「永远转圈」的老问题。
  final String? resolvedUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 兜底地址必须与 _download 用同一个画质口径（含站点级覆盖）：
    // 否则站点设了 sample 时，图标查的是原图地址，永远匹配不到进度记录，
    // 又回到「一直转圈」的老问题。
    final settings = ref.watch(settingsProvider);
    final prefs =
        ref.watch(userServerRepoProvider).preferencesOf(post.serverId);
    final url = resolvedUrl ??
        downloadUrlOf(
          post,
          preferSample: downloadQualityFor(settings, prefs) == 'sample',
        );
    final p = ref
        .watch(downloadProgressProvider)
        .where((d) => d.url == url)
        .firstOrNull;
    return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
            value: (p?.progress ?? 0) > 0 ? p!.progress : null,
            strokeWidth: 2,
            color: Colors.white));
  }
}

/// 幻灯片下一张的下标；末尾回到 0，形成循环。
///
/// 画廊不足两张时返回当前页（调用方不应启动幻灯片）。
int slideshowNextIndex(int current, int length) {
  if (length <= 1) return 0;
  final safe = current.clamp(0, length - 1).toInt();
  return (safe + 1) % length;
}

/// 当前页需要预加载的相邻页下标，按「前后交替、由近到远」排列。
///
/// 不含当前页，也不跨越画廊边界（到头就少预取一侧），避免为了循环
/// 在首尾各多拉一张用户未必会看的图。
List<int> viewerPreloadIndices(
  int current,
  int length, {
  int count = 1,
}) {
  if (length <= 1 || count <= 0) return const <int>[];
  final safe = current.clamp(0, length - 1).toInt();
  final result = <int>[];
  for (var distance = 1; distance <= count; distance++) {
    final before = safe - distance;
    final after = safe + distance;
    if (before >= 0) result.add(before);
    if (after < length) result.add(after);
  }
  return result;
}

/// 放大到多少倍才切换原图解码。低于它用视口宽度解码即可看清；
/// 高于它说明用户确实要看细节，再承担原图解码的内存代价。
const double viewerOriginalDecodeScale = 2.0;

bool shouldLoadViewerOriginal(double scale) =>
    scale.isFinite && scale > viewerOriginalDecodeScale;

/// Hero 飞行期间用缩略图，落位后才切预览图；纯函数便于守边界。
String viewerHeroImageUrl({
  required PostSummary post,
  required String previewUrl,
  required bool settled,
}) =>
    settled ? previewUrl : post.thumbnailUrl;

/// 计算以 [focalPoint] 为中心的双击放大矩阵，并把平移夹在视口边界内。
Matrix4 computeDoubleTapZoomMatrix({
  required Offset focalPoint,
  required Size viewport,
  double scale = 2.5,
}) {
  final minTx = viewport.width * (1 - scale);
  final minTy = viewport.height * (1 - scale);
  final tx = (-focalPoint.dx * (scale - 1)).clamp(minTx, 0.0);
  final ty = (-focalPoint.dy * (scale - 1)).clamp(minTy, 0.0);
  return Matrix4.identity()
    ..translate(tx, ty)
    ..scale(scale);
}
