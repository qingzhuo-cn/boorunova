// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/single_post_lookup.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_key_store.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_service.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/reverse_search_upload.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

/// 应用内以图搜图工作台（SauceNAO / Trace.moe / IQDB），匹配到 Booru 链接时可直接站内打开高清原帖。
class ReverseSearchPage extends ConsumerStatefulWidget {
  const ReverseSearchPage({
    super.key,
    this.initialPost,
    this.initialImagePath,
    this.initialEngine = ReverseSearchEngine.saucenao,
    this.cachedFileLookup,
  });

  final PostSummary? initialPost;
  final String? initialImagePath;
  final ReverseSearchEngine initialEngine;

  /// 可注入的磁盘缓存查询函数（默认使用 `extended_image` 的 `getCachedImageFile`）。
  final Future<File?> Function(String url)? cachedFileLookup;

  @override
  ConsumerState<ReverseSearchPage> createState() => _ReverseSearchPageState();
}

class _ReverseSearchPageState extends ConsumerState<ReverseSearchPage> {
  late ReverseSearchEngine _engine;
  Uint8List? _localBytes;
  String? _localFilename;
  String? _remoteUrl;
  bool _searching = false;
  bool _openingPost = false;
  Object? _error;
  List<ReverseSearchMatch> _matches = const [];
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _engine = widget.initialEngine;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrapInitialSource();
    });
  }

  @override
  void dispose() {
    _cancelToken?.cancel('disposed');
    super.dispose();
  }

  Future<void> _bootstrapInitialSource() async {
    // SauceNAO 官方限制匿名 JSON API：若未配置个人免费 Key，自动切到免 Key 即用的 IQDB
    if (_engine == ReverseSearchEngine.saucenao) {
      try {
        final key = await ref.read(reverseSearchKeyStoreProvider).readSauceNaoKey();
        if ((key == null || key.trim().isEmpty) && mounted) {
          setState(() => _engine = ReverseSearchEngine.iqdb);
        }
      } catch (_) {}
    }

    if (widget.initialImagePath != null &&
        widget.initialImagePath!.trim().isNotEmpty) {
      final file = File(widget.initialImagePath!.trim());
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        setState(() {
          _localBytes = bytes;
          _localFilename = file.uri.pathSegments.lastOrNull ?? 'photo.jpg';
          _remoteUrl = null;
        });
        await _runSearch();
        return;
      }
    }

    final post = widget.initialPost;
    if (post != null) {
      final url = mediaUrlOf(post);
      // 优先复用已缓存缩略图/预览图字节上传，绕过目标站防盗链或 Cloudflare
      final lookup = widget.cachedFileLookup ?? getCachedImageFile;
      final candidates = <String>{post.thumbnailUrl, post.sampleUrl, url};
      for (final cand in candidates) {
        if (cand.isEmpty) continue;
        try {
          final cached = await lookup(cand);
          if (cached != null && cached.existsSync()) {
            final bytes = await cached.readAsBytes();
            if (!mounted) return;
            setState(() {
              _localBytes = bytes;
              _localFilename = 'post_${post.id}.jpg';
              _remoteUrl = url;
            });
            await _runSearch();
            return;
          }
        } catch (_) {
          // 缓存路径不可用时静默退回按 URL 检索
        }
      }
      if (url.isNotEmpty && mounted) {
        setState(() => _remoteUrl = url);
        await _runSearch();
      }
    }
  }

  Future<void> _pickLocalPhoto() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty || !mounted) return;
    setState(() {
      _localBytes = bytes;
      _localFilename = file.name.isNotEmpty ? file.name : 'photo.jpg';
      _remoteUrl = null;
    });
    await _runSearch();
  }

  Future<void> _runSearch() async {
    ReverseSearchSource? source;
    if (_localBytes != null && _localBytes!.isNotEmpty) {
      source = ReverseSearchSource.bytes(
        bytes: _localBytes!,
        filename: _localFilename ?? 'query.png',
        imageUrl: _remoteUrl,
      );
    } else if (_remoteUrl != null && _remoteUrl!.isNotEmpty) {
      source = ReverseSearchSource.url(url: _remoteUrl!);
    }
    if (source == null) return;

    // IQDB / Trace.moe 直接使用第三方免费端，不扣减配额，防止新人找源撞付费墙
    final allowed = await EntitlementGate.checkReverseSearch(
      context,
      consumesQuota: _engine == ReverseSearchEngine.saucenao,
    );
    if (!allowed || !mounted) return;

    _cancelToken?.cancel('new search');
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _searching = true;
      _error = null;
      _matches = const [];
    });

    try {
      final results = await ref.read(reverseSearchServiceProvider).search(
            engine: _engine,
            source: source,
            cancelToken: token,
          );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _matches = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted || token.isCancelled) return;
      final friendly = (_engine == ReverseSearchEngine.saucenao &&
              (e is DioException && e.response?.statusCode == 403 ||
                  e.toString().toLowerCase().contains('anonymous') ||
                  e.toString().toLowerCase().contains('api key')))
          ? T.reverseSearchSauceNaoKeyRequired
          : e;
      setState(() {
        _error = friendly;
        _searching = false;
      });
    }
  }

  Future<void> _configureSauceNaoKey() async {
    final store = ref.read(reverseSearchKeyStoreProvider);
    final existing = await store.readSauceNaoKey();
    if (!mounted) return;
    final ctrl = TextEditingController(text: existing ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.reverseSauceNaoKeyTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              T.reverseSauceNaoKeyHint,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: T.apiKey,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(T.save),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    await store.writeSauceNaoKey(saved);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.saved)),
    );
  }

  Future<void> _openBooruTarget(BooruDeepLinkTarget target) async {
    if (_openingPost) return;
    setState(() => _openingPost = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lookup = SinglePostLookupService(
        registry: ref.read(booruRegistryProvider),
      );
      final result = await lookup.lookup(
        target: target,
        configuredServers: ref.read(userServerRepoProvider).getAll(),
        safeMode: ref.read(settingsProvider).safeMode,
      );
      if (!mounted) return;
      if (result.blockedBySafeMode) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.reverseSafeModeHidden)),
        );
        return;
      }
      final post = result.post;
      if (post == null) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.reversePostNotFound)),
        );
        return;
      }
      await context.push('/post/${post.id}/detail', extra: post);
    } finally {
      if (mounted) setState(() => _openingPost = false);
    }
  }

  Future<void> _addSiteFromTarget(BooruDeepLinkTarget target) async {
    final repo = ref.read(userServerRepoProvider);
    final rootUrl = BooruRegistry.normalizeRootBaseUrl(target.baseUrl);
    final host = Uri.tryParse(rootUrl)?.host ?? rootUrl;
    final isStreaming = target.inferredType == BooruType.kvs;
    if (!UserServerRepo.isBuiltInPresetUrl(rootUrl)) {
      final allowed = await EntitlementGate.checkAddCustomSite(
        context,
        isStreaming: isStreaming,
        currentCustomCount: isStreaming
            ? repo.countCustomStreamingServers()
            : repo.countCustomRegularServers(),
      );
      if (!allowed || !mounted) return;
    }
    final registry = ref.read(booruRegistryProvider);
    final probed = await registry.probeDetailed(rootUrl);
    final resolvedType = probed?.type ?? target.inferredType;
    final server = BooruServer.create(
      name: host,
      baseUrl: rootUrl,
      type: resolvedType,
    );
    await repo.saveImported(server);
    if (!mounted) return;
    ref.invalidate(userServerRepoProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.reverseSearchSiteAdded(host))),
    );
  }

  Future<void> _openExternal(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final servers = ref.watch(userServerRepoProvider).getAll();
    final hasSource =
        (_localBytes != null && _localBytes!.isNotEmpty) ||
            (_remoteUrl != null && _remoteUrl!.isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: Text(T.reverseWorkbenchTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.key_outlined),
            tooltip: T.reverseSauceNaoKeyTitle,
            onPressed: _configureSauceNaoKey,
          ),
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            tooltip: T.reversePickLocalPhoto,
            onPressed: _pickLocalPhoto,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                if (_localBytes != null && _localBytes!.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _localBytes!,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                    ),
                  )
                else if (_remoteUrl != null && _remoteUrl!.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ExtendedImage.network(
                      _remoteUrl!,
                      headers: widget.initialPost != null
                          ? mediaRequestHeaders(
                              widget.initialPost!,
                              ref.read(
                                mediaRepositoryProvider(
                                  widget.initialPost!.serverId,
                                ),
                              ),
                              _remoteUrl!,
                            )
                          : cloudflareHeadersForUrl(_remoteUrl!),
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      cache: true,
                      cacheWidth: 160,
                    ),
                  )
                else
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.image_search_outlined),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SegmentedButton<ReverseSearchEngine>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      segments: [
                        for (final eng in ReverseSearchEngine.values)
                          ButtonSegment(
                            value: eng,
                            label: Text(eng.label,
                                style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                      selected: {_engine},
                      onSelectionChanged: (sel) {
                        if (sel.isEmpty) return;
                        setState(() => _engine = sel.first);
                        if (hasSource) _runSearch();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_openingPost) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: !hasSource
                ? Center(
                    child: EmptyState(
                      icon: Icons.image_search_outlined,
                      title: T.reverseWorkbenchTitle,
                      hint: T.reversePickPrompt,
                      action: FilledButton.icon(
                        onPressed: _pickLocalPhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(T.reversePickLocalPhoto),
                      ),
                    ),
                  )
                : _searching
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: EmptyState(
                              icon: Icons.cloud_off,
                              title: T.somethingWentWrong,
                              hint: T.friendlyError(_error!),
                              action: OutlinedButton.icon(
                                onPressed: _runSearch,
                                icon: const Icon(Icons.refresh),
                                label: Text(T.retry),
                              ),
                            ),
                          )
                        : _matches.isEmpty
                            ? Center(
                                child: EmptyState(
                                  icon: Icons.search_off_rounded,
                                  title: T.reverseNoMatches,
                                  action: OutlinedButton.icon(
                                    onPressed: _runSearch,
                                    icon: const Icon(Icons.refresh),
                                    label: Text(T.retry),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 4, 12, 24),
                                itemCount: _matches.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final m = _matches[index];
                                  BooruDeepLinkTarget? deepTarget;
                                  for (final u in m.externalUrls) {
                                    final parsed = Uri.tryParse(u);
                                    if (parsed == null) continue;
                                    final hit = matchBooruPostUrlWithHeuristic(
                                      parsed,
                                      servers,
                                    );
                                    if (hit != null) {
                                      deepTarget = hit;
                                      break;
                                    }
                                  }
                                  final canQuickAdd = deepTarget != null &&
                                      deepTarget.matchedServerId == null;
                                  final quickAddHost = canQuickAdd
                                      ? (Uri.tryParse(deepTarget.baseUrl)
                                              ?.host ??
                                          deepTarget.baseUrl)
                                      : null;
                                  return _MatchCard(
                                    match: m,
                                    deepTarget: deepTarget,
                                    onOpenInApp: deepTarget != null
                                        ? () => _openBooruTarget(deepTarget!)
                                        : null,
                                    onAddSite: canQuickAdd
                                        ? () => _addSiteFromTarget(deepTarget!)
                                        : null,
                                    addSiteHost: quickAddHost,
                                    onOpenExternal: m.externalUrls.isNotEmpty
                                        ? () =>
                                            _openExternal(m.externalUrls.first)
                                        : null,
                                  );
                                },
                              ),
          ),
        ],
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({
    required this.match,
    required this.deepTarget,
    required this.onOpenInApp,
    this.onAddSite,
    this.addSiteHost,
    required this.onOpenExternal,
  });

  final ReverseSearchMatch match;
  final BooruDeepLinkTarget? deepTarget;
  final VoidCallback? onOpenInApp;
  final VoidCallback? onAddSite;
  final String? addSiteHost;
  final VoidCallback? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final simColor = match.similarity >= 80
        ? Colors.green
        : (match.similarity >= 55 ? Colors.orange : theme.colorScheme.outline);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 72,
                height: 72,
                child: match.thumbnailUrl != null &&
                        match.thumbnailUrl!.isNotEmpty
                    ? ExtendedImage.network(
                        match.thumbnailUrl!,
                        fit: BoxFit.cover,
                        cache: true,
                        cacheWidth: 200,
                        loadStateChanged: (s) =>
                            s.extendedImageLoadState == LoadState.completed
                                ? s.completedWidget
                                : ColoredBox(
                                    color: theme
                                        .colorScheme.surfaceContainerHighest,
                                    child: const Icon(Icons.image_outlined),
                                  ),
                      )
                    : ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: simColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${match.similarity.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: simColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          match.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (match.author != null && match.author!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      match.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                  if (match.sourceInfo != null &&
                      match.sourceInfo!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      match.sourceInfo!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (onOpenInApp != null)
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: onOpenInApp,
                          icon: const Icon(Icons.open_in_new_rounded, size: 14),
                          label: Text(
                            T.reverseOpenInApp,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      if (onAddSite != null && addSiteHost != null)
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: onAddSite,
                          icon: const Icon(Icons.add_circle_outline, size: 14),
                          label: Text(
                            T.reverseSearchAddSite(addSiteHost!),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      if (onOpenExternal != null)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: onOpenExternal,
                          icon: const Icon(Icons.public, size: 14),
                          label: Text(
                            T.reverseOpenExternal,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
