// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/tag_suggestions.dart';
import 'package:boorunova/presentation/provider/booru/watchlist_state.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/screens/home/home_content.dart';
import 'package:boorunova/presentation/screens/server/booru_site_template.dart';
import 'package:boorunova/presentation/widgets/common/adaptive_nav_shell.dart';
import 'package:boorunova/presentation/widgets/common/desktop_workspace_shell.dart';
import 'package:boorunova/presentation/widgets/common/drawer_header_content.dart';
import 'package:boorunova/presentation/widgets/common/glass.dart';
import 'package:boorunova/presentation/widgets/common/server_favicon.dart';
import 'package:boorunova/presentation/widgets/common/side_nav.dart';
import 'package:boorunova/presentation/widgets/common/site_artwork.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  BooruServer? _activeServer;
  final Map<String, BooruRepository> _repoCache = {};
  Map<String, BooruServer> _serverConfigs = {};

  /// 本次横向拖拽的起点（用于区分「边缘切站」和普通侧栏手势）。
  double? _horizontalDragStartX;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initDefaultServer();
    });
  }

  void _onServersChanged(List<BooruServer> servers) {
    final current = {for (final server in servers) server.id: server};
    final changedIds = <String>{
      ..._repoCache.keys.where((id) => current[id] == null),
      ..._serverConfigs.keys.where((id) {
        final before = _serverConfigs[id]!;
        final after = current[id];
        return after == null ||
            before.baseUrl != after.baseUrl ||
            before.type != after.type ||
            before.login != after.login ||
            before.apiKey != after.apiKey ||
            before.customSpec != after.customSpec ||
            !listEquals(before.mirrorUrls, after.mirrorUrls);
      }),
    };
    for (final id in changedIds) {
      _repoCache.remove(id)?.dispose();
    }
    if (changedIds.isNotEmpty) {
      clearTagSuggestionCache();
      ref.invalidate(tagSuggestionProvider);
    }
    _serverConfigs = current;
    // active 服务器是否刚被删除。删除和「当前有搜索词」同时发生时必须换站，
    // 见下面 _selectServer 的调用条件。
    var activeRemoved = false;
    if (_activeServer != null) {
      // active 服务器被编辑（URL/凭据变化）→ 失效缓存并重建 repo 刷新
      final updated =
          servers.where((s) => s.id == _activeServer!.id).firstOrNull;
      if (updated == null) {
        // active 服务器被删除：清空缓存，标记为必须换站
        _repoCache.remove(_activeServer!.id)?.dispose();
        _activeServer = null;
        activeRemoved = true;
      } else if (_configChanged(updated)) {
        _repoCache.remove(updated.id)?.dispose();
        _activeServer = null;
        _selectServer(updated);
        return;
      } else {
        if (updated.name != _activeServer!.name ||
            updated.preferences != _activeServer!.preferences) {
          setState(() => _activeServer = updated);
        }
        return;
      }
    }
    if (servers.isEmpty) return;
    final settings = ref.read(settingsProvider);
    BooruServer? target;
    if (settings.defaultServerId != null) {
      target =
          servers.where((s) => s.id == settings.defaultServerId).firstOrNull;
    }
    // 修复前这里只判断 currentQuery：带搜索词时删掉活动站点，就会跳过
    // _selectServer，停在 _activeServer == null 的状态——页面继续显示
    // 已删站点的旧帖子，滚动触发的 loadMore 也还在打那个已删站点的仓库。
    // active 被删是一次必须处理的站点失效，与有没有搜索词无关，故无条件
    // 切到 target ?? servers.first。（_selectServer 内部会走 switchServer，
    // 有搜索词时重新拉取并保留旧内容，不会把页面清成空。）
    if (activeRemoved ||
        ref.read(booruPageStateProvider.notifier).currentQuery.isEmpty) {
      _selectServer(target ?? servers.first);
    }
  }

  bool _configChanged(BooruServer updated) {
    final cur = _activeServer;
    if (cur == null) return true;
    return cur.baseUrl != updated.baseUrl ||
        cur.type != updated.type ||
        cur.login != updated.login ||
        cur.apiKey != updated.apiKey ||
        cur.customSpec != updated.customSpec ||
        !listEquals(cur.mirrorUrls, updated.mirrorUrls);
  }

  void _initDefaultServer() {
    final servers = ref.read(userServerRepoProvider).getAll();
    _serverConfigs = {for (final server in servers) server.id: server};
    if (servers.isEmpty) return;

    final settings = ref.read(settingsProvider);
    BooruServer? target;
    if (settings.defaultServerId != null) {
      target =
          servers.where((s) => s.id == settings.defaultServerId).firstOrNull;
    }
    if (ref.read(booruPageStateProvider.notifier).currentQuery.isEmpty) {
      _selectServer(target ?? servers.first);
    }
  }

  void _selectServer(BooruServer server) {
    // 同一个 id 但引擎类型被改过（服务器编辑页换引擎）时必须重来：
    // 仓库、能力声明、请求路径都跟着类型走，早退会把旧引擎一直用下去。
    if (server.id == _activeServer?.id && server.type == _activeServer?.type) {
      return;
    }
    setState(() => _activeServer = server);
    final registry = ref.read(booruRegistryProvider);
    try {
      final repo = _repoCache[server.id] ??
          registry.createRepository(
            server.type,
            baseUrl: server.baseUrl,
            serverId: server.id,
            login: server.login,
            apiKey: server.apiKey,
            customSpec: server.customSpec,
            mirrorUrls: server.mirrorUrls,
            preferences: server.preferences,
          );
      _repoCache[server.id] = repo;
      // 发布当前站点的能力声明，供搜索页评级选项与安全模式闸门使用
      ref.read(activeCapabilitiesProvider.notifier).state =
          effectiveCapabilitiesFor(server, registry);
      final notifier = ref.read(booruPageStateProvider.notifier);
      // 有搜索词时也重新加载（保留旧内容），避免显示旧服务器帖子。
      // 评级遵循用户启用的安全模式和当前站点偏好。
      notifier.switchServer(
        repo,
        rating: effectiveRatingForServer(
          settings: ref.read(settingsProvider),
          preferences: server.preferences,
          chosen: notifier.currentRating,
        ),
        preferences: server.preferences,
      );
    } catch (e) {
      final template = BooruSiteTemplate.findByType(server.type);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            template != null
                ? '${template.name} 引擎不可用，请更换服务器或修改引擎类型'
                : '${T.engineNotAvailable}${server.type.value}',
          ),
        ),
      );
    }
  }

  /// 边缘横滑：切到上一个/下一个站点。只切站，不打开侧栏。
  void _switchAdjacentServer(int delta) {
    final servers = ref.read(userServerRepoProvider).getAll();
    if (servers.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.onlyOneServerHint)),
      );
      return;
    }
    final currentIndex = servers.indexWhere((s) => s.id == _activeServer?.id);
    final next = servers[adjacentServerIndex(
      currentIndex: currentIndex < 0 ? 0 : currentIndex,
      length: servers.length,
      delta: delta,
    )];
    if (next.id == _activeServer?.id) return;
    _selectServer(next);
  }

  @override
  void dispose() {
    for (final repository in _repoCache.values) {
      repository.dispose();
    }
    super.dispose();
  }

  Widget _buildFavicon(String baseUrl) {
    return _serverFavicon(baseUrl, _activeServer!.type, size: 24);
  }

  /// 图集入口是否可用：仅在真正实现了 fetchPools 的引擎上显示。
  ///
  /// 此前是 `bool Function(BooruCapabilities)` 的泛型检查层。删掉其余
  /// 十个零消费的能力字段后，全项目只剩 pools 一个调用点，间接层
  /// 反而让「这个引擎到底支持什么」更难一眼读完。
  bool get _supportsPools {
    final server = _activeServer;
    if (server == null) return false;
    try {
      final engine = ref.read(booruRegistryProvider).get(server.type);
      return engine != null && engine.booru.capabilities.pools;
    } catch (_) {
      return false;
    }
  }

  Widget _serverFavicon(String baseUrl, BooruType type, {double size = 16}) =>
      ServerFavicon(baseUrl: baseUrl, type: type, size: size);

  /// 在给定全局坐标处弹出站点切换菜单。
  ///
  /// 抽成独立方法，让搜索栏 favicon 和端抽屉头两处入口行为完全一致——
  /// 此前端抽屉的入口只有一个空分支和一行 TODO 注释。
  ///
  /// 只有一个站点时给出明确提示并直达服务器管理页，而不是静默返回：
  /// 长按/点击无反应会被用户当成手势失效。
  void _openServerSwitcherAt(BuildContext menuContext, Offset topLeft) {
    final servers = ref.read(userServerRepoProvider).getAll();
    if (servers.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(T.onlyOneServerHint),
          action: SnackBarAction(
            label: T.addServer,
            onPressed: () => context.push('/servers'),
          ),
        ),
      );
      return;
    }

    final screenSize = MediaQuery.of(menuContext).size;
    final items = <PopupMenuEntry<String>>[
      for (final s in servers)
        PopupMenuItem<String>(
          value: s.id,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _serverFavicon(s.baseUrl, s.type, size: 18),
              const SizedBox(width: 8),
              Text(s.name, style: const TextStyle(fontSize: 13)),
              if (s.id == _activeServer?.id) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.check,
                  color: Theme.of(context).colorScheme.primary,
                  size: 14,
                ),
              ],
            ],
          ),
        ),
    ];

    showMenu<String>(
      context: menuContext,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(topLeft.dx, topLeft.dy, 0, 0),
        Rect.fromLTWH(0, 0, screenSize.width, screenSize.height),
      ),
      items: items,
    ).then((id) {
      if (id == null || !mounted) return;
      _selectServer(servers.firstWhere((s) => s.id == id));
    });
  }

  Widget _faviconWidget() {
    if (_activeServer == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Builder(
        builder: (ctx) => Tooltip(
          message: T.switchServerTip,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              final box = ctx.findRenderObject() as RenderBox?;
              if (box == null) return;
              final origin = box.localToGlobal(Offset.zero);
              _openServerSwitcherAt(
                ctx,
                Offset(origin.dx, origin.dy + box.size.height),
              );
            },
            child: _buildFavicon(_activeServer!.baseUrl),
          ),
        ),
      ),
    );
  }

  /// 关掉抽屉再跳转。侧栏所有入口共用，避免每项都写两行。
  void _goFromDrawer(String location) {
    Navigator.pop(context);
    context.push(location);
  }

  /// 侧栏头图底图：当前站点的随机安全图，点整张图直达帖子详情页。
  ///
  /// 一步到位：以前这里先跳查看器、还要再点一次才到详情，属于多余的一步。
  Widget _artwork(BuildContext context) {
    return SiteArtwork(
      onTap: (post) {
        Navigator.pop(context);
        context.push('/post/${post.id}/detail', extra: post);
      },
    );
  }

  /// 左抽屉头图：品牌图标 + 应用名，白字压在随机头图的深色压暗层上。
  Widget _brandHeader(BuildContext context) {
    return const DrawerHeaderContent(
      leading: Icon(Icons.image_search, size: 32, color: Colors.white),
      title: 'BooruNova',
    );
  }

  /// 右抽屉头图内容：当前站点 + 点击切换，与搜索栏 favicon 共用同一套菜单。
  ///
  /// 排版走 [DrawerHeaderContent]，与左抽屉的品牌头同一个图标尺寸 / 字号 /
  /// 白字口径，只是把「品牌名」换成「站点名 + 切换提示」。
  ///
  /// 此前这里只有 Navigator.pop + 一行 TODO 注释，按下等于关抽屉；
  /// 现在点击仍然弹站点切换菜单（行为不变）。
  Widget _serverHeader(BuildContext context) {
    // 没有活动站点时不要走 _buildFavicon：它对 _activeServer 取非空断言，
    // 而右抽屉在「一个站点都没配好」时也能被滑出来，会直接崩在断言上。
    final server = _activeServer;
    // 图标尺寸与左抽屉的品牌图标同为 32：两边的头图内容块高度因此一致，
    // 头图里同一位置起排，滑出时不会一高一矮。
    final leading = server == null
        ? const SizedBox(width: 32, height: 32)
        : _serverFavicon(server.baseUrl, server.type, size: 32);

    return Builder(
      builder: (ctx) => DrawerHeaderContent(
        leading: leading,
        title: server?.name ?? 'BooruNova',
        trailingIcon: Icons.swap_horiz,
        onTap: () {
          // 刻意**不关抽屉**：切换站点时用户正看着侧栏，关掉再滑出来是
          // 纯粹的重复劳动（用户反馈"切换站点时右侧边栏会收回去"）。
          // 锚点用头部自己的渲染对象，抽屉开着也仍然有效。
          final box = ctx.findRenderObject() as RenderBox?;
          if (box == null) return;
          _openServerSwitcherAt(
            Overlay.of(context).context,
            box.localToGlobal(const Offset(16, 88)),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 站点管理页点整行 → 切站请求；消费后立刻清空（一次性事件）。
    ref.listen<String?>(pendingServerSwitchProvider, (previous, next) {
      if (next == null) return;
      final server = ref.read(userServerRepoProvider).getById(next);
      if (server != null) _selectServer(server);
      ref.read(pendingServerSwitchProvider.notifier).state = null;
    });

    ref.listen<AsyncValue<int>>(serverConfigRevisionProvider, (_, next) {
      if (!next.hasValue) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _onServersChanged(ref.read(userServerRepoProvider).getAll());
        }
      });
    });

    final servers = ref.watch(userServerRepoProvider).getAll();
    ref.listen<UserServerRepo>(userServerRepoProvider, (_, next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onServersChanged(next.getAll());
      });
    });

    final isWide = AdaptiveNavShell.isWide(context);
    final unreadWatchlist = ref.watch(totalUnreadSubscriptionsProvider);
    final incognitoActive =
        ref.watch(settingsProvider.select((s) => s.incognitoMode));

    if (DesktopFileActions.isDesktop &&
        MediaQuery.sizeOf(context).width >= 820) {
      final desktopBody = servers.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.image_search,
                    size: 64,
                    color:
                        Theme.of(context).colorScheme.primary.withOpacity(0.3),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    T.noPostsYet,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withOpacity(0.55),
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    T.addBooruServer,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withOpacity(0.4),
                        ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => context.push('/servers'),
                    icon: const Icon(Icons.add),
                    label: Text(T.addServer),
                  ),
                ],
              ),
            )
          : HomeContent(favicon: _faviconWidget());

      // 订阅页状态刷新以在顶部命令栏实时显示当前检索词
      ref.watch(booruPageStateProvider);
      final activeQuery =
          ref.read(booruPageStateProvider.notifier).currentQuery;
      final entitlement = EntitlementRegistry.instance;
      final membershipBadge = entitlement.buildMembershipBadge(context);
      return DesktopWorkspaceShell(
        activeServer: _activeServer,
        incognitoActive: incognitoActive,
        onDisableIncognito: () =>
            ref.read(settingsProvider.notifier).setIncognitoMode(false),
        currentQuery: activeQuery,
        membershipBadge: membershipBadge,
        onOpenMembership: entitlement.enforceCommercialGates
            ? () => entitlement.showUpgradeSheet(context)
            : null,
        onClearQuery: activeQuery.isEmpty
            ? null
            : () {
                final settings = ref.read(settingsProvider);
                final prefs = ref
                    .read(userServerRepoProvider)
                    .preferencesOf(_activeServer?.id);
                ref.read(booruPageStateProvider.notifier).search(
                      '',
                      rating: effectiveRatingForServer(
                        settings: settings,
                        preferences: prefs,
                      ),
                    );
              },
        onOpenServerSwitcher: _openServerSwitcherAt,
        onOpenSearch: () => context.push('/search'),
        onOpenAggregatedSearch: () => context.push('/search/aggregate'),
        onRefresh: () => ref.read(booruPageStateProvider.notifier).refresh(),
        workspaceItems: <DesktopNavEntry>[
          DesktopNavEntry(
            icon: Icons.grid_view_outlined,
            activeIcon: Icons.grid_view_rounded,
            label: T.desktopGalleryTab,
            isActive: true,
            onTap: () {},
          ),
          DesktopNavEntry(
            icon: Icons.notifications_active_outlined,
            activeIcon: Icons.notifications_active_rounded,
            label: T.watchlistTitle,
            badgeCount: unreadWatchlist,
            onTap: () => context.push('/watchlist'),
          ),
          DesktopNavEntry(
            icon: Icons.favorite_outline_rounded,
            activeIcon: Icons.favorite_rounded,
            label: T.favorites,
            onTap: () => context.push('/favorites'),
          ),
          DesktopNavEntry(
            icon: Icons.download_outlined,
            activeIcon: Icons.download_rounded,
            label: T.downloads,
            onTap: () => context.push('/downloads'),
          ),
          DesktopNavEntry(
            icon: Icons.history_rounded,
            activeIcon: Icons.history_rounded,
            label: T.history,
            onTap: () => context.push('/history'),
          ),
        ],
        discoverItems: <DesktopNavEntry>[
          DesktopNavEntry(
            icon: Icons.explore_outlined,
            activeIcon: Icons.explore_rounded,
            label: T.explore,
            onTap: () => context.push('/explore'),
          ),
          DesktopNavEntry(
            icon: Icons.image_search_outlined,
            activeIcon: Icons.image_search_rounded,
            label: T.reverseWorkbenchTitle,
            onTap: () => context.push('/reverse-search'),
          ),
          if (_supportsPools)
            DesktopNavEntry(
              icon: Icons.collections_outlined,
              activeIcon: Icons.collections_rounded,
              label: T.pools,
              onTap: () => context.push('/pools'),
            ),
        ],
        bottomItems: <DesktopNavEntry>[
          if (entitlement.enforceCommercialGates)
            DesktopNavEntry(
              icon: Icons.workspace_premium_outlined,
              activeIcon: Icons.workspace_premium_rounded,
              label: T.membershipCenterTitle,
              onTap: () => entitlement.showUpgradeSheet(context),
            ),
          DesktopNavEntry(
            icon: Icons.dns_outlined,
            activeIcon: Icons.dns_rounded,
            label: T.servers,
            onTap: () => context.push('/servers'),
          ),
          DesktopNavEntry(
            icon: Icons.block_outlined,
            activeIcon: Icons.block_rounded,
            label: T.blacklist,
            onTap: () => context.push('/blacklist'),
          ),
          DesktopNavEntry(
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings_rounded,
            label: T.settings,
            onTap: () => context.push('/settings'),
          ),
        ],
        body: desktopBody,
      );
    }

    final wideDestinations = <AdaptiveNavDestination>[
      AdaptiveNavDestination(
        icon: Icons.notifications_active_outlined,
        label: T.watchlistTitle,
        badgeCount: unreadWatchlist,
        onTap: () => context.push('/watchlist'),
      ),
      AdaptiveNavDestination(
        icon: Icons.favorite_outline,
        label: T.favorites,
        onTap: () => context.push('/favorites'),
      ),
      AdaptiveNavDestination(
        icon: Icons.download_outlined,
        label: T.downloads,
        onTap: () => context.push('/downloads'),
      ),
      AdaptiveNavDestination(
        icon: Icons.history,
        label: T.history,
        onTap: () => context.push('/history'),
      ),
      AdaptiveNavDestination(
        icon: Icons.explore_outlined,
        label: T.explore,
        onTap: () => context.push('/explore'),
      ),
      AdaptiveNavDestination(
        icon: Icons.image_search_outlined,
        label: T.reverseWorkbenchTitle,
        onTap: () => context.push('/reverse-search'),
      ),
      if (_supportsPools)
        AdaptiveNavDestination(
          icon: Icons.collections_outlined,
          label: T.pools,
          onTap: () => context.push('/pools'),
        ),
      AdaptiveNavDestination(
        icon: Icons.dns_outlined,
        label: T.servers,
        onTap: () => context.push('/servers'),
      ),
      AdaptiveNavDestination(
        icon: Icons.block_outlined,
        label: T.blacklist,
        onTap: () => context.push('/blacklist'),
      ),
      AdaptiveNavDestination(
        icon: Icons.settings_outlined,
        label: T.settings,
        onTap: () => context.push('/settings'),
      ),
    ];

    return Scaffold(
      drawer: isWide
          ? null
          : Drawer(
              // 背景交给 GlassDrawer 的磨砂层；这里透明，让抽屉滑出时透出下层
              backgroundColor: Colors.transparent,
              child: GlassDrawer(
                child: SideNavPanel(
                  header: _brandHeader(context),
                  artwork: _artwork(context),
                  groups: [
                    [
                      SideNavItem(
                        icon: Icons.notifications_active_outlined,
                        label: T.watchlistTitle,
                        badgeCount: unreadWatchlist,
                        onTap: () => _goFromDrawer('/watchlist'),
                      ),
                      SideNavItem(
                        icon: Icons.favorite_outline,
                        label: T.favorites,
                        onTap: () => _goFromDrawer('/favorites'),
                      ),
                      SideNavItem(
                        icon: Icons.download_outlined,
                        label: T.downloads,
                        onTap: () => _goFromDrawer('/downloads'),
                      ),
                      SideNavItem(
                        icon: Icons.history,
                        label: T.history,
                        onTap: () => _goFromDrawer('/history'),
                      ),
                    ],
                    [
                      SideNavItem(
                        icon: Icons.dns_outlined,
                        label: T.servers,
                        onTap: () => _goFromDrawer('/servers'),
                      ),
                      SideNavItem(
                        icon: Icons.block_outlined,
                        label: T.blacklist,
                        onTap: () => _goFromDrawer('/blacklist'),
                      ),
                    ],
                    [
                      SideNavItem(
                        icon: Icons.settings_outlined,
                        label: T.settings,
                        onTap: () => _goFromDrawer('/settings'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      drawerEdgeDragWidth: 40,
      endDrawer: Drawer(
        // 背景交给 GlassDrawer，透明让下层内容在滑出时透出
        backgroundColor: Colors.transparent,
        child: GlassDrawer(
          right: true,
          child: SideNavPanel(
            right: true,
            header: _serverHeader(context),
            artwork: _artwork(context),
            groups: [
              [
                SideNavItem(
                  icon: Icons.explore_outlined,
                  label: T.explore,
                  onTap: () => _goFromDrawer('/explore'),
                ),
                SideNavItem(
                  icon: Icons.image_search_outlined,
                  label: T.reverseWorkbenchTitle,
                  onTap: () => _goFromDrawer('/reverse-search'),
                ),
                // 图集仅在实际实现了 fetchPools 的引擎（danbooru/e621/moebooru）显示
                if (_supportsPools)
                  SideNavItem(
                    icon: Icons.collections_outlined,
                    label: T.pools,
                    onTap: () => _goFromDrawer('/pools'),
                  ),
              ],
            ],
          ),
        ),
      ),
      appBar: AppBar(
        toolbarHeight: 48,
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 4,
        title: _activeServer == null
            ? null
            : Builder(
                builder: (ctx) => InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    final box = ctx.findRenderObject() as RenderBox?;
                    if (box == null) return;
                    final origin = box.localToGlobal(Offset.zero);
                    _openServerSwitcherAt(
                      ctx,
                      Offset(origin.dx, origin.dy + box.size.height + 4),
                    );
                  },
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _serverFavicon(
                          _activeServer!.baseUrl,
                          _activeServer!.type,
                          size: 18,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            _activeServer!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        actions: [
          if (ref.watch(settingsProvider.select((s) => s.incognitoMode)))
            IconButton(
              icon: Icon(
                Icons.visibility_off_outlined,
                size: 19,
                color: Theme.of(context).colorScheme.primary,
              ),
              tooltip: T.incognitoActiveBadge,
              onPressed: () => ref
                  .read(settingsProvider.notifier)
                  .setIncognitoMode(false),
            ),
          Builder(
            builder: (ctx) => IconButton(
              icon: const Icon(Icons.explore_outlined, size: 21),
              tooltip: T.explore,
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
      body: AdaptiveNavShell(
        destinations: wideDestinations,
        body: Builder(
          builder: (ctx) => GestureDetector(
            onHorizontalDragStart: (details) {
              _horizontalDragStartX = details.localPosition.dx;
            },
            onHorizontalDragCancel: () => _horizontalDragStartX = null,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity;
              if (velocity == null) return;
              final width = MediaQuery.sizeOf(ctx).width;
              final startX = _horizontalDragStartX;
              _horizontalDragStartX = null;
              // 边缘切站是可选手势：默认关闭时行为与之前完全一致。
              // 只认 24dp 以内起手，避免用户想开侧栏时被莫名切站。
              if (ref.read(settingsProvider).edgeSwipeSwitchServer &&
                  startX != null) {
                if (startX <= 24 && velocity > 300) {
                  _switchAdjacentServer(-1);
                  return;
                }
                if (startX >= width - 24 && velocity < -300) {
                  _switchAdjacentServer(1);
                  return;
                }
              }
              if (velocity > 100) {
                if (Scaffold.of(ctx).hasDrawer) {
                  Scaffold.of(ctx).openDrawer();
                }
              } else if (velocity < -100) {
                if (Scaffold.of(ctx).hasEndDrawer) {
                  Scaffold.of(ctx).openEndDrawer();
                }
              }
            },
            child: servers.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.image_search,
                            size: 64,
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withOpacity(0.3)),
                        const SizedBox(height: 16),
                        Text(T.noPostsYet,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withOpacity(0.5))),
                        const SizedBox(height: 8),
                        Text(T.addBooruServer,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withOpacity(0.3))),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: () => context.push('/servers'),
                          icon: const Icon(Icons.add),
                          label: Text(T.addServer),
                        ),
                      ],
                    ),
                  )
                : HomeContent(favicon: _faviconWidget()),
          ),
        ),
      ),
    );
  }
}
