// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 手势设置：网格/导航与查看器分组展示。
///
/// 两类手势经常互斥（例如边缘横滑与侧栏、下滑关闭与纵向翻页），此前混在
/// 一张列表里，用户很难判断「这个开关到底影响哪个页面」。分组后每项旁边
/// 直接给出冲突提示，并提供只重置手势的入口。
class GesturesPage extends ConsumerWidget {
  const GesturesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: Text(T.gestures),
        actions: [
          IconButton(
            icon: const Icon(Icons.restore),
            tooltip: T.resetGestures,
            onPressed: () async {
              await n.resetGesturePreferences();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(T.gesturesReset)),
              );
            },
          ),
        ],
      ),
      body: ListView(children: [
        SectionHeader(title: T.sectionGridNav),
        SwitchListTile(
          secondary: const Icon(Icons.swipe),
          title: Text(T.edgeSwipeSwitch),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(T.edgeSwipeSwitchSub, style: const TextStyle(fontSize: 12)),
              if (s.edgeSwipeSwitchServer)
                Text(
                  T.edgeSwipeConflictHint,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
            ],
          ),
          value: s.edgeSwipeSwitchServer,
          onChanged: n.setEdgeSwipeSwitchServer,
        ),
        _tile(
          context,
          T.gridLongPressAction,
          s.gridLongPressAction,
          {
            'menu': T.gridLongPressMenu,
            'peek': T.gridLongPressPeek,
            'none': T.gridLongPressNone,
          },
          n.setGridLongPressAction,
          s.gridLongPressAction,
        ),
        const Divider(),
        SectionHeader(title: T.sectionViewer),
        _tile(
          context,
          T.swipeDownAction,
          s.swipeDownAction,
          {'close': T.actionClose, 'detail': T.actionDetail},
          n.setSwipeDownAction,
          s.swipeDownAction,
          // 下滑手势与翻页轴互斥：纵向翻页时纵轴被 PageView 占用，
          // 该设置无法生效。与其让用户以为设了没用，不如说清楚。
          hint: s.viewerSwipeMode ? null : T.swipeDownNeedsHorizontal,
        ),
        _tile(
          context,
          T.dismissDirection,
          s.dismissDirection,
          {
            'down': T.dismissDown,
            'up': T.dismissUp,
            'both': T.dismissBoth,
          },
          n.setDismissDirection,
          s.dismissDirection,
          // 竖向翻页时纵轴被 PageView 占用，方向设置无从生效
          hint: s.viewerSwipeMode ? null : T.swipeDownNeedsHorizontal,
        ),
        _tile(
          context,
          T.tapAction,
          s.tapAction,
          {
            'detail': T.actionDetail,
            'hideUi': T.actionHideUi,
            'none': T.actionNone,
          },
          n.setTapAction,
          s.tapAction,
        ),
        _tile(context, T.doubleTapAction, s.doubleTapAction,
            {'zoom': T.actionZoom, 'fav': T.actionFav},
            n.setDoubleTapAction, s.doubleTapAction),
        _tile(context, T.longPressAction, s.longPressAction,
            {'fav': T.actionFav, 'none': T.actionNone},
            n.setLongPressAction, s.longPressAction),
      ]),
    );
  }

  Widget _tile(BuildContext context, String title, String current,
      Map<String, String> labels, void Function(String) onChanged, String value,
      {String? hint}) {
    return ListTile(
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(labels[value] ?? value, style: const TextStyle(fontSize: 12)),
          if (hint != null)
            Text(
              hint,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
        ],
      ),
      trailing: DropdownButton<String>(
        value: labels.containsKey(current) ? current : labels.keys.first,
        underline: const SizedBox(),
        items: labels.entries
            .map((e) => DropdownMenuItem(
                value: e.key,
                child: Text(e.value, style: const TextStyle(fontSize: 13))))
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}
