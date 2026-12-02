// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/single_post_lookup.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/privacy/app_lock_store.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/server_pins_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/provider/download_foreground.dart';
import 'package:boorunova/presentation/provider/download_notifications.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';
import 'package:boorunova/presentation/provider/dynamic_shortcuts_coordinator.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';
import 'package:boorunova/presentation/provider/privacy_screen.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/router.dart';
import 'package:boorunova/presentation/screens/settings/cloudflare_verification_dialog.dart';
import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:boorunova/presentation/widgets/common/app_lock_gate.dart';
import 'package:boorunova/presentation/widgets/common/brand_splash.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BooruNova extends ConsumerStatefulWidget {
  const BooruNova({super.key, this.bootError});

  /// 启动阶段（打开本地存储）的失败原因。非 null 时只渲染降级页：
  /// 此刻**不能**碰任何 Riverpod provider —— 它们全都要读 Hive，一读就崩。
  final Object? bootError;

  @override
  ConsumerState<BooruNova> createState() => _BooruNovaState();
}

class _BooruNovaState extends ConsumerState<BooruNova>
    with WidgetsBindingObserver {
  bool _splashVisible = true;
  bool _locked = false;
  DateTime? _pausedAt;

  /// 启动期「数据已隔离」提示需要 MaterialApp 之上的出口
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late final DownloadNotificationCoordinator _downloadNotifications;
  StreamSubscription<CloudflareChallengeEvent>? _cloudflareSub;
  StreamSubscription<IncomingIntentPayload>? _intentSub;
  final PendingIntentGate _intentGate = PendingIntentGate();
  bool _showingCloudflare = false;
  late final DownloadForegroundController _foregroundDownloads;
  Timer? _androidSyncDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _downloadNotifications = DownloadNotificationCoordinator(
      backend: ref.read(downloadNotificationBackendProvider),
    );
    _foregroundDownloads = DownloadForegroundController(
      platform: ref.read(downloadForegroundPlatformProvider),
    );
    _cloudflareSub =
        CloudflareChallengeBus.stream.listen(_onCloudflareChallenge);
    if (widget.bootError != null) return;
    final intentPlatform = ref.read(incomingIntentPlatformProvider);
    _intentSub = intentPlatform.onIntent.listen(_onIncomingIntent);
    unawaited(intentPlatform.getInitialIntent().then((initial) {
      if (initial != null && mounted) _onIncomingIntent(initial);
    }));
    // 设置里已开启通知时静默初始化插件；权限不会在这里重复申请。
    if (ref.read(settingsProvider).downloadNotifications) {
      unawaited(
        ref.read(downloadNotificationBackendProvider).ensureReady(),
      );
    }
    if (ref.read(settingsProvider).privacyScreen) {
      unawaited(ref.read(privacyScreenPlatformProvider).setEnabled(true));
    }
    if (ref.read(settingsProvider).appLockEnabled) {
      unawaited(_lockIfPinConfigured());
    }
    // 下载中心：把事件出口接到 Riverpod 的 TransferCenter 上（所有下载入口
    // 都经过 ImageDownloader，只在这里注入一次）。
    ImageDownloader.transferSink = ref.read(downloadTransfersProvider.notifier);
    // 启动后异步同步桌面画框小组件与动态快捷方式（100% 离线本地数据，零网络请求）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scheduleAndroidIntegrationsSync();
    });
    // Hive 从损坏的 box 里恢复过：一次性告诉用户，而不是让他以为数据凭空消失。
    if (HiveSetup.recoveredFromCorruption) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(T.recoveredDataHint),
            duration: const Duration(seconds: 8),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.bootError == null &&
        identical(
          ImageDownloader.transferSink,
          ref.read(downloadTransfersProvider.notifier),
        )) {
      ImageDownloader.transferSink = null;
    }
    _androidSyncDebounce?.cancel();
    _downloadNotifications.dispose();
    unawaited(_cloudflareSub?.cancel());
    unawaited(_intentSub?.cancel());
    unawaited(_foregroundDownloads.stop());
    super.dispose();
  }

  void _onIncomingIntent(IncomingIntentPayload payload) {
    final ready = _intentGate.submit(
      payload,
      locked: _locked,
      splashVisible: _splashVisible,
    );
    if (ready != null) {
      unawaited(_dispatchIncomingIntent(ready));
    }
  }

  void _flushPendingIntent() {
    final ready = _intentGate.flushIfReady(
      locked: _locked,
      splashVisible: _splashVisible,
    );
    if (ready != null) {
      unawaited(_dispatchIncomingIntent(ready));
    }
  }

  Future<void> _dispatchIncomingIntent(IncomingIntentPayload payload) async {
    if (!mounted || widget.bootError != null) return;
    final servers = ref.read(userServerRepoProvider).getAll();
    final action = resolveIncomingIntent(payload, servers);
    final router = ref.read(routerProvider);
    switch (action.kind) {
      case IncomingIntentActionKind.reverseSearchImage:
        final path = action.imagePath;
        if (path != null && path.isNotEmpty) {
          unawaited(router.push('/reverse-search', extra: {'imagePath': path}));
        }
      case IncomingIntentActionKind.openBooruPost:
        final target = action.postTarget;
        if (target == null) return;
        final lookup = SinglePostLookupService(
          registry: ref.read(booruRegistryProvider),
        );
        final res = await lookup.lookup(
          target: target,
          configuredServers: servers,
          safeMode: ref.read(settingsProvider).safeMode,
        );
        if (!mounted) return;
        if (res.blockedBySafeMode) {
          _messengerKey.currentState?.showSnackBar(
            SnackBar(content: Text(T.reverseSafeModeHidden)),
          );
          return;
        }
        final post = res.post;
        if (post == null) {
          _messengerKey.currentState?.showSnackBar(
            SnackBar(content: Text(T.reversePostNotFound)),
          );
          return;
        }
        unawaited(router.push('/post/${post.id}/detail', extra: post));
      case IncomingIntentActionKind.scanServerUrl:
        final url = action.url;
        if (url != null && url.isNotEmpty) {
          unawaited(router.push('/servers/scan', extra: {'initialUrl': url}));
        }
      case IncomingIntentActionKind.importSourcePack:
        final rawPack = action.sourcePackRaw;
        if (rawPack != null && rawPack.isNotEmpty) {
          ref.read(pendingSourcePackImportProvider.notifier).state = rawPack;
          unawaited(router.push('/servers'));
        }
      case IncomingIntentActionKind.openRoute:
        final route = action.routePath;
        if (route != null && route.isNotEmpty) {
          unawaited(router.push(route));
        }
      case IncomingIntentActionKind.openFavoritePost:
        final pid = action.postId;
        if (pid != null && pid.isNotEmpty) {
          final favs = ref.read(userFavoritesRepoProvider).getAll();
          final matched = favs.where((p) =>
              p.id == pid &&
              ((action.serverId?.isEmpty ?? true) ||
                  p.serverId == action.serverId));
          if (matched.isNotEmpty) {
            final summary = PostSummary.fromBooruPost(matched.first);
            unawaited(router.push('/post/${summary.id}/detail', extra: summary));
          } else {
            unawaited(router.push('/favorites'));
          }
        }
      case IncomingIntentActionKind.switchServer:
        final sid = action.serverId;
        if (sid != null && sid.isNotEmpty) {
          ref.read(pendingServerSwitchProvider.notifier).state = sid;
          router.go('/');
        }
      case IncomingIntentActionKind.runSearch:
        final q = action.searchQuery;
        if (q != null && q.isNotEmpty) {
          unawaited(router.push('/search', extra: {'initialQuery': q}));
        }
      case IncomingIntentActionKind.toggleIncognito:
        final cur = ref.read(settingsProvider).incognitoMode;
        await ref.read(settingsProvider.notifier).setIncognitoMode(!cur);
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              !cur ? T.incognitoEnabledToast : T.incognitoDisabledToast,
            ),
          ),
        );
      case IncomingIntentActionKind.none:
        break;
    }
  }

  void _scheduleAndroidIntegrationsSync() {
    if (widget.bootError != null || !mounted) return;
    _androidSyncDebounce?.cancel();
    _androidSyncDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted || widget.bootError != null) return;
      unawaited(_syncHomeWidget());
      unawaited(_syncDynamicShortcuts());
    });
  }

  Future<void> _syncDynamicShortcuts() async {
    if (widget.bootError != null || !mounted) return;
    final settings = ref.read(settingsProvider);
    final servers = ref.read(userServerRepoProvider).getAll();
    final pinnedIds = ref.read(serverPinsRepoProvider).ids;
    final savedSearches = ref.read(savedSearchRepoProvider).getAll();
    await syncDynamicShortcuts(
      platform: ref.read(appShortcutsPlatformProvider),
      servers: servers,
      pinnedIds: pinnedIds,
      savedSearches: savedSearches,
      locked: settings.appLockEnabled,
      incognito: settings.incognitoMode,
    );
  }

  Future<void> _syncHomeWidget() async {
    if (widget.bootError != null || !mounted) return;
    final settings = ref.read(settingsProvider);
    final locked = settings.appLockEnabled || settings.incognitoMode;
    final platform = ref.read(homeWidgetPlatformProvider);
    if (locked || settings.widgetFeedMode == WidgetFeedMode.disabled) {
      await platform.syncFeed(const [], locked: locked);
      return;
    }
    final favs = ref.read(userFavoritesRepoProvider).getAll();
    final cachedPaths = <String, String?>{};
    for (final post in favs.take(48)) {
      final summary = PostSummary.fromBooruPost(post);
      final key = postKeyOf(summary);
      for (final url in <String>[post.sampleUrl, post.thumbnailUrl]) {
        if (url.isEmpty) continue;
        try {
          final f = await getCachedImageFile(url);
          if (f != null && f.existsSync()) {
            cachedPaths[key] = f.path;
            break;
          }
        } catch (_) {}
      }
    }
    final entries = selectWidgetEntries(
      favs,
      mode: settings.widgetFeedMode,
      cachedFilesByPostKey: cachedPaths,
    );
    await platform.syncFeed(entries, locked: false);
  }

  Future<void> _lockIfPinConfigured() async {
    final hasPin = await ref.read(appLockStoreProvider).hasPin();
    if (hasPin && mounted && ref.read(settingsProvider).appLockEnabled) {
      setState(() => _locked = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 进后台/被杀前把待写数据落盘：Hive 的写入是异步的，不 flush 的话
    // 进程被回收会丢掉最后几笔（收藏、历史、下载记录）。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _pausedAt = DateTime.now();
      unawaited(HiveSetup.flush());
    } else if (state == AppLifecycleState.resumed && widget.bootError == null) {
      final settings = ref.read(settingsProvider);
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (settings.appLockEnabled && pausedAt != null) {
        final elapsed = DateTime.now().difference(pausedAt).inSeconds;
        if (elapsed >= settings.appLockTimeoutSeconds) {
          unawaited(_lockIfPinConfigured());
        }
      }
    }
  }

  void _syncForegroundService() {
    final settings = ref.read(settingsProvider);
    final running = ref
        .read(downloadTransfersProvider)
        .where((t) => t.state == TransferState.running)
        .length;
    unawaited(_foregroundDownloads.sync(
      enabled: settings.downloadForegroundService,
      runningCount: running,
    ));
  }

  Future<void> _onCloudflareChallenge(
    CloudflareChallengeEvent event,
  ) async {
    if (_showingCloudflare || !mounted) return;
    final context = navigatorKey.currentContext;
    if (context == null) return;
    _showingCloudflare = true;
    bool? verified;
    try {
      verified = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CloudflareVerificationDialog(uri: event.uri),
      );
    } finally {
      _showingCloudflare = false;
    }
    if ((verified ?? false) && mounted) {
      CloudflareChallengeBus.notifyVerified(event.uri);
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(T.cloudflareVerifiedRetry)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bootError = widget.bootError;
    if (bootError != null) return _BootFailureApp(error: bootError);

    // 下载终态 → 通知；进行中 → Android 前台服务。
    // 批量下载的短时间内多个终态会被 coordinator 合并成一条通知。
    ref.listen<List<TransferItem>>(downloadTransfersProvider, (previous, next) {
      final settings = ref.read(settingsProvider);
      final running =
          next.where((t) => t.state == TransferState.running).length;
      unawaited(_foregroundDownloads.sync(
        enabled: settings.downloadForegroundService,
        runningCount: running,
      ));
      if (!settings.downloadNotifications) return;
      final before = <String, TransferState>{
        for (final item in previous ?? const <TransferItem>[])
          item.key: item.state,
      };
      for (final item in next) {
        final old = before[item.key];
        if (old == item.state) continue;
        if (item.state == TransferState.done) {
          _downloadNotifications.record(success: true);
        } else if (item.state == TransferState.failed) {
          _downloadNotifications.record(success: false);
        }
      }
    });

    // 开关本身变化时也要同步一次：关掉前台服务不能等下一次下载事件。
    ref.listen<bool>(
      settingsProvider.select((s) => s.downloadForegroundService),
      (previous, next) => _syncForegroundService(),
    );
    ref.listen<bool>(
      settingsProvider.select((s) => s.privacyScreen),
      (previous, next) => unawaited(
        ref.read(privacyScreenPlatformProvider).setEnabled(next),
      ),
    );
    ref.listen<({WidgetFeedMode mode, bool locked})>(
      settingsProvider.select((s) => (
            mode: s.widgetFeedMode,
            locked: s.appLockEnabled || s.incognitoMode,
          )),
      (previous, next) => _scheduleAndroidIntegrationsSync(),
    );
    ref.listen<UserFavoritesRepo>(
      userFavoritesRepoProvider,
      (previous, next) => _scheduleAndroidIntegrationsSync(),
    );
    ref.listen<UserServerRepo>(
      userServerRepoProvider,
      (previous, next) => _scheduleAndroidIntegrationsSync(),
    );
    ref.listen<ServerPinsRepo>(
      serverPinsRepoProvider,
      (previous, next) => _scheduleAndroidIntegrationsSync(),
    );
    ref.listen<SavedSearchRepo>(
      savedSearchRepoProvider,
      (previous, next) => _scheduleAndroidIntegrationsSync(),
    );

    final router = ref.watch(routerProvider);
    // 分字段 select：改列数/下载质量等与外观无关的设置时，不再重建整个
    // MaterialApp（连带 3 份 ThemeData）。主题的唯一来源就是 settings。
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final accent = ref.watch(settingsProvider.select((s) => s.accentColor));
    final amoled = ref.watch(settingsProvider.select((s) => s.amoledBlack));
    final uiScale = ref.watch(settingsProvider.select((s) => s.uiScale));
    final language = ref.watch(settingsProvider.select((s) => s.language));

    // 同步静态文案语言；locale 作为 key 使语言切换时整树重建，
    // 所有读取 T.xxx 的界面随之刷新。
    // 副作用的取舍：换 key 会重建 go_router 维护的路由 State（如深层编辑页、
    // 引导进度）。为抵消这一点，引导页等需要跨重建保留的状态已提升到
    // Riverpod provider（见 onboarding 状态），并给路由页面提供稳定 key。
    // 'system' 要在这里算成真实语言：T 是静态类，不看 MaterialApp 的 locale
    final effective = resolveLanguage(
      language,
      WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
    );
    T.setLocale(effective);
    final materialLocale = switch (effective) {
      'en' => const Locale('en', 'US'),
      'zh_Hant' => const Locale('zh', 'TW'),
      'ja' => const Locale('ja', 'JP'),
      'ko' => const Locale('ko', 'KR'),
      _ => const Locale('zh', 'CN'),
    };

    // Stack 在 MaterialApp 之外，无 Directionality 祖先，需显式指定
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        MaterialApp.router(
          title: 'BooruNova',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _AppScrollBehavior(),
          scaffoldMessengerKey: _messengerKey,
          routerConfig: router,
          // 字号缩放：与系统字号相乘（系统 1.3 × 应用 1.15 = 1.495），
          // 而不是互相覆盖——用户调大系统字号后，应用里的小字也应该跟着大。
          builder: (context, child) {
            final media = MediaQuery.of(context);
            final systemScale = media.textScaler.scale(1.0);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(
                  AppDimens.clampTextScale(systemScale, uiScale),
                ),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          theme: AppTheme.lightFor(accent, mode: themeMode),
          darkTheme: AppTheme.darkFor(themeMode, accent, amoled: amoled),
          themeMode: _resolveThemeMode(themeMode),
          locale: materialLocale,
          supportedLocales: const [
            Locale('zh', 'CN'),
            Locale('zh', 'TW'),
            Locale('zh'),
            Locale('en', 'US'),
            Locale('ja', 'JP'),
            Locale('ja'),
            Locale('ko', 'KR'),
            Locale('ko'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        ),
        // 应用隐私锁遮罩（位于 MaterialApp 之上、开屏动画之下）
        if (_locked)
          AppLockGate(
            store: ref.read(appLockStoreProvider),
            dark: _resolveDark(themeMode),
            onUnlocked: () {
              if (mounted) {
                setState(() => _locked = false);
                _flushPendingIntent();
              }
            },
          ),
        // 开头动画：原生 splash 后的品牌过渡，播完自动移除
        if (_splashVisible)
          BrandSplash(
            // 依据当前主题判断明暗；BrandSplash 在 MaterialApp 外拿不到 Theme
            dark: _resolveDark(themeMode),
            onFinished: () {
              if (mounted) {
                setState(() => _splashVisible = false);
                _flushPendingIntent();
              }
            },
          ),
      ],
    );
  }

  ThemeMode _resolveThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.light:
      case AppThemeMode.sepia:
        return ThemeMode.light;
      case AppThemeMode.dark:
      case AppThemeMode.midnight:
      case AppThemeMode.nord:
      case AppThemeMode.rose:
      case AppThemeMode.forest:
        return ThemeMode.dark;
    }
  }

  /// BrandSplash 深色判断：显式暗色主题视为深色；system 跟随系统明暗。
  bool _resolveDark(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
      case AppThemeMode.sepia:
        return false;
      case AppThemeMode.dark:
      case AppThemeMode.midnight:
      case AppThemeMode.nord:
      case AppThemeMode.rose:
      case AppThemeMode.forest:
        return true;
      case AppThemeMode.system:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    }
  }
}

