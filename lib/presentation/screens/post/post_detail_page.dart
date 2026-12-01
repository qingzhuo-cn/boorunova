// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/hydrus/hydrus_push_service.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/color_palette.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_metadata.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/block_tag_scope.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/rating_badge.dart';
import 'package:boorunova/presentation/widgets/media/resolved_image.dart';
import 'package:boorunova/presentation/widgets/media/resolved_video.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class PostDetailPage extends ConsumerStatefulWidget {
  const PostDetailPage({
    super.key,
    required this.post,
    this.fromViewer = false,
  });

  final PostSummary post;

  /// 本页是否由全屏查看器打开。
  ///
  /// 决定「打开完整查看器」的行为：从查看器来的，**直接 pop 回那个查看器**
  /// ——它手里就是原始画廊与当前位置，重新推一个新查看器反而会把画廊换成
  /// 「当前站点首页那一批」。从别处（如首页头图）来的才需要重建画廊。
  final bool fromViewer;

  @override
  ConsumerState<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends ConsumerState<PostDetailPage> {
  final Set<String> _selectedTags = {};
  List<PostSummary> _relatedPosts = const [];
  bool _loadingRelated = false;
  List<Color> _palette = const [];
  bool _commentsExpanded = false;
  bool _loadingComments = false;
  bool _commentsLoaded = false;
  List<PostComment> _comments = const [];
  Object? _commentsError;
  int _localScoreDelta = 0;
  bool _voting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.post.hasRelations) {
        unawaited(_loadRelatedPosts());
      }
      if (!isVideoPost(widget.post)) {
        unawaited(_loadDominantColors());
      }
    });
  }

  Future<void> _loadDominantColors() async {
    try {
      for (final url in <String>[
        widget.post.thumbnailUrl,
        widget.post.sampleUrl,
      ]) {
        if (url.isEmpty) continue;
        final cached = await getCachedImageFile(url);
        if (cached != null && cached.existsSync()) {
          final bytes = await cached.readAsBytes();
          final colors = await extractDominantColorsFromImageBytes(bytes);
          if (mounted && colors.isNotEmpty) {
            setState(() => _palette = colors);
          }
          return;
        }
      }
    } catch (_) {}
  }

  Future<void> _inspectAiMetadata() async {
    final post = widget.post;
    final targetUrl =
        post.originalUrl.isNotEmpty ? post.originalUrl : mediaUrlOf(post);
    if (targetUrl.isEmpty) return;

    Future<ImagePromptMetadata?> load() async {
      final cached = await getCachedImageFile(targetUrl);
      if (cached != null && cached.existsSync()) {
        final bytes = await cached.readAsBytes();
        return parseImageMetadataBytes(bytes);
      }
      final dio = DioFactory.createDownload();
      try {
        final repo = ref.read(mediaRepositoryProvider(post.serverId));
        final resp = await dio.get<List<int>>(
          targetUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              ...mediaRequestHeaders(post, repo, targetUrl),
              // 仅取前 512KB 通常已涵盖 PNG tEXt/zTXt 与 JPEG EXIF 头部，
              // 若不支持 Range 返回完整文件也正常解析。
              'Range': 'bytes=0-524287',
            },
          ),
        );
        final data = resp.data;
        if (data == null || data.isEmpty) return null;
        return parseImageMetadataBytes(Uint8List.fromList(data));
      } finally {
        dio.close(force: true);
      }
    }

    final future = load();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: FutureBuilder<ImagePromptMetadata?>(
            future: future,
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 140,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final meta = snap.data;
              if (meta == null || meta.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      T.aiMetadataEmpty,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            meta.generator.isNotEmpty
                                ? '${T.aiMetadataTitle} · ${meta.generator}'
                                : T.aiMetadataTitle,
                            style: Theme.of(ctx).textTheme.titleMedium,
                          ),
                        ),
                        if (meta.positivePrompt.isNotEmpty)
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              _copyValue(meta.positivePrompt);
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: Text(T.aiCopyPrompt),
                          ),
                      ],
                    ),
                    if (meta.positivePrompt.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        T.aiPositivePrompt,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        meta.positivePrompt,
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                    ],
                    if (meta.negativePrompt.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        T.aiNegativePrompt,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        meta.negativePrompt,
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                    ],
                    if (meta.parameters.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final e in meta.parameters.entries)
                            Chip(
                              label: Text(
                                '${e.key}: ${e.value}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _loadRelatedPosts() async {
    final repo = ref.read(mediaRepositoryProvider(widget.post.serverId));
    if (repo is! RelatedPostsRepository) return;
    setState(() => _loadingRelated = true);
    try {
      final list = await (repo as RelatedPostsRepository)
          .fetchRelatedPosts(widget.post);
      if (mounted) {
        setState(() {
          _relatedPosts = list;
          _loadingRelated = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingRelated = false);
    }
  }

  Future<void> _loadComments({bool force = false}) async {
    if (_loadingComments || (_commentsLoaded && !force)) return;
    final post = widget.post;
    final repo = ref.read(mediaRepositoryProvider(post.serverId));
    if (repo == null || repo is! PostCommentsRepository) return;
    if (post.serverId.isNotEmpty && repo.serverId != post.serverId) return;
    setState(() {
      _loadingComments = true;
      _commentsError = null;
    });
    try {
      final list = await (repo as PostCommentsRepository).fetchComments(post.id);
      if (!mounted) return;
      setState(() {
        _comments = list;
        _commentsLoaded = true;
        _loadingComments = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _commentsError = e;
        _loadingComments = false;
      });
    }
  }

  Future<void> _voteRemote(RemoteVoteAction action) async {
    if (_voting) return;
    final post = widget.post;
    final repo = ref.read(mediaRepositoryProvider(post.serverId));
    if (repo == null || repo is! RemoteInteractionRepository) return;
    if (post.serverId.isNotEmpty && repo.serverId != post.serverId) return;
    final interaction = repo as RemoteInteractionRepository;
    if (!interaction.supportsRemoteVote) return;
    setState(() => _voting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await interaction.votePost(post.id, action);
      if (!mounted) return;
      if (res.success) {
        setState(() => _localScoreDelta = res.scoreDelta);
        messenger.showSnackBar(SnackBar(content: Text(T.remoteVoteDone)));
      } else {
        messenger.showSnackBar(SnackBar(content: Text(T.remoteSyncFailed)));
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(T.remoteSyncFailed)));
      }
    } finally {
      if (mounted) setState(() => _voting = false);
    }
  }

  Future<void> _showArtistProfileSheet(String artistTag) async {
    final repo = ref.read(mediaRepositoryProvider(widget.post.serverId));
    if (repo is! ArtistProfileRepository) return;
    final profileFuture =
        (repo as ArtistProfileRepository).fetchArtistProfile(artistTag);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: FutureBuilder<ArtistProfile?>(
            future: profileFuture,
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 140,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final profile = snap.data;
              if (profile == null ||
                  (profile.urls.isEmpty && profile.otherNames.isEmpty)) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        artistTag,
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        T.artistNoLinks,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${T.artistProfileTitle} · ${profile.name}',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    if (profile.otherNames.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        T.artistOtherNames,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final alias in profile.otherNames.take(12))
                            Chip(
                              label: Text(
                                alias,
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                    if (profile.urls.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        T.artistLinks,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final url in profile.urls)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.open_in_new, size: 18),
                          title: Text(
                            url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(ctx).colorScheme.primary,
                            ),
                          ),
                          onTap: () => _openExternalUrl(url),
                          onLongPress: () => _copyValue(url),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _onTagTap(String tag) {
    setState(() {
      if (_selectedTags.contains(tag)) {
        _selectedTags.remove(tag);
      } else {
        _selectedTags.add(tag);
      }
    });
  }

  String? _effectiveSearchRating() {
    final serverId = ref.read(booruPageStateProvider).serverId;
    return effectiveRatingForServer(
      settings: ref.read(settingsProvider),
      preferences: ref.read(userServerRepoProvider).preferencesOf(serverId),
    );
  }

  void _searchSelected() {
    final query = _selectedTags.join(' ');
    ref
        .read(booruPageStateProvider.notifier)
        .search(query, rating: _effectiveSearchRating());
    context.go('/');
  }

  void _addToSearch() {
    final current = ref.read(booruPageStateProvider.notifier).currentQuery;
    final add = _selectedTags.join(' ');
    final query = current.isEmpty ? add : '$current $add';
    ref
        .read(booruPageStateProvider.notifier)
        .search(query, rating: _effectiveSearchRating());
    context.go('/');
  }

  Future<void> _blockSelected() async {
    final tags = _selectedTags.toList();
    setState(_selectedTags.clear);
    await ref.read(tagsBlockerStateProvider.notifier).pushAll(tags: tags);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.blockTagsDone)),
      );
    }
  }

  /// 长按单个标签 → 选作用域 → 屏蔽。
  ///
  /// 与「屏蔽选中标签」的区别：那个是批量、且一律全局；这个只屏蔽一个，
  /// 并让用户当场决定是全局还是只在当前站点（各站标签体系不同）。
  Future<void> _blockSingleTag(String tag) async {
    final server =
        ref.read(userServerRepoProvider).getById(widget.post.serverId);
    final scope = await askBlockTagScope(
      context,
      tag: tag,
      siteName: server?.name,
      // 没有 serverId 时「仅本站」无从谈起：不给这个选项，而不是让它退化成全局
      canScopeToSite: widget.post.serverId.isNotEmpty,
    );
    if (scope == null || !mounted) return;
    await ref.read(tagsBlockerStateProvider.notifier).pushAll(
      serverId: blockScopeServerId(scope, widget.post.serverId),
      tags: [tag],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.blockTagsDone)),
    );
  }

  Future<void> _subscribeQuery(String query, {String? displayName}) async {
    final q = query.trim();
    if (q.isEmpty) return;
    await ref.read(savedSearchRepoProvider).save(
          SavedSearch.create(
            name: (displayName != null && displayName.trim().isNotEmpty)
                ? displayName.trim()
                : q,
            query: q,
            serverId: widget.post.serverId,
            subscribed: true,
            lastSeenTopPostId: widget.post.id,
            anchorPostIds: [widget.post.id],
            previewThumbUrl: widget.post.thumbnailUrl,
          ),
        );
    ref.invalidate(savedSearchRepoProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${T.watchlistSubscribedToast}：$q')),
    );
  }

  void _copySelected() {
    final text = _selectedTags.join(' ');
    Clipboard.setData(ClipboardData(text: text));
    setState(_selectedTags.clear);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.copiedTags)),
      );
    }
  }

  bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _openExternalUrl(String raw) async {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _copyValue(String value) {
    Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.copiedToClipboard)),
    );
  }

  void _openPostViewer(BuildContext context) {
    // 从查看器进来的：**pop 回原查看器**。
    //
    // 这是用户点进去再点出来的期望行为，也顺带解决了「画廊只剩一张 / 位置归零」
    // 的全部根因——原查看器里有完整画廊、当前下标、缩放与滚动状态，重建永远
    // 只能近似它（跨来源时甚至只能退化成单帖）。
    if (widget.fromViewer) {
      Navigator.of(context).maybePop();
      return;
    }

    // 其他入口（首页头图等）：走 go_router 的 /post/:id 路由，保持返回栈一致。
    //
    // 画廊来源：修复前无条件用单帖重开（posts: [widget.post]），画廊只剩这一张、
    // 位置归零。这里从当前页面状态里还原同一站点的画廊，并用与首页相同的黑名单
    // 过滤口径——否则会把用户已屏蔽的帖子重新带回查看器。
    final pageState = ref.read(booruPageStateProvider);
    final sameServer = widget.post.serverId.isNotEmpty &&
        pageState.serverId == widget.post.serverId;
    final gallery = sameServer
        ? filterBlockedPosts(
            pageState.posts, ref.read(tagsBlockerStateProvider))
        : const <PostSummary>[];
    final index = gallery.indexWhere((p) => p.id == widget.post.id);
    final posts = index >= 0 ? gallery : <PostSummary>[widget.post];
    context.push('/post/${widget.post.id}', extra: {
      'posts': posts,
      'initialIndex': index >= 0 ? index : 0,
    });
  }

  String _categoryLabel(String key) {
    switch (key) {
      case 'meta':
        return 'META';
      case 'artist':
        return 'ARTIST';
      case 'character':
        return 'CHARACTER';
      case 'copyright':
        return 'COPYRIGHT';
      case 'general':
        return 'GENERAL';
      default:
        return key.toUpperCase();
    }
  }

  Widget _buildTagRow(List<String> tags, String? category, ThemeData theme) {
    final displayMode = ref.watch(
      settingsProvider.select((s) => s.tagDisplayMode),
    );
    final dict = ref.watch(tagTranslationRepoProvider);
    final locale = T.localeCode;
    return Wrap(
        spacing: 6,
        runSpacing: 4,
        children: tags.map((tag) {
          final isSelected = _selectedTags.contains(tag);
          final chipColor = _chipColor(theme, category ?? 'general');
          final translated = displayMode == 'original'
              ? null
              : dict.translate(tag, localeCode: locale);
          final textColor = isSelected ? Colors.white : chipColor;
          Widget label;
          if (translated == null) {
            label = Text(tag, style: TextStyle(fontSize: 11, color: textColor));
          } else if (displayMode == 'translated') {
            label = Text(
              translated,
              style: TextStyle(fontSize: 11, color: textColor),
            );
          } else {
            label = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tag, style: TextStyle(fontSize: 11, color: textColor)),
                Text(
                  ' · $translated',
                  style: TextStyle(
                    fontSize: 10,
                    color: textColor.withOpacity(0.78),
                  ),
                ),
              ],
            );
          }
          return GestureDetector(
            onTap: () => _onTagTap(tag),
            // 长按 = 快捷屏蔽（OPT §5.5）：此前要先跳到设置页、再手抄一遍标签名
            onLongPress: () => _blockSingleTag(tag),
            child: Chip(
              label: label,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              backgroundColor:
                  isSelected ? chipColor : chipColor.withOpacity(0.15),
              side: BorderSide(
                  color: isSelected ? chipColor : chipColor.withOpacity(0.4)),
            ),
          );
        }).toList());
  }

  Color _chipColor(ThemeData theme, String? category) {
    switch (category) {
      case 'artist':
        return Colors.blue;
      case 'character':
        return Colors.green;
      case 'copyright':
        return Colors.purple;
      case 'meta':
        return Colors.orange;
      default:
        return theme.colorScheme.onSurface;
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final favRepo = ref.watch(userFavoritesRepoProvider);
    final isFav = favRepo.isFavorite(post.id, serverId: post.serverId);
    final theme = Theme.of(context);

    final categories = <String, List<String>>{
      'meta': post.tagMeta,
      'artist': post.tagArtist,
      'character': post.tagCharacter,
      'copyright': post.tagCopyright,
      'general': post.tagGeneral,
    };
    final categorized =
        categories.entries.where((e) => e.value.isNotEmpty).toList();

    // 视频判定与瀑布流共用 isVideoPost：此前此处只看 sample 优先的
    // imageUrl，而列表看 original，导致同一帖子列表标视频、详情按图渲染。
    final isVideo = isVideoPost(post);
    final isUgoira = !isVideo && isUgoiraPost(post);
    final repo = ref.watch(mediaRepositoryProvider(post.serverId));
    final sameRepo = repo != null &&
        (post.serverId.isEmpty || repo.serverId == post.serverId);
    final canComments = sameRepo && repo is PostCommentsRepository;
    final canRemoteVote = sameRepo &&
        repo is RemoteInteractionRepository &&
        (repo as RemoteInteractionRepository).supportsRemoteVote;
    // 预览画质：站点偏好优先（§6.4）。mediaUrlOf 总是优先 sample，
    // 所以「预览用原图」必须走 previewUrlOf，否则这个设置静默失效。
    final previewPrefs =
        ref.watch(userServerRepoProvider).preferencesOf(post.serverId);
    final imageUrl = previewUrlOf(
      post,
      preferOriginal: previewQualityFor(
            ref.watch(settingsProvider),
            previewPrefs,
          ) ==
          'original',
    );
    // 详情页预览图解码宽度；宽屏双栏时占左半区，窄屏按全宽。
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= kWideLayoutBreakpoint;
    final previewDecodeWidth = imageDecodeWidth(
      logicalWidth: isWide ? screenWidth * 0.55 : screenWidth,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );

    final mediaPreview = isVideo
        ? Container(
            color: Colors.black,
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: isWide ? 600 : 340),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ResolvedVideo(post: post),
              ),
            ),
          )
        : isUgoira
            ? Container(
                color: Colors.black,
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: isWide ? 600 : 340),
                  child: UgoiraPlayer(post: post),
                ),
              )
            : GestureDetector(
            onTap: () => _openPostViewer(context),
            child: post.originalUrl.isEmpty &&
                    post.sampleUrl.isEmpty &&
                    (post.postUrl?.isNotEmpty ?? false)
                ? ResolvedImage(
                    post: post,
                    cacheWidth: previewDecodeWidth,
                  )
                : ExtendedImage.network(
                    imageUrl,
                    headers: mediaRequestHeaders(
                      post,
                      ref.watch(mediaRepositoryProvider(post.serverId)),
                      imageUrl,
                    ),
                    fit: BoxFit.contain,
                    cache: true,
                    cacheWidth: previewDecodeWidth,
                    loadStateChanged: (state) {
                      if (state.extendedImageLoadState == LoadState.loading) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (state.extendedImageLoadState == LoadState.failed) {
                        return Center(
                            child: Icon(Icons.broken_image,
                                color: theme.colorScheme.onSurfaceVariant,
                                size: 48));
                      }
                      return state.completedWidget;
                    },
                  ),
          );

    final detailsPane = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_palette.isNotEmpty) ...[
            Row(
              children: [
                Icon(
                  Icons.palette_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  T.dominantColorsTitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                for (final color in _palette)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Tooltip(
                      message: colorToHex(color),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _copyValue(colorToHex(color)),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (isVideo) ...[
            Text(
              videoDisplayTitle(post),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (post.duration != null && post.duration!.isNotEmpty) ...[
            _MetadataRow(
              icon: Icons.schedule_outlined,
              label: T.videoDuration,
              value: post.duration!,
            ),
            const SizedBox(height: 8),
          ],
          if (!isVideo || post.score != 0) ...[
            Row(
              children: [
                Expanded(
                  child: _MetadataRow(
                    icon: Icons.star_outline,
                    label: T.score,
                    value: (post.score + _localScoreDelta).toString(),
                  ),
                ),
                if (canRemoteVote) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.thumb_up_outlined, size: 18),
                    tooltip: T.remoteVoteUp,
                    onPressed:
                        _voting ? null : () => _voteRemote(RemoteVoteAction.up),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.thumb_down_outlined, size: 18),
                    tooltip: T.remoteVoteDown,
                    onPressed: _voting
                        ? null
                        : () => _voteRemote(RemoteVoteAction.down),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],
          _MetadataRow(
              icon: Icons.star_outline,
              label: T.rating,
              value: post.rating.toUpperCase(),
              valueColor: ratingColor(post.rating)),
          if (post.width > 0 && post.height > 0) ...[
            const SizedBox(height: 8),
            _MetadataRow(
              icon: Icons.aspect_ratio,
              label: T.size,
              value: '${post.width} x ${post.height}',
            ),
          ],
          if (post.source != null && post.source!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _MetadataRow(
              icon: Icons.link,
              label: T.source,
              value: post.source!,
              isLink: _isHttpUrl(post.source!),
              onTap: _isHttpUrl(post.source!)
                  ? () => _openExternalUrl(post.source!)
                  : null,
              onLongPress: () => _copyValue(post.source!),
            ),
          ],
          if (post.postUrl != null && post.postUrl!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _MetadataRow(
              icon: Icons.open_in_new,
              label: T.postUrl,
              value: post.postUrl!,
              isLink: _isHttpUrl(post.postUrl!),
              onTap: _isHttpUrl(post.postUrl!)
                  ? () => _openExternalUrl(post.postUrl!)
                  : null,
              onLongPress: () => _copyValue(post.postUrl!),
            ),
          ],
          if (_loadingRelated || _relatedPosts.length > 1) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(
                  Icons.account_tree_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${T.relatedPostsTitle}${_relatedPosts.isNotEmpty ? ' (${_relatedPosts.length})' : ''}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (_relatedPosts.length >= 2)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => context.push(
                      '/post/compare',
                      extra: <String, dynamic>{
                        'posts': _relatedPosts,
                        'initialLeftIndex': 0,
                        'initialRightIndex': 1,
                      },
                    ),
                    icon: const Icon(Icons.compare_rounded, size: 16),
                    label: Text(T.compareVariantsTitle),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loadingRelated)
              const SizedBox(
                height: 84,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _relatedPosts.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (ctx, i) {
                    final rel = _relatedPosts[i];
                    final isCurrent = rel.id == post.id;
                    final isParent = (post.parentId == null &&
                            rel.id == post.id) ||
                        (post.parentId != null && rel.id == post.parentId);
                    return GestureDetector(
                      onTap: () {
                        context.push(
                          '/post/${rel.id}',
                          extra: <String, dynamic>{
                            'posts': _relatedPosts,
                            'initialIndex': i,
                          },
                        );
                      },
                      child: Container(
                        width: 84,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCurrent
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant,
                            width: isCurrent ? 2.2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ExtendedImage.network(
                                rel.thumbnailUrl,
                                headers: mediaRequestHeaders(
                                  rel,
                                  ref.watch(
                                    mediaRepositoryProvider(
                                      rel.serverId,
                                    ),
                                  ),
                                  rel.thumbnailUrl,
                                ),
                                fit: BoxFit.cover,
                                cache: true,
                                cacheWidth: 200,
                              ),
                              if (isParent)
                                Positioned(
                                  left: 4,
                                  top: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      T.relatedParentBadge,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
          const SizedBox(height: 24),
          Row(children: [
            Icon(Icons.label_outline,
                size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text('${T.tags} (${post.tags.length})',
                style: theme.textTheme.titleSmall),
            if (_selectedTags.isNotEmpty) ...[
              const Spacer(),
              Text('${_selectedTags.length} ${T.selected}',
                  style: theme.textTheme.bodySmall),
            ],
          ]),
          const SizedBox(height: 12),
          if (categorized.isNotEmpty)
            for (final cat in categorized)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(_categoryLabel(cat.key),
                          style: TextStyle(
                              fontSize: 10,
                              color: theme.colorScheme.onSurfaceVariant)),
                      if (cat.key == 'artist' && cat.value.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: InkWell(
                            onTap: () => _subscribeQuery(cat.value.first),
                            borderRadius: BorderRadius.circular(4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notifications_active_outlined,
                                  size: 13,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  T.watchlistSubscribeAction,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (cat.key == 'artist' &&
                          cat.value.isNotEmpty &&
                          ref.watch(mediaRepositoryProvider(post.serverId))
                              is ArtistProfileRepository)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: InkWell(
                            onTap: () =>
                                _showArtistProfileSheet(cat.value.first),
                            borderRadius: BorderRadius.circular(4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.link_outlined,
                                  size: 13,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  T.artistLinks,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _buildTagRow(cat.value, cat.key, theme),
                  const SizedBox(height: 8),
                ],
              )
          else
            _buildTagRow(post.tags, null, theme),
          if (canComments) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              leading: Icon(Icons.forum_outlined,
                  size: 18, color: theme.colorScheme.primary),
              title: Text(
                _commentsLoaded
                    ? '${T.commentsTitle} (${_comments.length})'
                    : T.commentsTitle,
                style: theme.textTheme.titleSmall,
              ),
              initiallyExpanded: _commentsExpanded,
              onExpansionChanged: (expanded) {
                setState(() => _commentsExpanded = expanded);
                if (expanded && !_commentsLoaded) {
                  unawaited(_loadComments());
                }
              },
              children: [
                if (_loadingComments)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_commentsError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          T.friendlyError(_commentsError!),
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _loadComments(force: true),
                        child: Text(T.retry),
                      ),
                    ],
                  )
                else if (_comments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      T.commentsEmpty,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final c in _comments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest
                              .withOpacity(0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.creator,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                                if (c.score != 0)
                                  Text(
                                    '★ ${c.score}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              c.plainText,
                              style: const TextStyle(fontSize: 12.5, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 32),
          SafeArea(
              child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _openPostViewer(context),
              icon: const Icon(Icons.open_in_full),
              label: Text(T.openFullViewer),
            ),
          )),
          const SizedBox(height: 16),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(T.postDetails),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: T.share,
            onPressed: () {
              final url = permalinkOf(post);
              if (url.isNotEmpty) Share.share(url);
            },
          ),
          IconButton(
            icon: Icon(isFav ? Icons.favorite : Icons.favorite_border,
                color: isFav ? Colors.red : null),
            onPressed: () => togglePostFavorite(context, ref, post),
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              switch (value) {
                case 'collection':
                  await showCollectionPickerSheet(
                    context,
                    ref,
                    posts: [post.toPost()],
                  );
                case 'shareImage':
                  await sharePostImageFile(
                    context,
                    post,
                    ref.read(mediaRepositoryProvider(post.serverId)),
                  );
                case 'reverseSearch':
                  await showReverseImageSearchSheet(context, post);
                case 'wallpaper':
                  await context.push('/wallpaper', extra: post);
                case 'aiMetadata':
                  await _inspectAiMetadata();
                case 'pushHydrus':
                  final hydrus = ref
                      .read(userServerRepoProvider)
                      .getAll()
                      .where((s) => s.type == BooruType.hydrus)
                      .firstOrNull;
                  if (hydrus != null) {
                    final messenger = ScaffoldMessenger.of(context);
                    final targetUrl = permalinkOf(post).isNotEmpty
                        ? permalinkOf(post)
                        : mediaUrlOf(post);
                    try {
                      final ok = await HydrusPushService.addUrl(
                        server: hydrus,
                        url: targetUrl,
                        tags: post.tags,
                      );
                      if (!mounted) return;
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? T.pushToHydrusOk(hydrus.name)
                                : T.pushToHydrusFailed,
                          ),
                        ),
                      );
                    } catch (_) {
                      if (!mounted) return;
                      messenger.showSnackBar(
                        SnackBar(content: Text(T.pushToHydrusFailed)),
                      );
                    }
                  }
                case 'openInBrowser':
                  final url = permalinkOf(post);
                  if (_isHttpUrl(url)) await _openExternalUrl(url);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'collection',
                child: Row(children: [
                  const Icon(Icons.collections_bookmark_outlined, size: 18),
                  const SizedBox(width: 8),
                  Text(T.collectionAssign),
                ]),
              ),
              if (!isVideo)
                PopupMenuItem(
                  value: 'shareImage',
                  child: Row(children: [
                    const Icon(Icons.image_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(T.shareImage),
                  ]),
                ),
              if (!isVideo)
                PopupMenuItem(
                  value: 'reverseSearch',
                  child: Row(children: [
                    const Icon(Icons.image_search_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(T.reverseImageSearch),
                  ]),
                ),
              if (!isVideo)
                PopupMenuItem(
                  value: 'wallpaper',
                  child: Row(children: [
                    const Icon(Icons.wallpaper_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(T.setAsWallpaper),
                  ]),
                ),
              if (!isVideo)
                PopupMenuItem(
                  value: 'aiMetadata',
                  child: Row(children: [
                    const Icon(Icons.auto_awesome_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(T.aiMetadataInspect),
                  ]),
                ),
              if (ref
                  .read(userServerRepoProvider)
                  .getAll()
                  .any((s) => s.type == BooruType.hydrus))
                PopupMenuItem(
                  value: 'pushHydrus',
                  child: Row(children: [
                    const Icon(Icons.send_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(T.pushToHydrus),
                  ]),
                ),
              if (_isHttpUrl(permalinkOf(post)))
                PopupMenuItem(
                  value: 'openInBrowser',
                  child: Row(children: [
                    const Icon(Icons.open_in_browser, size: 18),
                    const SizedBox(width: 8),
                    Text(T.openInBrowser),
                  ]),
                ),
            ],
          ),
        ],
      ),
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 11,
                  child: Container(
                    color: theme.colorScheme.surfaceContainerLowest,
                    padding: const EdgeInsets.all(12),
                    alignment: Alignment.center,
                    child: mediaPreview,
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: theme.colorScheme.outlineVariant.withOpacity(0.5),
                ),
                Expanded(
                  flex: 9,
                  child: SingleChildScrollView(child: detailsPane),
                ),
              ],
            )
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: isVideo
                      ? mediaPreview
                      : SizedBox(height: 300, child: mediaPreview),
                ),
                SliverToBoxAdapter(child: detailsPane),
              ],
            ),
      floatingActionButton: SpeedDial(
        icon: Icons.tag,
        activeIcon: Icons.close,
        backgroundColor: theme.colorScheme.tertiary,
        foregroundColor: theme.colorScheme.onTertiary,
        visible: _selectedTags.isNotEmpty,
        children: [
          SpeedDialChild(
            child: const Icon(Icons.search, size: 18),
            backgroundColor: theme.colorScheme.tertiary,
            foregroundColor: theme.colorScheme.onTertiary,
            label: T.searchAction,
            onTap: _searchSelected,
          ),
          SpeedDialChild(
            child: const Icon(Icons.add, size: 18),
            backgroundColor: theme.colorScheme.secondary,
            foregroundColor: theme.colorScheme.onSecondary,
            label: T.appendAction,
            onTap: _addToSearch,
          ),
          SpeedDialChild(
            child: const Icon(Icons.block, size: 18),
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
            label: T.blockAction,
            onTap: _blockSelected,
          ),
          SpeedDialChild(
            child: const Icon(Icons.notifications_active_outlined, size: 18),
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            label: T.watchlistSubscribeAction,
            onTap: () {
              final q = _selectedTags.join(' ');
              setState(_selectedTags.clear);
              _subscribeQuery(q);
            },
          ),
          SpeedDialChild(
            child: const Icon(Icons.copy, size: 18),
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            label: T.copyAction,
            onTap: _copySelected,
          ),
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.isLink = false,
    this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool isLink;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textColor = valueColor ?? (isLink ? scheme.primary : null);
    final valueWidget = Text(
      value,
      style: TextStyle(
        fontWeight: FontWeight.w500,
        fontSize: 13,
        color: textColor,
        decoration: isLink ? TextDecoration.underline : null,
        decorationColor: isLink ? scheme.primary : null,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    return Row(children: [
      Icon(icon, size: 18, color: scheme.onSurfaceVariant),
      const SizedBox(width: 8),
      Text('$label: ',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
      Expanded(
        child: onTap != null || onLongPress != null
            ? InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: valueWidget,
                ),
              )
            : valueWidget,
      ),
    ]);
  }
}
