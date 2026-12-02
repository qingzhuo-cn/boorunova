// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/brand_icon.dart';
import 'package:boorunova/presentation/widgets/common/server_favicon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// 桌面端侧边栏单项模型。
class DesktopNavEntry {
  const DesktopNavEntry({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final int badgeCount;
}

/// Windows / 桌面端专属工作台外壳（Fluent / Eagle 风格）：
/// - 左侧通高可折叠工作区侧边栏（品牌头 + 站点切换器 + 分组导航 + 底部固定管理区）；
/// - 右侧轻量 52px 顶部命令栏（快捷键搜索条 `Ctrl+F` + 聚合检索 + 刷新 + 隐身状态）；
/// - 全程使用 `Cubic(0.16, 1.0, 0.3, 1.0)` 指数缓出微动效与克制鼠标悬停反馈。
class DesktopWorkspaceShell extends StatefulWidget {
  const DesktopWorkspaceShell({
    super.key,
    required this.activeServer,
    required this.workspaceItems,
    required this.discoverItems,
    required this.bottomItems,
    required this.onOpenServerSwitcher,
    required this.onOpenSearch,
    required this.onOpenAggregatedSearch,
    required this.onRefresh,
    required this.incognitoActive,
    required this.onDisableIncognito,
    this.currentQuery = '',
    this.onClearQuery,
    this.membershipBadge,
    this.onOpenMembership,
    required this.body,
  });

  final BooruServer? activeServer;
  final List<DesktopNavEntry> workspaceItems;
  final List<DesktopNavEntry> discoverItems;
  final List<DesktopNavEntry> bottomItems;
  final void Function(BuildContext ctx, Offset globalOrigin) onOpenServerSwitcher;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenAggregatedSearch;
  final VoidCallback onRefresh;
  final bool incognitoActive;
  final VoidCallback onDisableIncognito;
  final String currentQuery;
  final VoidCallback? onClearQuery;
  final Widget? membershipBadge;
  final VoidCallback? onOpenMembership;
  final Widget body;

  @override
  State<DesktopWorkspaceShell> createState() => _DesktopWorkspaceShellState();
}

class _DesktopWorkspaceShellState extends State<DesktopWorkspaceShell>
    with SingleTickerProviderStateMixin {
  static const double _expandedWidth = 236.0;
  static const double _compactWidth = 68.0;
  static const SpringDescription _sidebarSpring = SpringDescription(
    mass: 1.0,
    stiffness: 360.0,
    damping: 32.0,
  );

  late final AnimationController _sidebarController;
  bool _collapsed = false;
  bool _lastCompact = false;

  @override
  void initState() {
    super.initState();
    _sidebarController = AnimationController(
      vsync: this,
      value: 1.0, // 1.0 = expanded, 0.0 = compact
    );
  }

  @override
  void dispose() {
    _sidebarController.dispose();
    super.dispose();
  }

  void _syncSidebarSpring(bool compact) {
    if (compact == _lastCompact) return;
    _lastCompact = compact;
    final target = compact ? 0.0 : 1.0;
    _sidebarController.animateWith(
      SpringSimulation(_sidebarSpring, _sidebarController.value, target, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    final compact = _collapsed || width < 1040;
    _syncSidebarSpring(compact);
    final hairline = scheme.outlineVariant.withOpacity(dark ? 0.24 : 0.42);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Row(
        children: [
          AnimatedBuilder(
            animation: _sidebarController,
            builder: (context, child) {
              final t = _sidebarController.value.clamp(0.0, 1.0);
              final currentWidth =
                  _compactWidth + (_expandedWidth - _compactWidth) * t;
              return Container(
                width: currentWidth,
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  border: Border(right: BorderSide(color: hairline, width: 1)),
                ),
                child: child,
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 顶部品牌区与折叠按钮
                SizedBox(
                  height: 54,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 10 : 14,
                    ),
                    child: Row(
                      children: [
                        if (!compact) ...[
                          SizedBox(
                            width: 26,
                            height: 26,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: BrandIcon(onDark: dark),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'BooruNova',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                        if (compact) const Spacer(),
                        _DesktopIconButton(
                          icon: compact
                              ? Icons.menu_open_rounded
                              : Icons.chevron_left_rounded,
                          tooltip: T.desktopSidebarToggle,
                          onTap: () => setState(() => _collapsed = !_collapsed),
                        ),
                        if (compact) const Spacer(),
                      ],
                    ),
                  ),
                ),

                // 内嵌站点切换器卡片
                if (widget.activeServer != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 10 : 12,
                      2,
                      compact ? 10 : 12,
                      12,
                    ),
                    child: _ServerSwitcherCard(
                      server: widget.activeServer!,
                      compact: compact,
                      onTap: widget.onOpenServerSwitcher,
                    ),
                  ),

                // 中间可滚动分组导航
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 8 : 10,
                      vertical: 2,
                    ),
                    children: [
                      if (!compact)
                        _SectionLabel(label: T.desktopWorkspaceSection),
                      for (final item in widget.workspaceItems)
                        _DesktopNavTile(item: item, compact: compact),
                      if (widget.discoverItems.isNotEmpty) ...[
                        Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: compact ? 8 : 10,
                            horizontal: 8,
                          ),
                          child: Divider(height: 1, color: hairline),
                        ),
                        if (!compact)
                          _SectionLabel(label: T.desktopDiscoverSection),
                        for (final item in widget.discoverItems)
                          _DesktopNavTile(item: item, compact: compact),
                      ],
                    ],
                  ),
                ),

                // 底部固定系统/站点管理区
                Divider(height: 1, color: hairline),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 8 : 10,
                    8,
                    compact ? 8 : 10,
                    10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in widget.bottomItems)
                        _DesktopNavTile(item: item, compact: compact),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 右侧主工作区
          Expanded(
            child: Column(
              children: [
                // 52px 顶部桌面命令栏
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(
                      bottom: BorderSide(color: hairline, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: _CommandSearchPill(
                              currentQuery: widget.currentQuery,
                              onClear: widget.onClearQuery,
                              onTap: widget.onOpenSearch,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (widget.membershipBadge != null &&
                          widget.onOpenMembership != null) ...[
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: widget.onOpenMembership,
                            child: widget.membershipBadge!,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (widget.incognitoActive) ...[
                        _ToolbarPillButton(
                          icon: Icons.visibility_off_outlined,
                          label: T.incognitoActiveBadge,
                          accent: true,
                          onTap: widget.onDisableIncognito,
                        ),
                        const SizedBox(width: 6),
                      ],
                      _DesktopIconButton(
                        icon: Icons.travel_explore_outlined,
                        tooltip: T.aggregateSearch,
                        onTap: widget.onOpenAggregatedSearch,
                      ),
                      const SizedBox(width: 4),
                      _DesktopIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: '${T.desktopRefresh} (F5)',
                        onTap: widget.onRefresh,
                      ),
                    ],
                  ),
                ),
                Expanded(child: widget.body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: scheme.onSurfaceVariant.withOpacity(0.72),
        ),
      ),
    );
  }
}

class _ServerSwitcherCard extends StatefulWidget {
  const _ServerSwitcherCard({
    required this.server,
    required this.compact,
    required this.onTap,
  });

  final BooruServer server;
  final bool compact;
  final void Function(BuildContext ctx, Offset globalOrigin) onTap;

  @override
  State<_ServerSwitcherCard> createState() => _ServerSwitcherCardState();
}

class _ServerSwitcherCardState extends State<_ServerSwitcherCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final host = Uri.tryParse(widget.server.baseUrl)?.host ?? '';

    return Builder(
      builder: (ctx) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Tooltip(
          message: widget.compact ? widget.server.name : '',
          child: GestureDetector(
            onTap: () {
              final box = ctx.findRenderObject() as RenderBox?;
              if (box == null) return;
              final pos = box.localToGlobal(Offset.zero);
              widget.onTap(ctx, Offset(pos.dx, pos.dy + box.size.height + 6));
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: const Cubic(0.16, 1.0, 0.3, 1.0),
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 8 : 10,
                vertical: 9,
              ),
              decoration: BoxDecoration(
                color: _hovered
                    ? scheme.surfaceContainerHighest.withOpacity(0.85)
                    : scheme.surfaceContainer.withOpacity(dark ? 0.72 : 0.9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _hovered
                      ? scheme.primary.withOpacity(0.45)
                      : scheme.outlineVariant.withOpacity(dark ? 0.25 : 0.45),
                  width: 1,
                ),
              ),
              child: widget.compact
                  ? Center(
                      child: ServerFavicon(
                        baseUrl: widget.server.baseUrl,
                        type: widget.server.type,
                        size: 22,
                      ),
                    )
                  : Row(
                      children: [
                        ServerFavicon(
                          baseUrl: widget.server.baseUrl,
                          type: widget.server.type,
                          size: 22,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.server.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              if (host.isNotEmpty)
                                Text(
                                  host,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant
                                        .withOpacity(0.8),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.unfold_more_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopNavTile extends StatefulWidget {
  const _DesktopNavTile({
    required this.item,
    required this.compact,
  });

  final DesktopNavEntry item;
  final bool compact;

  @override
  State<_DesktopNavTile> createState() => _DesktopNavTileState();
}

class _DesktopNavTileState extends State<_DesktopNavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = widget.item.isActive;

    final bg = active
        ? scheme.primary.withOpacity(dark ? 0.18 : 0.12)
        : _hovered
            ? scheme.onSurface.withOpacity(dark ? 0.065 : 0.05)
            : Colors.transparent;
    final fg = active
        ? scheme.primary
        : _hovered
            ? scheme.onSurface
            : scheme.onSurfaceVariant;

    final content = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.item.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          height: 36,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Windows 11 Fluent 标志性 3px 左侧激活指示条
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: const Cubic(0.16, 1.0, 0.3, 1.0),
                left: 0,
                top: active ? 9 : 18,
                bottom: active ? 9 : 18,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: active ? 1 : 0,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 0 : 12,
                ),
                child: widget.compact
                    ? Center(
                        child: widget.item.badgeCount > 0
                            ? Badge.count(
                                count: widget.item.badgeCount,
                                child: Icon(
                                  active
                                      ? widget.item.activeIcon
                                      : widget.item.icon,
                                  size: 19,
                                  color: fg,
                                ),
                              )
                            : Icon(
                                active
                                    ? widget.item.activeIcon
                                    : widget.item.icon,
                                size: 19,
                                color: fg,
                              ),
                      )
                    : Row(
                        children: [
                          Icon(
                            active ? widget.item.activeIcon : widget.item.icon,
                            size: 18,
                            color: fg,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              widget.item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w500,
                                color: fg,
                              ),
                            ),
                          ),
                          if (widget.item.badgeCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '${widget.item.badgeCount}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );

    return widget.compact
        ? Tooltip(message: widget.item.label, child: content)
        : content;
  }
}

class _CommandSearchPill extends StatefulWidget {
  const _CommandSearchPill({
    required this.onTap,
    this.currentQuery = '',
    this.onClear,
  });

  final VoidCallback onTap;
  final String currentQuery;
  final VoidCallback? onClear;

  @override
  State<_CommandSearchPill> createState() => _CommandSearchPillState();
}

class _CommandSearchPillState extends State<_CommandSearchPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hasQuery = widget.currentQuery.trim().isNotEmpty;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _hovered
                ? scheme.surfaceContainerHigh
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _hovered || hasQuery
                  ? scheme.primary.withOpacity(0.45)
                  : scheme.outlineVariant.withOpacity(dark ? 0.28 : 0.45),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 16,
                color: hasQuery ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hasQuery ? widget.currentQuery : T.searchHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: hasQuery ? FontWeight.w500 : FontWeight.w400,
                    color: hasQuery
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant.withOpacity(0.82),
                  ),
                ),
              ),
              if (hasQuery && widget.onClear != null)
                Tooltip(
                  message: T.clear,
                  child: GestureDetector(
                    onTap: widget.onClear,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withOpacity(0.75),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: scheme.outlineVariant.withOpacity(0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    'Ctrl+F',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopIconButton extends StatefulWidget {
  const _DesktopIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_DesktopIconButton> createState() => _DesktopIconButtonState();
}

class _DesktopIconButtonState extends State<_DesktopIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: const Cubic(0.16, 1.0, 0.3, 1.0),
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _hovered
                  ? scheme.onSurface.withOpacity(dark ? 0.08 : 0.06)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              widget.icon,
              size: 19,
              color: _hovered ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarPillButton extends StatefulWidget {
  const _ToolbarPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  State<_ToolbarPillButton> createState() => _ToolbarPillButtonState();
}

class _ToolbarPillButtonState extends State<_ToolbarPillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.accent
                ? scheme.primary.withOpacity(_hovered ? 0.22 : 0.14)
                : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 15,
                color: widget.accent ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: widget.accent ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
