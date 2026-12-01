// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/analytics/library_insights.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/tag_suggestions.dart';
import 'package:boorunova/presentation/provider/booru/trending_tags.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/search/query_builder_sheet.dart';
import 'package:boorunova/presentation/screens/search/search_history_labels.dart';
import 'package:boorunova/presentation/screens/search/search_submission.dart';
import 'package:boorunova/presentation/screens/search/tag_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery = ''});

  /// 进入搜索页时预填的查询词，用于在已有搜索基础上编辑。
  final String initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounce;
  String _lastQuery = '';
  String _sort = '';
  String? _rating;

  List<String> _currentSuggestions = const [];
  int _selectedSuggestion = -1;

  // 标签随当前语言在 build 时求值，因此不能是编译期常量。
  List<(String, String)> get _sortOptions => [
        (T.sortRelevance, ''),
        (T.sortScore, 'order:score'),
        (T.sortDate, 'order:date'),
        (T.sortRating, 'order:rating'),
      ];
  List<(String, String?)> get _ratingOptions => [
        // 用哨兵而不是 null：「全部」= 显式不过滤（见 kRatingAny）
        (T.all, kRatingAny),
        (T.safe, 's'),
        (T.questionable, 'q'),
        (T.explicit, 'e'),
      ];

  @override
  void initState() {
    super.initState();
    _focusNode.onKeyEvent = _handleSearchKey;
    if (widget.initialQuery.isNotEmpty) {
      _controller.text = widget.initialQuery;
      _lastQuery = widget.initialQuery;
      // 光标移到末尾，方便继续编辑
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: widget.initialQuery.length),
      );
    }
    // 站点默认排序（§6.4）：打开页面时预选它。
    //
    // 用 read 而不是 watch，且只在这里取一次：这是「打开时的一次性初值」，
    // 用户在页内改了排序不该被站点偏好覆盖回去。
    _sort = effectiveSortForServer(
      preferences: ref
          .read(userServerRepoProvider)
          .preferencesOf(ref.read(booruPageStateProvider).serverId),
      current: _sort,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    // 无痕浏览期间不写搜索历史；常规模式带完整上下文存储。
    if (!ref.read(settingsProvider).incognitoMode) {
      ref.read(searchHistoryRepoProvider).add(
            q,
            sort: _sort,
            rating: _rating,
            serverId: ref.read(booruPageStateProvider).serverId ?? '',
          );
    }
    final parts = <String>[
      if (q.isNotEmpty) q,
      if (_sort.isNotEmpty) _sort,
    ];
    // 评级不再拼成 `rating:<短码>` 标签：那样会绕过引擎映射，在
    // gelbooru/rule34/safebooru 上筛出空列表（实测 rating:s → 0 条）。
    // 改为结构化回传，由 BooruQuery.rating 走各引擎自己的映射。
    context.pop<SearchSubmission>(
      (query: parts.join(' ').trim(), rating: _rating),
    );
  }

  /// 提交一条保存的查询：query 已含排序元标签，评级按结构化短码回传；同时清除未读角标。
  void _submitSaved(SavedSearch entry) {
    if (entry.unreadCount > 0) {
      ref.read(savedSearchRepoProvider).markAsRead(entry.id);
      ref.invalidate(savedSearchRepoProvider);
    }
    if (!ref.read(settingsProvider).incognitoMode) {
      ref.read(searchHistoryRepoProvider).add(
            entry.query,
            rating: entry.rating,
            serverId: entry.serverId,
          );
    }
    context.pop<SearchSubmission>((query: entry.query, rating: entry.rating));
  }

  /// 从搜索历史重跑：恢复当初的排序与评级，并刷新这条记录的最近使用时间。
  void _submitHistory(SearchHistoryEntry entry) {
    if (!ref.read(settingsProvider).incognitoMode) {
      ref.read(searchHistoryRepoProvider).add(
            entry.query,
            sort: entry.sort,
            rating: entry.rating,
            serverId: entry.serverId,
          );
    }
    context.pop<SearchSubmission>(
      (query: searchHistoryQuery(entry), rating: entry.rating),
    );
  }

  /// 收藏当前查询（名称可改，默认用查询串，并可选择加入关注订阅流）。
  Future<void> _saveCurrentQuery() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    final query = [
      raw,
      if (_sort.isNotEmpty) _sort,
    ].join(' ').trim();
    final saved = await showDialog<({String name, bool subscribed})>(
      context: context,
      builder: (ctx) => _SaveSearchDialog(initial: query),
    );
    if (saved == null || !mounted) return;
    final serverId =
        ref.read(booruPageStateProvider.select((s) => s.serverId ?? ''));
    await ref.read(savedSearchRepoProvider).save(SavedSearch.create(
          name: saved.name,
          query: query,
          rating: _rating,
          serverId: serverId,
          subscribed: saved.subscribed,
        ));
    if (!mounted) return;
    ref.invalidate(savedSearchRepoProvider);
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved.subscribed ? T.watchlistSubscribedToast : T.savedSearchSaved,
        ),
      ),
    );
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _selectedSuggestion = -1;
    final q = value.trim();
    if (q.isEmpty) {
      setState(() => _lastQuery = '');
      return;
    }
    // 立即重建一次：清除按钮的显隐（第 134 行读 _controller.text）和底部
    // 「搜索「xxx」」按钮文案都直接依赖 controller 内容，而 controller
    // 变化本身不会触发重建。修复前它们要等 300ms debounce 到期才刷新，
    // 用户快速输入/删除时会看到按钮文案和清除图标明显滞后。
    // 注意：这里只做 O(1) 的局部重建，_lastQuery（驱动标签建议网络请求）
    // 仍然走 debounce，避免每个按键都打一次接口。
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _lastQuery = q);
    });
  }

  KeyEventResult _handleSearchKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _currentSuggestions.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _selectedSuggestion = moveSuggestionIndex(
          _selectedSuggestion,
          _currentSuggestions.length,
          down: true,
        );
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _selectedSuggestion = moveSuggestionIndex(
          _selectedSuggestion,
          _currentSuggestions.length,
          down: false,
        );
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab && _selectedSuggestion >= 0) {
      _insertSuggestion(_currentSuggestions[_selectedSuggestion]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 点建议：插入到当前光标而不是立刻提交，方便组合多个标签。
  void _insertSuggestion(String tag) {
    final result = insertTagAtCursor(
      text: _controller.text,
      selection: _controller.selection,
      tag: tag,
    );
    _controller.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursorOffset),
    );
    _onChanged(result.text);
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searchHistory = ref.watch(searchHistoryRepoProvider).getEntries();
    final savedSearches = ref.watch(savedSearchRepoProvider).getAll();
    final serverId =
        ref.watch(booruPageStateProvider.select((s) => s.serverId ?? ''));
    final suggestions = _lastQuery.isNotEmpty
        ? ref.watch(
            tagSuggestionProvider((serverId: serverId, query: _lastQuery)))
        : const AsyncData<List<String>>([]);
    final trendingAsync = ref.watch(trendingTagsProvider);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: T.backAction,
              onPressed: () => context.pop(),
            ),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                decoration: InputDecoration(
                  hintText: T.searchTagHint,
                  border: InputBorder.none,
                  isDense: true,
                ),
                textInputAction: TextInputAction.search,
                onChanged: _onChanged,
                onSubmitted: _submit,
              ),
            ),
            if (_controller.text.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.clear),
                tooltip: T.clear,
                onPressed: () {
                  _controller.clear();
                  _onChanged('');
                },
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.image_search_outlined),
            tooltip: T.reverseWorkbenchTitle,
            onPressed: () => context.push('/reverse-search'),
          ),
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: T.queryBuilderTitle,
            onPressed: () async {
              final compiled = await showQueryBuilderSheet(
                context,
                initialQuery: _controller.text,
              );
              if (compiled == null || !mounted) return;
              _controller.value = TextEditingValue(
                text: compiled,
                selection: TextSelection.collapsed(offset: compiled.length),
              );
              _onChanged(compiled);
            },
          ),
          if (ref.watch(userServerRepoProvider).getAll().length >= 2)
            IconButton(
              icon: const Icon(Icons.hub_outlined),
              tooltip: T.aggregateSearch,
              onPressed: () => context.push(
                '/search/aggregate',
                extra: {'initialQuery': _controller.text.trim()},
              ),
            ),
          if (_controller.text.trim().isNotEmpty)
            IconButton(
              icon: const Icon(Icons.bookmark_add_outlined),
              tooltip: T.saveSearch,
              onPressed: _saveCurrentQuery,
            ),
          PopupMenuButton<String>(
            icon: Icon(
              Icons.sort,
              color: _sort.isNotEmpty ? theme.colorScheme.primary : null,
            ),
            tooltip: T.sortBy,
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => [
              for (final (label, value) in _sortOptions)
                PopupMenuItem(
                  value: value,
                  child: Row(
                    children: [
                      if (_sort == value)
                        Icon(Icons.check,
                            size: 16, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(label, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
            ],
          ),
          // 站点不支持按评级过滤时不显示这个入口：选了也不生效，用户会以为
          // 「安全筛选」已经打开，实际拿到的是限制级内容（能力声明驱动）。
          if (ref.watch(activeCapabilitiesProvider).ratingFilter)
            PopupMenuButton<String?>(
              icon: Icon(
                Icons.filter_alt,
                color: _rating != null ? theme.colorScheme.primary : null,
              ),
              tooltip: T.rating,
              onSelected: (v) => setState(() => _rating = v),
              itemBuilder: (_) => [
                for (final (label, value) in _ratingOptions)
                  PopupMenuItem(
                    value: value,
                    child: Row(
                      children: [
                        if (_rating == value)
                          Icon(Icons.check,
                              size: 16, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(label, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _lastQuery.isNotEmpty
                ? _buildSuggestions(theme, suggestions, searchHistory)
                : _buildOverview(
                    theme, savedSearches, searchHistory, trendingAsync),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => _submit(_controller.text),
                icon: const Icon(Icons.search),
                label: Text(
                  _controller.text.trim().isEmpty
                      ? T.searchAction
                      : T.searchFor(_controller.text.trim()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuggestions(
    ThemeData theme,
    AsyncValue<List<String>> suggestions,
    List<SearchHistoryEntry> searchHistory,
  ) {
    final dict = ref.watch(tagTranslationRepoProvider);
    final tokens = _lastQuery
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final activeToken = tokens.lastOrNull ?? '';
    final localMatches = dict.search(activeToken, limit: 8);
    final locale = T.localeCode;
    final safeMode = ref.watch(settingsProvider.select((s) => s.safeMode));
    final blacklist = ref.watch(compiledBlacklistProvider);
    final libraryRelated = () {
      if (tokens.isEmpty) return const <CooccurringTagSuggestion>[];
      try {
        final favs = ref.read(userFavoritesRepoProvider).getAll();
        final hist = ref.read(userHistoryRepoProvider).getAll();
        if (favs.isEmpty && hist.isEmpty) {
          return const <CooccurringTagSuggestion>[];
        }
        final corpus = <PostSummary>[
          for (final f in favs) PostSummary.fromBooruPost(f),
          for (final h in hist) h.toPostSummary(),
        ];
        return rankCooccurringTags(
          corpus: corpus,
          seedTags: tokens,
          safeMode: safeMode,
          blacklist: blacklist,
          limit: 8,
        );
      } catch (_) {
        return const <CooccurringTagSuggestion>[];
      }
    }();

    Widget buildList(List<String> remoteTags, {bool loading = false}) {
      final merged = <String>[];
      final seen = <String>{};
      for (final entry in localMatches) {
        if (seen.add(entry.tag)) merged.add(entry.tag);
      }
      for (final tag in remoteTags) {
        if (seen.add(tag)) merged.add(tag);
      }
      _currentSuggestions = merged;
      if (_selectedSuggestion >= merged.length) _selectedSuggestion = -1;
      final combos = searchHistory
          .where((e) => isCombinationQuery(e.query))
          .take(5)
          .toList(growable: false);
      if (merged.isEmpty && combos.isEmpty && libraryRelated.isEmpty) {
        if (loading) return const Center(child: CircularProgressIndicator());
        return Center(
          child: Text(T.noMatchingTags,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        );
      }
      return ListView(
        children: [
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (libraryRelated.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    T.relatedFromLibrary,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in libraryRelated)
                        ActionChip(
                          avatar: const Icon(Icons.auto_awesome_outlined,
                              size: 14),
                          label: Text(
                            item.tag,
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            final current = _controller.text.trim();
                            final next =
                                current.isEmpty ? item.tag : '$current ${item.tag}';
                            _controller.value = TextEditingValue(
                              text: next,
                              selection:
                                  TextSelection.collapsed(offset: next.length),
                            );
                            _onChanged(next);
                            _focusNode.requestFocus();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          for (var i = 0; i < merged.length; i++)
            Builder(builder: (context) {
              final tag = merged[i];
              final tr = dict.translate(tag, localeCode: locale);
              return ListTile(
                dense: true,
                selected: i == _selectedSuggestion,
                selectedTileColor: theme.colorScheme.secondaryContainer,
                leading: Icon(
                  tr != null ? Icons.translate_outlined : Icons.tag,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                title: Text(tag, style: const TextStyle(fontSize: 15)),
                subtitle: tr != null
                    ? Text(
                        tr,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : null,
                trailing: Tooltip(
                  message: T.insertTag,
                  child: Icon(Icons.add,
                      size: 16, color: theme.colorScheme.onSurfaceVariant),
                ),
                onTap: () => _insertSuggestion(tag),
              );
            }),
          if (combos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    T.recentCombos,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final entry in combos)
                        ActionChip(
                          label: Text(entry.query,
                              style: const TextStyle(fontSize: 12)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _controller.value = TextEditingValue(
                              text: entry.query,
                              selection: TextSelection.collapsed(
                                  offset: entry.query.length),
                            );
                            _onChanged(entry.query);
                            _focusNode.requestFocus();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return suggestions.when(
      data: buildList,
      loading: () => localMatches.isNotEmpty
          ? buildList(const [], loading: true)
          : const Center(child: CircularProgressIndicator()),
      error: (_, __) => localMatches.isNotEmpty
          ? buildList(const [])
          : Center(
              child: Text(T.suggestionsFailed,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ),
    );
  }

  Widget _buildOverview(
    ThemeData theme,
    List<SavedSearch> savedSearches,
    List<SearchHistoryEntry> searchHistory,
    AsyncValue<List<String>> trendingAsync,
  ) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        if (savedSearches.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(T.savedSearches,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: savedSearches
                .map((entry) => InputChip(
                      avatar: Icon(
                        entry.subscribed
                            ? Icons.notifications_active_outlined
                            : Icons.bookmark,
                        size: 14,
                      ),
                      label: Text(
                        entry.unreadCount > 0
                            ? '${entry.name} (+${entry.unreadCount})'
                            : entry.name,
                        style: const TextStyle(fontSize: 13),
                      ),
                      tooltip: entry.query,
                      onPressed: () => _submitSaved(entry),
                      onDeleted: () async {
                        await ref
                            .read(savedSearchRepoProvider)
                            .remove(entry.id);
                        if (!mounted) return;
                        ref.invalidate(savedSearchRepoProvider);
                        setState(() {});
                      },
                      visualDensity: VisualDensity.compact,
                    ))
                .toList(),
          ),
          const SizedBox(height: 20),
        ],
        if (searchHistory.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Text(T.recentSearches,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.primary)),
              const Spacer(),
              TextButton(
                onPressed: () async {
                  await ref.read(searchHistoryRepoProvider).clear();
                  if (!mounted) return;
                  ref.invalidate(searchHistoryRepoProvider);
                  setState(() {});
                },
                child: Text(T.clear, style: const TextStyle(fontSize: 13)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: searchHistory.map((entry) {
              final serverName = ref
                  .read(userServerRepoProvider)
                  .getById(entry.serverId)
                  ?.name;
              final meta = searchHistoryMeta(entry, serverName: serverName);
              return InputChip(
                avatar:
                    entry.pinned ? const Icon(Icons.push_pin, size: 14) : null,
                label: Text(entry.query, style: const TextStyle(fontSize: 13)),
                tooltip: meta.isEmpty ? entry.query : meta,
                onDeleted: () async {
                  await ref.read(searchHistoryRepoProvider).removeEntry(entry);
                  if (!mounted) return;
                  ref.invalidate(searchHistoryRepoProvider);
                  setState(() {});
                },
                onPressed: () => _submitHistory(entry),
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
        ],
        Text(T.trendingTags,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary)),
        const SizedBox(height: 12),
        trendingAsync.when(
          data: (tags) {
            if (tags.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Center(
                  child: Text(T.noTrendingTags,
                      style:
                          TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                ),
              );
            }
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.map((t) {
                final ci = t.hashCode.abs() % _tagColors.length;
                return GestureDetector(
                  onTap: () => _submit(t),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _tagColors[ci].withOpacity(0.1),
                      border:
                          Border.all(color: _tagColors[ci].withOpacity(0.35)),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tag, size: 14, color: _tagColors[ci]),
                        const SizedBox(width: 6),
                        Text(t,
                            style:
                                TextStyle(fontSize: 13, color: _tagColors[ci])),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.only(top: 32),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (_, __) => Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Center(
              child: Text(T.trendingTagsFailed,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

const _tagColors = [
  Colors.blue,
  Colors.red,
  Colors.green,
  Colors.orange,
  Colors.purple,
  Colors.teal,
  Colors.pink,
  Colors.indigo,
  Colors.amber,
  Colors.cyan,
  Colors.brown,
  Colors.blueGrey,
];

/// 保存搜索的命名弹窗：默认名就是查询串，用户可改成更好认的名字。
class _SaveSearchDialog extends StatefulWidget {
  const _SaveSearchDialog({required this.initial});

  final String initial;

  @override
  State<_SaveSearchDialog> createState() => _SaveSearchDialogState();
}

class _SaveSearchDialogState extends State<_SaveSearchDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  bool _subscribed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    Navigator.of(context).pop((
      name: _controller.text,
      subscribed: _subscribed,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(T.saveSearch),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: T.saveSearchName,
              hintText: T.saveSearchHint,
            ),
            onSubmitted: (_) => _confirm(),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _subscribed,
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              T.watchlistToggleSave,
              style: const TextStyle(fontSize: 13),
            ),
            onChanged: (v) => setState(() => _subscribed = v ?? false),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(T.cancel),
        ),
        FilledButton(
          onPressed: _confirm,
          child: Text(T.save),
        ),
      ],
    );
  }
}
