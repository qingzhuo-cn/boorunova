// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/search/search_submission.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 首页底部悬浮搜索栏：自身透明，玻璃质感由外层 GlassContainer 提供。
class HomeSearchBar extends ConsumerWidget {
  const HomeSearchBar({
    super.key,
    required this.hintText,
    required this.onSubmitted,
    this.leading,
    this.collapsed = false,
    this.onScrollToTop,
    this.onClear,
    this.isVideoSite = false,
    this.currentQuery = '',
  });

  final String hintText;

  /// 提交包含评级的结构化查询（不是裸字符串：评级要交给引擎映射）。
  final ValueChanged<SearchSubmission> onSubmitted;
  final Widget? leading;
  final bool collapsed;
  final VoidCallback? onScrollToTop;
  final VoidCallback? onClear;
  final bool isVideoSite;
  final String currentQuery;

  Future<void> _openSearchPage(BuildContext context) async {
    final submission = await context.push<SearchSubmission>(
      '/search',
      extra: {'initialQuery': currentQuery},
    );
    if (submission != null && submission.query.trim().isNotEmpty) {
      onSubmitted(submission);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final videoLayout = isVideoSite
        ? ref.watch(settingsProvider.select((s) => s.videoFeedLayout))
        : 'card';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          if (leading != null) leading!,
          IconButton(
            icon: const Icon(Icons.search, size: 20),
            visualDensity: VisualDensity.compact,
            tooltip: T.tapToSearch,
            onPressed: () => _openSearchPage(context),
          ),
          Expanded(
            child: GestureDetector(
              // 必须显式声明 opaque：容器没有 decoration，命中测试只覆盖
              // 文字字形本身，点到文字左右的空白处会落空。
              behavior: HitTestBehavior.opaque,
              onTap: () => _openSearchPage(context),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.centerLeft,
                child: Text(
                  currentQuery.isNotEmpty ? currentQuery : T.tapToSearch,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: currentQuery.isNotEmpty
                        ? Theme.of(context).colorScheme.onSurface
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          if (currentQuery.isNotEmpty && onClear != null)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              visualDensity: VisualDensity.compact,
              tooltip: T.clearSearch,
              onPressed: onClear,
            ),
          if (collapsed)
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                visualDensity: VisualDensity.compact,
                tooltip: T.backToTop,
                onPressed: onScrollToTop,
              ),
            )
          else if (isVideoSite)
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                icon: Icon(
                  videoLayout == 'grid'
                      ? Icons.view_agenda_outlined
                      : Icons.grid_view_rounded,
                  size: 19,
                ),
                visualDensity: VisualDensity.compact,
                tooltip: videoLayout == 'grid'
                    ? T.videoLayoutSingle
                    : T.videoLayoutTwoCol,
                onPressed: () => ref
                    .read(settingsProvider.notifier)
                    .setVideoFeedLayout(videoLayout == 'grid' ? 'card' : 'grid'),
              ),
            )
          else
            SizedBox(
              width: 44,
              height: 44,
              child: Tooltip(
                message: T.switchColumns,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () {
                    final current = ref.read(settingsProvider).gridColumns;
                    final next = current >= maxGridColumns
                        ? minGridColumns
                        : current + 1;
                    ref.read(settingsProvider.notifier).setGridColumns(next);
                  },
                  child: Text(
                    '${ref.watch(settingsProvider.select((s) => s.gridColumns))}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
