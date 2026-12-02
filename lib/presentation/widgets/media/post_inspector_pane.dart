// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/desktop_smooth_scroll.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/rating_badge.dart';
import 'package:boorunova/presentation/widgets/favorites/inspector_collections_strip.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// 宽屏双栏右侧检查面板：常驻展示所选帖子的预览、快捷操作、双语标签与按需评论。
///
/// 关键约束：
/// - 图片预览唯一经由 [previewUrlOf] 决定，绝不手写画质选择；
/// - 视频与 Ugoira 帖在侧栏绝不自动初始化 `VideoPlayerController` 或解压动图包，
///   只显示缩略图与播放入口，点击进入全屏查看器；
/// - 评论与关联帖只在用户手动展开对应区块时才按需请求。
class PostInspectorPane extends ConsumerStatefulWidget {
  const PostInspectorPane({
    super.key,
    required this.post,
    this.onOpenViewer,
    this.onClose,
    this.onTagTap,
  });

  final PostSummary? post;
  final VoidCallback? onOpenViewer;
  final VoidCallback? onClose;
  final ValueChanged<String>? onTagTap;

  @override
  ConsumerState<PostInspectorPane> createState() => _PostInspectorPaneState();
}

class _PostInspectorPaneState extends ConsumerState<PostInspectorPane> {
  final ScrollController _scrollController = SmoothScrollController();
  String? _commentsLoadedKey;
  Future<List<PostComment>>? _commentsFuture;
  PostSummary? _retainedPost;

