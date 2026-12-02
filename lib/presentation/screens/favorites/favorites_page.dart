// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/data/repository/favorites/smart_favorite_rules_repo.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_export.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_filters.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/batch_download_action.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/post_quick_actions.dart';
import 'package:boorunova/presentation/widgets/common/rating_badge.dart';
import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:boorunova/presentation/widgets/favorites/favorite_dedup_sheet.dart';
import 'package:boorunova/presentation/widgets/favorites/smart_rule_editor_sheet.dart';
import 'package:boorunova/presentation/widgets/media/post_inspector_pane.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage>
    with SelectionModeMixin<FavoritesPage> {
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<BooruPost?> _inspectedPost = ValueNotifier<BooruPost?>(null);
  Timer? _searchDebounce;
  String _query = '';
  String? _rating;
  String? _activeCollectionId;
  String? _activeSmartRuleId;
  SmartFavoriteFolder _smartFolder = SmartFavoriteFolder.all;
  FavoriteSortMode _sortMode = FavoriteSortMode.newest;
  int _randomSeed = 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _inspectedPost.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value, int totalCount) {
    _searchDebounce?.cancel();
    if (value.isEmpty || totalCount < 500) {
      if (_query != value) setState(() => _query = value);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted || _query == value) return;
      setState(() => _query = value);
    });
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _query = '';
      _rating = null;
      _activeCollectionId = null;
      _activeSmartRuleId = null;
      _smartFolder = SmartFavoriteFolder.all;
      _searching = false;
    });
  }

  Future<void> _manageSmartRule(SmartFavoriteRule rule) async {
    final repo = ref.read(smartFavoriteRulesRepoProvider);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(T.smartRuleEditTitle),
              onTap: () async {
                Navigator.of(ctx).pop();
                final edited = await showSmartRuleEditorSheet(
                  context,
                  existing: rule,
                );
                if (edited == null || !mounted) return;
                await repo.upsert(edited);
                ref.invalidate(smartFavoriteRulesRepoProvider);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(T.smartRuleDelete),
              onTap: () async {
                Navigator.of(ctx).pop();
                await repo.delete(rule.id);
                ref.invalidate(smartFavoriteRulesRepoProvider);
                if (mounted && _activeSmartRuleId == rule.id) {
                  setState(() => _activeSmartRuleId = null);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  String _keyOf(BooruPost post) => postKeyOf(PostSummary.fromBooruPost(post));

  Future<void> _assignSelectedToCollections(List<BooruPost> posts) async {
    final selected = posts
        .where((p) =>
            selectedKeys.contains(postKeyOf(PostSummary.fromBooruPost(p))))
        .toList(growable: false);
    if (selected.isEmpty) return;
    await showCollectionPickerSheet(context, ref, posts: selected);
    if (mounted) exitSelection();
  }

  Future<void> _removeSelectedFromCurrentCollection(
    List<BooruPost> posts,
  ) async {
    final cid = _activeCollectionId;
    if (cid == null) return;
    final selected = posts
        .where((p) =>
            selectedKeys.contains(postKeyOf(PostSummary.fromBooruPost(p))))
        .toList(growable: false);
    if (selected.isEmpty) return;
    final keys = selected
        .map((p) => favoriteCollectionPostKey(p.id, p.serverId))
        .toList(growable: false);
    await ref.read(favoriteCollectionsRepoProvider).removePosts(cid, keys);
    ref.invalidate(favoriteCollectionsRepoProvider);
    if (!mounted) return;
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.collectionUpdated)),
    );
  }

  Future<void> _manageCollection(FavoriteCollection collection) async {
    final repo = ref.read(favoriteCollectionsRepoProvider);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(T.collectionRename),
              onTap: () async {
                Navigator.of(ctx).pop();
                final next = await showCollectionNameDialog(
                  context,
                  initialName: collection.name,
                  isRename: true,
                );
                if (next == null || !mounted) return;
                await repo.rename(collection.id, next);
                ref.invalidate(favoriteCollectionsRepoProvider);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(T.collectionDelete),
              subtitle: Text(
                T.collectionDeleteHint,
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                await repo.delete(collection.id);
                ref.invalidate(favoriteCollectionsRepoProvider);
                if (mounted && _activeCollectionId == collection.id) {
                  setState(() => _activeCollectionId = null);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _removeSelected(List<BooruPost> posts) async {
    final repo = ref.read(userFavoritesRepoProvider);
    final selected = posts
        .where((p) =>
            selectedKeys.contains(postKeyOf(PostSummary.fromBooruPost(p))))
        .toList(growable: false);
    if (selected.isEmpty) return;
    await repo.removeAll(selected);
    await ref.read(favoriteCollectionsRepoProvider).removePostsFromAll(
          selected.map((p) => favoriteCollectionPostKey(p.id, p.serverId)),
        );
    ref.invalidate(userFavoritesRepoProvider);
    ref.invalidate(favoriteCollectionsRepoProvider);
    if (!mounted) return;
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.favoritesRemoved(selected.length))),
    );
  }

  Future<void> _downloadSelected(List<BooruPost> posts) async {
    final selected = posts
        .where((p) =>
            selectedKeys.contains(postKeyOf(PostSummary.fromBooruPost(p))))
        .toList(growable: false);
    if (selected.isEmpty) return;
    await downloadPostsBatch(
      context: context,
      ref: ref,
      posts: selected.map(PostSummary.fromBooruPost).toList(growable: false),
    );
  }

  Future<void> _importFavorites() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    try {
      final source = file.bytes != null
          ? utf8.decode(file.bytes!)
          : await File(file.path!).readAsString();
      final imported = parseFavoritesExport(source);
      final repo = ref.read(userFavoritesRepoProvider);
      final existing = repo.getAll();
      final merged = mergeFavoriteImports(existing, imported);
      final added = merged.length - existing.length;
      if (added > 0) {
        await repo.saveAll(merged);
        ref.invalidate(userFavoritesRepoProvider);
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            added > 0 ? T.importedFavorites(added) : T.noNewFavorites,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(T.importFavoritesFailed)),
      );
    }
  }

  Future<void> _showBatchShare(List<BooruPost> posts) async {
    final selected = posts
        .where((p) =>
            selectedKeys.contains(postKeyOf(PostSummary.fromBooruPost(p))))
        .toList(growable: false);
    if (selected.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(T.shareLinks),
              onTap: () {
                Navigator.of(ctx).pop();
                Share.share(favoriteShareText(selected));
              },
            ),
            ListTile(
              leading: const Icon(Icons.data_object),
              title: Text(T.exportJson),
              onTap: () async {
                Navigator.of(ctx).pop();
                final dir = await getTemporaryDirectory();
                final file = File(
                  '${dir.path}/boorunova_favorites_'
                  '${DateTime.now().millisecondsSinceEpoch}.json',
                );
                await file.writeAsString(favoritesExportJson(selected));
                await Share.shareXFiles([XFile(file.path)]);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(userFavoritesRepoProvider);
    final collectionsRepo = ref.watch(favoriteCollectionsRepoProvider);
    final smartRulesRepo = ref.watch(smartFavoriteRulesRepoProvider);
    final favorites = repo.getAll();
    final collections = collectionsRepo.getAll();
    final smartRules = smartRulesRepo.getAll();
    final activeCollection = _activeCollectionId == null
        ? null
        : collections.where((c) => c.id == _activeCollectionId).firstOrNull;
    final activeSmartRule = _activeSmartRuleId == null
        ? null
        : smartRules.where((r) => r.id == _activeSmartRuleId).firstOrNull;
    final effectiveSmartFolder =
        activeCollection == null && activeSmartRule == null
            ? _smartFolder
            : SmartFavoriteFolder.all;
    final downloadedKeys = (activeSmartRule?.downloadedOnly ?? false)
        ? ref
            .read(userDownloadsRepoProvider)
            .getAll()
            .map((d) => '${d.serverId}|${d.postId}')
            .toSet()
        : const <String>{};
    final filteredRaw = repo.searchIndexed(
      query: _query,
      rating: _rating,
      collectionPostKeys: activeCollection?.postKeys.toSet(),
      predicate: activeSmartRule != null
          ? (p) => matchesSmartRule(
                p,
                activeSmartRule,
                downloadedKeys: downloadedKeys,
              )
          : effectiveSmartFolder == SmartFavoriteFolder.all
              ? null
              : (p) => matchesSmartFavoriteFolder(p, effectiveSmartFolder),
    );
    final filtered = sortFavorites(
      filteredRaw,
      _sortMode,
      randomSeed: _randomSeed,
    );
    // 收藏与首页/探索/图集共用同一套瀑布流：此前是写死的正方形 GridView，
    // 列数、圆角、语义与长按快捷菜单都和别的列表不一致。
    final gallery =
        filtered.map(PostSummary.fromBooruPost).toList(growable: false);
    final masterDetailSplit = ref.watch(
      settingsProvider.select((s) => s.masterDetailSplit),
    );
    final showSplit = favorites.isNotEmpty &&
        useMasterDetailLayout(
          width: MediaQuery.sizeOf(context).width,
          enabled: masterDetailSplit,
        );

    return Scaffold(
      appBar: AppBar(
        title: selectionMode
            ? SelectionCountTitle(count: selectedKeys.length)
            : _searching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: T.searchHint,
                      border: InputBorder.none,
                    ),
                    onChanged: (value) =>
                        _onSearchChanged(value, favorites.length),
                  )
                : Text(
                    activeCollection?.name ??
                        activeSmartRule?.name ??
                        T.favorites,
                  ),
        actions: selectionMode
            ? [
                SelectionActionBar(
                  onSelectAll: () => selectAllKeys(filtered.map(_keyOf)),
                  onClose: exitSelection,
                  actions: [
                    SelectionActionButton(
                      icon: Icons.collections_bookmark_outlined,
                      tooltip: T.collectionAssign,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _assignSelectedToCollections(filtered),
                    ),
                    if (activeCollection != null)
                      SelectionActionButton(
                        icon: Icons.folder_off_outlined,
                        tooltip: T.collectionRemoveFromCurrent,
                        onPressed: selectedKeys.isEmpty
                            ? null
                            : () =>
                                _removeSelectedFromCurrentCollection(filtered),
                      ),
                    SelectionActionButton(
                      icon: Icons.download_outlined,
                      tooltip: T.downloadSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _downloadSelected(filtered),
                    ),
                    if (configuredHydrusServers(ref).isNotEmpty)
                      SelectionActionButton(
                        icon: Icons.send_rounded,
                        tooltip: T.pushBatchToHydrus,
                        onPressed: selectedKeys.isEmpty
                            ? null
                            : () => _pushHydrusSelected(filtered),
                      ),
                    SelectionActionButton(
                      icon: Icons.ios_share,
                      tooltip: T.batchShare,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _showBatchShare(filtered),
                    ),
                    SelectionActionButton(
                      icon: Icons.favorite_border,
                      tooltip: T.actionRemoveFavorite,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _removeSelected(filtered),
                    ),
                  ],
                ),
              ]
            : [
                if (_searching)
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: T.cancel,
                    onPressed: _clearFilters,
                  )
                else
                  IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: T.searchAction,
                    onPressed: () => setState(() => _searching = true),
                  ),
                IconButton(
                  icon: const Icon(Icons.checklist),
                  tooltip: T.actionSelect,
                  onPressed: () => setState(() => selectionMode = true),
                ),
                if (favorites.length >= 2)
                  IconButton(
                    icon: const Icon(Icons.auto_awesome_motion_outlined),
                    tooltip: T.favoritesFindDuplicates,
                    onPressed: () =>
                        showFavoriteDuplicatesSheet(context, ref, favorites),
                  ),
                IconButton(
                  icon: const Icon(Icons.insights_outlined),
                  tooltip: T.libraryInsightsTitle,
                  onPressed: () => context.push('/favorites/insights'),
                ),
                PopupMenuButton<FavoriteSortMode>(
                  icon: Icon(
                    Icons.sort,
                    color: _sortMode == FavoriteSortMode.newest
                        ? null
                        : Theme.of(context).colorScheme.primary,
                  ),
                  tooltip: T.favoriteSortLabel,
                  onSelected: (mode) => setState(() {
                    _sortMode = mode;
                    if (mode == FavoriteSortMode.random) {
                      _randomSeed = DateTime.now().millisecondsSinceEpoch;
                    }
                  }),
                  itemBuilder: (_) => [
                    for (final (label, mode) in [
                      (T.sortNewest, FavoriteSortMode.newest),
                      (T.sortOldest, FavoriteSortMode.oldest),
                      (T.sortScoreDesc, FavoriteSortMode.scoreDesc),
                      (T.sortResolutionDesc, FavoriteSortMode.resolutionDesc),
                      (T.sortRandom, FavoriteSortMode.random),
                    ])
                      PopupMenuItem(
                        value: mode,
                        child: Row(
                          children: [
                            if (_sortMode == mode)
                              const Icon(Icons.check, size: 16)
                            else
                              const SizedBox(width: 16),
                            const SizedBox(width: 8),
                            Text(label, style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.file_open_outlined),
                  tooltip: T.importFavorites,
                  onPressed: _importFavorites,
                ),
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.filter_alt,
                    color: _rating == null
                        ? null
                        : Theme.of(context).colorScheme.primary,
                  ),
                  tooltip: T.rating,
                  onSelected: (value) => setState(() {
                    _rating = value == 'all' ? null : value;
                  }),
                  itemBuilder: (_) => [
                    for (final (label, value) in [
                      (T.all, 'all'),
                      (T.safe, 's'),
                      (T.questionable, 'q'),
                      (T.explicit, 'e'),
                    ])
                      PopupMenuItem(
                        value: value,
                        child: Row(
                          children: [
                            if ((_rating ?? 'all') == value)
                              const Icon(Icons.check, size: 16)
                            else
                              const SizedBox(width: 16),
                            const SizedBox(width: 8),
                            Text(label, style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
      ),
      body: favorites.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.favorite_border,
                      size: 64,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withOpacity(0.3)),
                  const SizedBox(height: 16),
                  Text(
                    T.noFavoritesYet,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withOpacity(0.5),
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    T.tapHeartToSave,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withOpacity(0.3),
                        ),
                  ),
                ],
              ),
            )
          : MasterDetailScaffold(
              showDetailPane: showSplit,
              selectionListenable: _inspectedPost,
              onDismissDetail: () => _inspectedPost.value = null,
              detailBuilder: (_) => ValueListenableBuilder<BooruPost?>(
                valueListenable: _inspectedPost,
                builder: (ctx, inspected, _) {
                  final summary = inspected == null
                      ? null
                      : PostSummary.fromBooruPost(inspected);
                  final idx = inspected == null
                      ? -1
                      : filtered.indexWhere(
                          (p) => _keyOf(p) == _keyOf(inspected),
                        );
                  return PostInspectorPane(
                    post: summary,
                    onOpenViewer: summary == null
                        ? null
                        : () => context.push(
                              '/post/${summary.id}',
                              extra: <String, dynamic>{
                                'posts': idx >= 0
                                    ? gallery
                                    : <PostSummary>[summary],
                                'initialIndex': idx >= 0 ? idx : 0,
                              },
                            ),
                    onClose: summary == null
                        ? null
                        : () => _inspectedPost.value = null,
                    onTagTap: (tag) {
                      _searchController.text = tag;
                      setState(() {
                        _searching = true;
                        _query = tag;
                      });
                    },
                  );
                },
              ),
              master: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            '${T.collectionAll} (${favorites.length})',
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          selected: activeCollection == null &&
                              activeSmartRule == null &&
                              _smartFolder == SmartFavoriteFolder.all,
                          onSelected: (_) => setState(() {
                            _activeCollectionId = null;
                            _activeSmartRuleId = null;
                            _smartFolder = SmartFavoriteFolder.all;
                          }),
                        ),
                      ),
                      for (final (folder, label) in [
                        (SmartFavoriteFolder.portraitHd, T.collectionPortrait),
                        (
                          SmartFavoriteFolder.landscapeHd,
                          T.collectionLandscape,
                        ),
                        (SmartFavoriteFolder.videos, T.collectionVideos),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: activeCollection == null &&
                                activeSmartRule == null &&
                                _smartFolder == folder,
                            onSelected: (_) => setState(() {
                              _activeCollectionId = null;
                              _activeSmartRuleId = null;
                              _smartFolder = folder;
                            }),
                          ),
                        ),
                      for (final rule in smartRules)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            onLongPress: () => _manageSmartRule(rule),
                            child: ChoiceChip(
                              avatar: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 15,
                              ),
                              label: Text(
                                rule.name,
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: activeSmartRule?.id == rule.id,
                              onSelected: (_) => setState(() {
                                _activeCollectionId = null;
                                _activeSmartRuleId = rule.id;
                                _smartFolder = SmartFavoriteFolder.all;
                              }),
                            ),
                          ),
                        ),
                      for (final col in collections)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            onLongPress: () => _manageCollection(col),
                            child: ChoiceChip(
                              avatar: const Icon(
                                Icons.folder_outlined,
                                size: 15,
                              ),
                              label: Text(
                                '${col.name} (${col.postKeys.length})',
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: activeCollection?.id == col.id,
                              onSelected: (_) => setState(() {
                                _activeCollectionId = col.id;
                                _activeSmartRuleId = null;
                                _smartFolder = SmartFavoriteFolder.all;
                              }),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          avatar: const Icon(Icons.auto_awesome, size: 15),
                          label: Text(
                            T.smartRuleCreateChip,
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            final rule = await showSmartRuleEditorSheet(context);
                            if (rule == null || !mounted) return;
                            await smartRulesRepo.upsert(rule);
                            if (!mounted) return;
                            ref.invalidate(smartFavoriteRulesRepoProvider);
                            setState(() {
                              _activeCollectionId = null;
                              _activeSmartRuleId = rule.id;
                              _smartFolder = SmartFavoriteFolder.all;
                            });
                          },
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 15),
                        label: Text(
                          T.collectionCreate,
                          style: const TextStyle(fontSize: 12),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          final name = await showCollectionNameDialog(context);
                          if (name == null || !mounted) return;
                          final created = await collectionsRepo.create(name);
                          if (created != null && mounted) {
                            ref.invalidate(favoriteCollectionsRepoProvider);
                            setState(() {
                              _activeCollectionId = created.id;
                              _activeSmartRuleId = null;
                              _smartFolder = SmartFavoriteFolder.all;
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: EmptyState(
                            icon: Icons.search_off,
                            title: T.noFavoriteMatch,
                            action: TextButton(
                              onPressed: _clearFilters,
                              child: Text(T.clearFilters),
                            ),
                          ),
                        )
                      : CustomScrollView(
                          cacheExtent: kTimelineCacheExtent,
                          key: favoritesScrollStorageKey,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                              sliver: Timeline(
                                posts: gallery,
                                selectionMode: selectionMode,
                                selectedIds: selectedKeys,
                                onSelectionToggle: (index) =>
                                    toggleSelection(_keyOf(filtered[index])),
                                onPostTap: (index) {
                                  if (showSplit && !selectionMode) {
                                    final current = _inspectedPost.value;
                                    final next = filtered[index];
                                    if (current != null &&
                                        _keyOf(current) == _keyOf(next)) {
                                      context.push(
                                        '/post/${next.id}',
                                        extra: <String, dynamic>{
                                          'posts': gallery,
                                          'initialIndex': index,
                                        },
                                      );
                                    } else {
                                      _inspectedPost.value = next;
                                    }
                                    return;
                                  }
                                  _showDetail(
                                    context,
                                    ref,
                                    filtered[index],
                                    index,
                                    gallery,
                                  );
                                },
                                onLongPress: (index) => showPostQuickActions(
                                  context,
                                  ref,
                                  post: gallery[index],
                                  onSelect: () =>
                                      enterSelection(_keyOf(filtered[index])),
                                ),
                                onSecondaryTap: (index, _) => showPostQuickActions(
                                  context,
                                  ref,
                                  post: gallery[index],
                                  onSelect: () =>
                                      enterSelection(_keyOf(filtered[index])),
                                ),
                                onFavorite: (index) => togglePostFavorite(
                                  context,
                                  ref,
                                  gallery[index],
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
    );
  }

  Future<void> _pushHydrusSelected(List<BooruPost> filtered) async {
    final selected = filtered
        .where((p) => selectedKeys.contains(_keyOf(p)))
        .map(PostSummary.fromBooruPost)
        .toList(growable: false);
    if (selected.isEmpty) return;
    await pushPostsToHydrusBatch(context, ref, selected);
    if (mounted) exitSelection();
  }

  void _showDetail(
    BuildContext context,
    WidgetRef ref,
    BooruPost post,
    int index,
    List<PostSummary> gallery,
  ) {
    final repo = ref.read(userFavoritesRepoProvider);
    showModalBottomSheet(
      context: context,
      builder: (ctx) => _FavoriteDetailSheet(
        post: post,
        repo: repo,
        gallery: gallery,
        initialIndex: index,
      ),
    );
  }
}

class _FavoriteDetailSheet extends ConsumerWidget {
  const _FavoriteDetailSheet({
    required this.post,
    required this.repo,
    required this.gallery,
    required this.initialIndex,
  });

  final BooruPost post;
  final UserFavoritesRepo repo;

  /// 当前收藏的完整列表与这条记录的下标。
  ///
  /// 弹层的「查看大图」要带着它们进查看器；此前收藏只有这个弹层，
  /// 既没有查看器入口，进了也只能看到单帖。
  final List<PostSummary> gallery;
  final int initialIndex;

  /// 打开全屏查看器，沿用整份收藏作为画廊，保留当前所在位置。
  void _openViewer(BuildContext context) {
    // 先取 GoRouter 再关弹层：pop 之后这个 context 已失效，
    // 不能再用 context.push。
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    final posts = gallery.isEmpty
        ? <PostSummary>[PostSummary.fromBooruPost(post)]
        : gallery;
    router.push('/post/${post.id}', extra: <String, dynamic>{
      'posts': posts,
      'initialIndex': gallery.isEmpty ? 0 : initialIndex,
    });
  }

  /// 从收藏弹层直接下载。与查看器里的单图下载保持同一套四态提示，
  /// 避免「已保存过 / 相册记录失败 / 无权限 / 失败」在收藏入口被压成一句。
  Future<void> _download(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final settings = ref.read(settingsProvider);
    final prefs = ref.read(userServerRepoProvider).preferencesOf(post.serverId);
    final summary = PostSummary.fromBooruPost(post);
    final repository = ref.read(mediaRepositoryProvider(post.serverId));
    final url = await resolveDownloadUrl(
      summary,
      repository,
      preferSample: downloadQualityFor(settings, prefs) == 'sample',
    );
    if (url.isEmpty) return;
    final serverName =
        ref.read(userServerRepoProvider).getById(post.serverId)?.name ?? '';
    final result = await ImageDownloader.downloadImage(
      url,
      postId: post.id,
      namespace: post.serverId,
      headers: mediaRequestHeaders(summary, repository, url),
      width: post.width,
      height: post.height,
      downloadPath: settings.downloadPath,
      downloadSubdir: prefs.downloadSubdir,
      filenameTemplate: settings.downloadFilenameTemplate,
      templateContext: downloadTemplateContextFor(summary, siteName: serverName),
      tagSidecar: settings.downloadTagSidecar,
    );
    messenger.showSnackBar(
      SnackBar(content: Text(downloadResultMessage(result))),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFav = repo.isFavorite(post.id, serverId: post.serverId);
    // 大图预览也要守「预览画质」：这里此前自己写了 sample 优先，于是站点/
    // 全局设成「预览用原图」时，收藏弹层成了唯一不生效的地方。
    final previewPrefs =
        ref.watch(userServerRepoProvider).preferencesOf(post.serverId);
    final previewUrl = previewUrlOf(
      PostSummary.fromBooruPost(post),
      preferOriginal: previewQualityFor(
            ref.watch(settingsProvider),
            previewPrefs,
          ) ==
          'original',
    );
    // 弹层预览宽度就是屏幕宽度减左右 padding；不按原图解码，避免竖图
    // 在低内存设备上点开即 OOM。
    final previewDecodeWidth = imageDecodeWidth(
      logicalWidth: MediaQuery.sizeOf(context).width - 32,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withOpacity(0.3),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AspectRatio(
              aspectRatio: post.aspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CachedBooruImage(
                  url: previewUrl,
                  headers: mediaRequestHeaders(
                    PostSummary.fromBooruPost(post),
                    ref.read(mediaRepositoryProvider(post.serverId)),
                    previewUrl,
                  ),
                  cacheWidth: previewDecodeWidth,
                  fit: BoxFit.contain,
                  errorBuilder: (_) => Container(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: const Center(child: Icon(Icons.broken_image)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('${T.rating}: ${post.rating.toUpperCase()}',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: ratingColor(post.rating))),
                const SizedBox(width: 16),
                Text('${T.score}: ${post.score}',
                    style: Theme.of(context).textTheme.bodyMedium),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    isFav ? Icons.favorite : Icons.favorite_border,
                    color: isFav ? Colors.red : null,
                  ),
                  tooltip: T.favorites,
                  onPressed: () async {
                    await togglePostFavorite(
                      context,
                      ref,
                      PostSummary.fromBooruPost(post),
                    );
                    if (!context.mounted) return;
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    // 修复前收藏只有这个弹层：看完小图只能关掉，没有进入
                    // 全屏查看器的入口。现在带着整份收藏进查看器，可直接翻页。
                    onPressed: () => _openViewer(context),
                    icon: const Icon(Icons.open_in_full, size: 18),
                    label: Text(T.openFullViewer),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _download(context, ref),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text(T.downloads),
                  ),
                ),
              ],
            ),
            if (post.tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(T.tags, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: post.tags.take(20).map((tag) {
                  return Chip(
                    label: Text(tag, style: const TextStyle(fontSize: 11)),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