/// 跨端滚动行为：桌面端支持鼠标/触控板流畅滚动并消除 Android 式的生硬拉边光晕。
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (DesktopFileActions.isDesktop) return child;
    return super.buildOverscrollIndicator(context, child, details);
  }
}

/// 本地存储打不开时的降级页。
///
/// 它必须完全独立于 Riverpod 与 Hive —— 这正是它能显示出来的前提。
/// 同时按系统明暗给一套最简主题，避免依赖 settings（那也要读 Hive）。
class _BootFailureApp extends StatelessWidget {
  const _BootFailureApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    // 降级页早于 settings 可读（Hive 打不开），也就早于正常流程里的
    // T.setLocale；不在这里按系统语言补一次，英文系统用户会看到一页中文。
    // 口径与 MaterialApp 的 locale 解析一致：只有系统语言是 en 才用英文，
    // 其余（含不支持的语言）都回落中文。
    T.setLocale(resolveLanguage(
      kLanguageSystem,
      WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
    ));
    final dark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF951EE5),
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorScheme: scheme),
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.storage_rounded, size: 56, color: scheme.error),
                const SizedBox(height: 16),
                Text(T.bootFailedTitle,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    )),
                const SizedBox(height: 8),
                Text(
                  T.bootFailedHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                // 原始错误留给开发者排查，不翻译
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant.withOpacity(0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