  @override
  void initState() {
    super.initState();
    _retainedPost = widget.post;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PostInspectorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.post != null) {
      _retainedPost = widget.post;
    }
    final oldKey = oldWidget.post == null ? null : postKeyOf(oldWidget.post!);
    final newKey = widget.post == null ? null : postKeyOf(widget.post!);
    if (oldKey != newKey) {
      _commentsLoadedKey = null;
      _commentsFuture = null;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  Future<void> _download(PostSummary post) async {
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
    final messenger = ScaffoldMessenger.of(context);
    final settings = ref.read(settingsProvider);
    final prefs = ref.read(userServerRepoProvider).preferencesOf(post.serverId);
    final repository = ref.read(mediaRepositoryProvider(post.serverId));
    final url = await resolveDownloadUrl(
      post,
      repository,
      preferSample: downloadQualityFor(settings, prefs) == 'sample',
    );
    if (url.isEmpty || !mounted) return;
    final serverName =
        ref.read(userServerRepoProvider).getById(post.serverId)?.name ?? '';
    final result = await ImageDownloader.downloadImage(
      url,
      postId: post.id,
      namespace: post.serverId,
      headers: mediaRequestHeaders(post, repository, url),
      width: post.width,
      height: post.height,
      downloadPath: settings.downloadPath,
      downloadSubdir: prefs.downloadSubdir,
      filenameTemplate: settings.downloadFilenameTemplate,
      templateContext: downloadTemplateContextFor(post, siteName: serverName),
      tagSidecar: settings.downloadTagSidecar,
    );
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(downloadResultMessage(result))));
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 桌面抽屉收回动画期间保留上一条已选中内容，避免滑出时闪现空白占位提示。
    final post = widget.post ??
        (DesktopFileActions.isDesktop ? _retainedPost : null);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (post == null) {
      return Material(
        color: cs.surface,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.view_sidebar_outlined,
                  size: 40,
                  color: cs.onSurfaceVariant.withOpacity(0.4),
                ),
                const SizedBox(height: 12),
                Text(
                  T.inspectorSelectHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final settings = ref.watch(settingsProvider);
    final favRepo = ref.watch(userFavoritesRepoProvider);
    final isFav = favRepo.isFavorite(post.id, serverId: post.serverId);
    final serverPrefs = () {
      try {
        return ref.watch(userServerRepoProvider).preferencesOf(post.serverId);
      } catch (_) {
        return null;
      }
    }();
    final preferOriginal = serverPrefs != null
        ? previewQualityFor(settings, serverPrefs) == 'original'
        : settings.previewQuality == 'original';

    final mediaRepo = ref.watch(mediaRepositoryProvider(post.serverId));
    final isVideoOrUgoira = isVideoPost(post) || isUgoiraPost(post);
    final resolvedPreview = isVideoOrUgoira
        ? post.thumbnailUrl
        : previewUrlOf(post, preferOriginal: preferOriginal);
    final imageUrl =
        resolvedPreview.isNotEmpty ? resolvedPreview : post.thumbnailUrl;
    final headers = mediaRequestHeaders(post, mediaRepo, imageUrl);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: 360,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    final tagDict = ref.watch(tagTranslationRepoProvider);
    final tagDisplayMode = settings.tagDisplayMode;
    final localeCode = T.localeCode;
    final permalink = permalinkOf(post);
    final supportsComments = mediaRepo is PostCommentsRepository;
    final key = postKeyOf(post);

    return Material(
      color: cs.surface,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: const Cubic(0.16, 1.0, 0.3, 1.0),
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.035, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: Column(
          key: ValueKey<String>(key),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '#${post.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.onOpenViewer != null)
                    IconButton(
                      icon: const Icon(Icons.open_in_full, size: 18),
                      tooltip: T.openFullViewer,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onOpenViewer,
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: T.cancel,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: widget.onOpenViewer,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 340),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (imageUrl.isNotEmpty)
                                  ExtendedImage.network(
                                    imageUrl,
                                    headers: headers.isEmpty ? null : headers,
                                    cache: true,
                                    cacheWidth: decodeWidth,
                                    fit: BoxFit.contain,
                                    width: double.infinity,
                                    loadStateChanged: (state) {
                                      if (state.extendedImageLoadState ==
                                          LoadState.failed) {
                                        return Container(
                                          height: 180,
                                          color: cs.surfaceContainerHighest,
                                          child: const Center(
                                            child: Icon(
                                                Icons.broken_image_outlined),
                                          ),
                                        );
                                      }
                                      if (state.extendedImageLoadState ==
                                          LoadState.completed) {
                                        return TweenAnimationBuilder<double>(
                                          key: ValueKey(imageUrl),
                                          tween: Tween(begin: 0.0, end: 1.0),
                                          duration:
                                              const Duration(milliseconds: 180),
                                          curve:
                                              const Cubic(0.16, 1.0, 0.3, 1.0),
                                          builder: (_, opacity, child) =>
                                              Opacity(
                                            opacity: opacity,
                                            child: child,
                                          ),
                                          child: state.completedWidget,
                                        );
                                      }
                                      return null;
                                    },
                                  )
                                else
                                  Container(
                                    height: 180,
                                    color: cs.surfaceContainerHighest,
                                    child: const Center(
                                      child: Icon(
                                          Icons.image_not_supported_outlined),
                                    ),
                                  ),
                                if (isVideoOrUgoira)
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.55),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      color: Colors.white,
                                      size: 32,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => togglePostFavorite(context, ref, post),
                      icon: Icon(
                        isFav ? Icons.favorite : Icons.favorite_border,
                        size: 16,
                        color: isFav ? Colors.red : null,
                      ),
                      label: Text(T.favorites),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showCollectionPickerSheet(
                        context,
                        ref,
                        posts: [post.toPost()],
                      ),
                      icon: const Icon(
                        Icons.collections_bookmark_outlined,
                        size: 16,
                      ),
                      label: Text(T.collectionAssign),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _download(post),
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: Text(T.downloads),
                    ),
                    if (permalink.isNotEmpty)
                      IconButton.outlined(
                        tooltip: T.shareLink,
                        icon: const Icon(Icons.share_outlined, size: 18),
                        onPressed: () => Share.share(permalink),
                      ),
                    if (permalink.isNotEmpty)
                      IconButton.outlined(
                        tooltip: T.openInBrowser,
                        icon: const Icon(Icons.open_in_browser, size: 18),
                        onPressed: () => _openExternal(permalink),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                InspectorCollectionsStrip(post: post),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${T.rating}: ${post.rating.toUpperCase()}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ratingColor(post.rating),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${T.score}: ${post.score}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (post.width > 0 && post.height > 0)
                      Text(
                        '${post.width} × ${post.height}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
                if (post.tags.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    '${T.tags} (${post.tags.length})',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in post.tags.take(40))
                        Builder(builder: (_) {
                          final tr = tagDisplayMode == 'original'
                              ? null
                              : tagDict.translate(tag, localeCode: localeCode);
                          final label = tr == null
                              ? tag
                              : (tagDisplayMode == 'translated'
                                  ? tr
                                  : '$tag · $tr');
                          return ActionChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onTagTap == null
                                ? null
                                : () => widget.onTagTap!(tag),
                          );
                        }),
                    ],
                  ),
                ],
                if (supportsComments) ...[
                  const SizedBox(height: 12),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      T.commentsTitle,
                      style: theme.textTheme.labelLarge,
                    ),
                    onExpansionChanged: (expanded) {
                      if (!expanded || _commentsLoadedKey == key) return;
                      setState(() {
                        _commentsLoadedKey = key;
                        _commentsFuture = (mediaRepo as PostCommentsRepository)
                            .fetchComments(post.id);
                      });
                    },
                    children: [
                      if (_commentsFuture == null)
                        const SizedBox.shrink()
                      else
                        FutureBuilder<List<PostComment>>(
                          future: _commentsFuture,
                          builder: (context, snap) {
                            if (snap.connectionState ==
                                ConnectionState.waiting) {
                              return const Padding(
                                padding: EdgeInsets.all(12),
                                child: CircularProgressIndicator(strokeWidth: 2),
                              );
                            }
                            final comments = snap.data ?? const <PostComment>[];
                            if (comments.isEmpty) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  T.commentsEmpty,
                                  style: theme.textTheme.bodySmall,
                                ),
                              );
                            }
                            return Column(
                              children: [
                                for (final c in comments.take(10))
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      c.creator,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      c.plainText,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}
