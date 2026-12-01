// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const Object _unset = Object();

String? _optString(Object? v) => v is String ? v : null;
String _str(Object? v, String fallback) => v is String ? v : fallback;
bool _bool(Object? v, bool fallback) => v is bool ? v : fallback;
int _int(Object? v, int fallback) => v is num ? v.toInt() : fallback;
double _double(Object? v, double fallback) =>
    v is num ? v.toDouble() : fallback;

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.defaultServerId,
    this.dohEnabled = false,
    this.dohEndpoint = kDefaultDohEndpoint,
    this.viewerSwipeMode = true,
    this.edgeSwipeSwitchServer = false,
    this.viewerFit = 'contain',
    this.videoLooping = false,
    this.slideshowInterval = 3,
    this.viewerPreloadCount = defaultViewerPreloadCount,
    this.swipeDownAction = 'close',
    this.dismissDirection = 'down',
    this.previewQuality = 'sample',
    this.downloadConcurrency = defaultDownloadConcurrency,
    this.downloadQuality = 'original',
    this.downloadNotifications = false,
    this.wifiOnlyDownloads = false,
    this.downloadForegroundService = false,
    this.accentColor = 0xFF1976D2,
    this.tapAction = 'detail',
    this.doubleTapAction = 'zoom',
    this.longPressAction = 'fav',
    this.gridLongPressAction = 'menu',
    this.downloadPath = '',
    this.downloadFilenameTemplate = '',
    this.downloadTagSidecar = 'none',
    this.reduceAnimations = false,
    this.amoledBlack = false,
    this.glassBlur = true,
    this.gridColumns = defaultGridColumns,
    this.videoFeedLayout = 'card',
    this.uiScale = 1.0,
    this.tagSuggestionLimit = defaultTagSuggestionLimit,
    this.tagDisplayMode = 'bilingual',
    this.language = 'zh',
    this.onboardingComplete = false,
    this.safeMode = false,
    this.ageConfirmed = false,
    this.privacyScreen = false,
    this.incognitoMode = false,
    this.appLockEnabled = false,
    this.appLockTimeoutSeconds = 0,
    this.blacklistMode = 'hide',
    this.diskCacheMaxMb = defaultDiskCacheMaxMb,
    this.pinFavoriteThumbnails = true,
    this.syncRemoteFavorites = false,
    this.widgetFeedMode = WidgetFeedMode.safeFavoritesOnly,
    this.historyMaxEntries = defaultHistoryMaxEntries,
    this.masterDetailSplit = true,
    this.viewerReadingMode = 'pager',
    this.webtoonStripGap = 0.0,
    this.mangaFirstPageSolo = true,
    this.viewerFilmstripVisible = true,
    this.videoEngine = 'mpv',
    this.cronetEnabled = true,
    this.proxyMode = 'none',
    this.proxyHost = '127.0.0.1',
    this.proxyPort = 7890,
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawDoh = _str(json['dohEndpoint'], '').trim();
    final rawDismiss = _optString(json['dismissDirection']);
    final rawGridLongPress = _optString(json['gridLongPressAction']);
    return AppSettings(
      themeMode: AppThemeMode.values.firstWhere(
        (m) => m.name == json['themeMode'],
        orElse: () => AppThemeMode.system,
      ),
      defaultServerId: _optString(json['defaultServerId']),
      dohEnabled: json['dohEnabled'] == true,
      dohEndpoint: rawDoh.isEmpty ? kDefaultDohEndpoint : rawDoh,
      viewerSwipeMode: _bool(json['viewerSwipeMode'], true),
      edgeSwipeSwitchServer: _bool(json['edgeSwipeSwitchServer'], false),
      viewerFit: json['viewerFit'] == 'cover' ? 'cover' : 'contain',
      videoLooping: _bool(json['videoLooping'], false),
      slideshowInterval: _int(json['slideshowInterval'], 3).clamp(1, 60),
      viewerPreloadCount:
          _int(json['viewerPreloadCount'], defaultViewerPreloadCount)
              .clamp(minViewerPreloadCount, maxViewerPreloadCount),
      swipeDownAction: _str(json['swipeDownAction'], 'close'),
      dismissDirection: const ['down', 'up', 'both'].contains(rawDismiss)
          ? rawDismiss!
          : 'down',
      // 默认 sample：查看器加载缩略级别的图省流量（原行为就是 mediaUrlOf
      // 优先给 sample，这里只是把它变成一个可配置项）
      previewQuality: _str(json['previewQuality'], 'sample'),
      // 老设置没有这个键 → 默认 3（与改动前写死的并发一致）
      downloadConcurrency:
          _int(json['downloadConcurrency'], defaultDownloadConcurrency)
              .clamp(minDownloadConcurrency, maxDownloadConcurrency),
      downloadQuality: _str(json['downloadQuality'], 'original'),
      downloadNotifications: _bool(json['downloadNotifications'], false),
      wifiOnlyDownloads: _bool(json['wifiOnlyDownloads'], false),
      downloadForegroundService:
          _bool(json['downloadForegroundService'], false),
      accentColor: _int(json['accentColor'], 0xFF1976D2),
      tapAction: _str(json['tapAction'], 'detail'),
      doubleTapAction: _str(json['doubleTapAction'], 'zoom'),
      longPressAction: _str(json['longPressAction'], 'fav'),
      gridLongPressAction:
          const ['menu', 'peek', 'none'].contains(rawGridLongPress)
              ? rawGridLongPress!
              : 'menu',
      downloadPath: _str(json['downloadPath'], ''),
      downloadFilenameTemplate: _str(json['downloadFilenameTemplate'], ''),
      downloadTagSidecar:
          const ['none', 'txt', 'json'].contains(json['downloadTagSidecar'])
              ? json['downloadTagSidecar'] as String
              : 'none',
      reduceAnimations: _bool(json['reduceAnimations'], false),
      // 老设置没有这两个键：纯黑关闭、玻璃模糊开启（保持既有观感）
      amoledBlack: _bool(json['amoledBlack'], false),
      glassBlur: _bool(json['glassBlur'], true),
      gridColumns: _int(json['gridColumns'], defaultGridColumns)
          .clamp(minGridColumns, maxGridColumns),
      videoFeedLayout: json['videoFeedLayout'] == 'grid' ? 'grid' : 'card',
      // 字号缩放：0.8–1.4 之间夹紧，越界值回落到 1.0
      uiScale: _double(json['uiScale'], 1.0).clamp(0.8, 1.4),
      // 此前这个设置只活在内存里（全应用唯一不持久化的设置）
      tagSuggestionLimit:
          _int(json['tagSuggestionLimit'], defaultTagSuggestionLimit)
              .clamp(minTagSuggestionLimit, maxTagSuggestionLimit),
      tagDisplayMode: const ['original', 'bilingual', 'translated']
              .contains(json['tagDisplayMode'])
          ? json['tagDisplayMode'] as String
          : 'bilingual',
      language: _str(json['language'], 'zh'),
      onboardingComplete: _bool(json['onboardingComplete'], false),
      // 老设置缺键时默认关闭安全模式、未确认年龄，保留已有显式值。
      safeMode: _bool(json['safeMode'], false),
      ageConfirmed: _bool(json['ageConfirmed'], false),
      privacyScreen: _bool(json['privacyScreen'], false),
      incognitoMode: _bool(json['incognitoMode'], false),
      appLockEnabled: _bool(json['appLockEnabled'], false),
      appLockTimeoutSeconds:
          _int(json['appLockTimeoutSeconds'], 0).clamp(0, 3600),
      blacklistMode: json['blacklistMode'] == 'blur' ? 'blur' : 'hide',
      diskCacheMaxMb: _normalizeDiskCacheQuotaMb(
        _int(json['diskCacheMaxMb'], defaultDiskCacheMaxMb),
      ),
      pinFavoriteThumbnails: _bool(json['pinFavoriteThumbnails'], true),
      syncRemoteFavorites: _bool(json['syncRemoteFavorites'], false),
      widgetFeedMode: WidgetFeedMode.fromWire(_optString(json['widgetFeedMode'])),
      historyMaxEntries: _normalizeHistoryMaxEntries(
        _int(json['historyMaxEntries'], defaultHistoryMaxEntries),
      ),
      masterDetailSplit: _bool(json['masterDetailSplit'], true),
      viewerReadingMode: const [
        'pager',
        'webtoonStrip',
        'mangaLtr',
        'mangaRtl',
      ].contains(json['viewerReadingMode'])
          ? json['viewerReadingMode'] as String
          : 'pager',
      webtoonStripGap:
          _double(json['webtoonStripGap'], 0.0) >= 4.0 ? 8.0 : 0.0,
      mangaFirstPageSolo: _bool(json['mangaFirstPageSolo'], true),
      viewerFilmstripVisible: _bool(json['viewerFilmstripVisible'], true),
      videoEngine: json['videoEngine'] == 'system' ? 'system' : 'mpv',
      cronetEnabled: _bool(json['cronetEnabled'], true),
      proxyMode: const ['none', 'http', 'socks5'].contains(json['proxyMode'])
          ? json['proxyMode'] as String
          : 'none',
      proxyHost: _str(json['proxyHost'], '127.0.0.1').trim().isEmpty
          ? '127.0.0.1'
          : _str(json['proxyHost'], '127.0.0.1').trim(),
      proxyPort: _int(json['proxyPort'], 7890).clamp(1, 65535),
    );
  }

  final AppThemeMode themeMode;
  final String? defaultServerId;
  final bool dohEnabled;

  /// DoH 端点 URL（IP 直连，避免依赖系统 DNS）。
  final String dohEndpoint;

  final bool viewerSwipeMode;

  /// 首页左右边缘横滑切换站点（默认关闭，避免与侧栏边缘手势冲突）。
  final bool edgeSwipeSwitchServer;

  /// 查看器图片的填充方式：`contain`（完整显示）/ `cover`（铺满裁切）。
  final String viewerFit;

  /// 视频播完后是否自动循环重播。
  final bool videoLooping;

  /// 视频站点列表布局：`card`（手机单列大图，默认）/ `grid`（手机双列卡片）。
  final String videoFeedLayout;
  final int slideshowInterval;

  /// 查看器预加载张数：当前页前后各预取多少张（0–3）。
  ///
  /// 只预取会真正显示的预览图（含站点级「预览用原图」口径），视频帖跳过。
  final int viewerPreloadCount;
  final String swipeDownAction;

  /// 查看器下滑动作的触发方向：`down` / `up` / `both`。
  final String dismissDirection;

  /// 查看器预览画质（`sample` / `original`）。
  final String previewQuality;

  final String downloadQuality;

  /// 下载完成/失败后是否发系统通知（默认关闭，开启时才申请通知权限）。
  final bool downloadNotifications;

  /// 是否只允许 Wi-Fi / 以太网下载。
  final bool wifiOnlyDownloads;

  /// 下载期间是否启动 Android 前台服务（常驻通知 + 进程保活）。
  final bool downloadForegroundService;

  /// 批量下载并发数（1–6）。默认 3：再多会同时打满带宽与相册写入，
  /// 再少在多图时明显变慢。
  final int downloadConcurrency;
  final int accentColor;
  final String tapAction;
  final String doubleTapAction;
  final String longPressAction;

  /// 网格瓦片长按：`menu` 快捷菜单 / `peek` 速览 / `none` 无动作。
  final String gridLongPressAction;
  final String downloadPath;

  /// 下载子目录/文件名模板（空串 = 默认规则），支持 `{site}/{artist}/{id}_{character}`。
  final String downloadFilenameTemplate;

  /// 下载标签侧车文件：`none` / `txt` / `json`。
  final String downloadTagSidecar;
  final bool reduceAnimations;

  /// 纯黑外观（AMOLED）：深色/午夜主题下把底色压到 #000000。
  /// 与主题模式独立：用户可能想用午夜但不要纯黑（纯黑在部分屏幕上有拖影）。
  final bool amoledBlack;

  /// 液态玻璃的实时模糊。与「减少动画」解耦：想省电关模糊时，
  /// 不必连带把页面转场也关掉。
  final bool glassBlur;

  /// 瀑布流列数（2–6）。此前是内存 StateProvider，杀进程即重置回 3，
  /// 用户调好的布局留不住。clamp 兜住损坏数据，越界值回落到 3。
  final int gridColumns;

  /// 界面字号缩放（0.8–1.4）。与系统字号相乘，互不覆盖。
  final double uiScale;

  /// 标签建议条数（4–20）。
  final int tagSuggestionLimit;

  /// 标签显示模式：`original`（仅原名）/ `bilingual`（双语对照）/ `translated`（优先译名）。
  final String tagDisplayMode;

  /// 界面语言设置：'zh' | 'en' | 'system'。
  ///
  /// 'system' 是**设置值**而不是最终语言：真实语言要用 [resolveLanguage]
  /// 结合系统语言算出来（OPT §5.1）。
  final String language;

  /// 首次启动引导是否已完成
  final bool onboardingComplete;

  /// 安全模式：浏览默认只取安全档内容。
  ///
  /// 默认关闭。关闭它需要先完成本地年龄确认——见 [ageConfirmed]。
  final bool safeMode;

  /// 是否已在本机完成年龄确认（无账号，纯本地）。
  final bool ageConfirmed;

  /// 防截屏与多任务切换界面隐藏画面（Android FLAG_SECURE）。
  final bool privacyScreen;

  /// 无痕浏览：开启期间不记录浏览历史与搜索历史。
  final bool incognitoMode;

  /// 本地应用 PIN 锁开关与后台自动锁定超时（秒；0 表示切后台立刻锁定）。
  final bool appLockEnabled;
  final int appLockTimeoutSeconds;

  /// 黑名单处理模式：`hide`（彻底隐藏，默认）/ `blur`（毛玻璃折叠，点击可单次揭开）。
  final String blacklistMode;

  /// 磁盘图片缓存上限（MB，256 / 512 / 1024 / 2048）。
  final int diskCacheMaxMb;

  /// 自动 LRU 清理时是否优先保护已收藏作品的缩略图。
  final bool pinFavoriteThumbnails;

  /// 收藏时是否可选同步推送到已认证的远端站点账号（默认关闭，严格本地优先）。
  final bool syncRemoteFavorites;

  /// Android 桌面画框小组件内容模式（默认仅安全档本地收藏）。
  final WidgetFeedMode widgetFeedMode;

  /// 浏览历史保留条数上限（200 / 1000 / 2000 / 5000）。
  final int historyMaxEntries;

  /// 平板 / 宽屏（>= 840dp）是否启用主从双栏分屏预览面板。
  final bool masterDetailSplit;

  /// 查看器阅读模式：`pager`（单页）/ `webtoonStrip`（纵向条漫）/ `mangaLtr` / `mangaRtl`。
  final String viewerReadingMode;

  /// 条漫模式页间留白（0.0 无缝 / 8.0 分隔）。
  final double webtoonStripGap;

  /// 漫画对开模式首页（封面）是否单独居中显示。
  final bool mangaFirstPageSolo;

  /// 查看器底部缩略图胶片条是否默认显示。
  final bool viewerFilmstripVisible;

  /// 视频播放内核：`mpv`（libmpv 全格式硬解）/ `system`（系统 ExoPlayer）。
  final String videoEngine;

  /// Android 端启用 Chromium Cronet（HTTP/2 + HTTP/3 QUIC 多路复用）。
  final bool cronetEnabled;

  /// 网络代理模式：`none`（直连）/ `http` / `socks5`。
  final String proxyMode;
  final String proxyHost;
  final int proxyPort;

  AppSettings copyWith({
    AppThemeMode? themeMode,
    Object? defaultServerId = _unset,
    bool? dohEnabled,
    String? dohEndpoint,
    bool? viewerSwipeMode,
    bool? edgeSwipeSwitchServer,
    String? viewerFit,
    bool? videoLooping,
    int? slideshowInterval,
    int? viewerPreloadCount,
    String? swipeDownAction,
    String? dismissDirection,
    String? previewQuality,
    String? downloadQuality,
    bool? downloadNotifications,
    bool? wifiOnlyDownloads,
    bool? downloadForegroundService,
    int? downloadConcurrency,
    int? accentColor,
    String? tapAction,
    String? doubleTapAction,
    String? longPressAction,
    String? gridLongPressAction,
    String? downloadPath,
    String? downloadFilenameTemplate,
    String? downloadTagSidecar,
    bool? reduceAnimations,
    bool? amoledBlack,
    bool? glassBlur,
    int? gridColumns,
    String? videoFeedLayout,
    double? uiScale,
    int? tagSuggestionLimit,
    String? tagDisplayMode,
    String? language,
    bool? onboardingComplete,
    bool? safeMode,
    bool? ageConfirmed,
    bool? privacyScreen,
    bool? incognitoMode,
    bool? appLockEnabled,
    int? appLockTimeoutSeconds,
    String? blacklistMode,
    int? diskCacheMaxMb,
    bool? pinFavoriteThumbnails,
    bool? syncRemoteFavorites,
    WidgetFeedMode? widgetFeedMode,
    int? historyMaxEntries,
    bool? masterDetailSplit,
    String? viewerReadingMode,
    double? webtoonStripGap,
    bool? mangaFirstPageSolo,
    bool? viewerFilmstripVisible,
    String? videoEngine,
    bool? cronetEnabled,
    String? proxyMode,
    String? proxyHost,
    int? proxyPort,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        defaultServerId: identical(defaultServerId, _unset)
            ? this.defaultServerId
            : defaultServerId as String?,
        dohEnabled: dohEnabled ?? this.dohEnabled,
        dohEndpoint: dohEndpoint ?? this.dohEndpoint,
        viewerSwipeMode: viewerSwipeMode ?? this.viewerSwipeMode,
        edgeSwipeSwitchServer:
            edgeSwipeSwitchServer ?? this.edgeSwipeSwitchServer,
        viewerFit: viewerFit ?? this.viewerFit,
        videoLooping: videoLooping ?? this.videoLooping,
        slideshowInterval: slideshowInterval ?? this.slideshowInterval,
        viewerPreloadCount: viewerPreloadCount ?? this.viewerPreloadCount,
        swipeDownAction: swipeDownAction ?? this.swipeDownAction,
        dismissDirection: dismissDirection ?? this.dismissDirection,
        previewQuality: previewQuality ?? this.previewQuality,
        downloadQuality: downloadQuality ?? this.downloadQuality,
        downloadNotifications:
            downloadNotifications ?? this.downloadNotifications,
        wifiOnlyDownloads: wifiOnlyDownloads ?? this.wifiOnlyDownloads,
        downloadForegroundService:
            downloadForegroundService ?? this.downloadForegroundService,
        downloadConcurrency: downloadConcurrency ?? this.downloadConcurrency,
        accentColor: accentColor ?? this.accentColor,
        tapAction: tapAction ?? this.tapAction,
        doubleTapAction: doubleTapAction ?? this.doubleTapAction,
        longPressAction: longPressAction ?? this.longPressAction,
        gridLongPressAction: gridLongPressAction ?? this.gridLongPressAction,
        downloadPath: downloadPath ?? this.downloadPath,
        downloadFilenameTemplate:
            downloadFilenameTemplate ?? this.downloadFilenameTemplate,
        downloadTagSidecar: downloadTagSidecar ?? this.downloadTagSidecar,
        reduceAnimations: reduceAnimations ?? this.reduceAnimations,
        amoledBlack: amoledBlack ?? this.amoledBlack,
        glassBlur: glassBlur ?? this.glassBlur,
        gridColumns: gridColumns ?? this.gridColumns,
        videoFeedLayout: videoFeedLayout ?? this.videoFeedLayout,
        uiScale: uiScale ?? this.uiScale,
        tagSuggestionLimit: tagSuggestionLimit ?? this.tagSuggestionLimit,
        tagDisplayMode: tagDisplayMode ?? this.tagDisplayMode,
        language: language ?? this.language,
        onboardingComplete: onboardingComplete ?? this.onboardingComplete,
        safeMode: safeMode ?? this.safeMode,
        ageConfirmed: ageConfirmed ?? this.ageConfirmed,
        privacyScreen: privacyScreen ?? this.privacyScreen,
        incognitoMode: incognitoMode ?? this.incognitoMode,
        appLockEnabled: appLockEnabled ?? this.appLockEnabled,
        appLockTimeoutSeconds:
            appLockTimeoutSeconds ?? this.appLockTimeoutSeconds,
        blacklistMode: blacklistMode ?? this.blacklistMode,
        diskCacheMaxMb: diskCacheMaxMb ?? this.diskCacheMaxMb,
        pinFavoriteThumbnails:
            pinFavoriteThumbnails ?? this.pinFavoriteThumbnails,
        syncRemoteFavorites: syncRemoteFavorites ?? this.syncRemoteFavorites,
        widgetFeedMode: widgetFeedMode ?? this.widgetFeedMode,
        historyMaxEntries: historyMaxEntries ?? this.historyMaxEntries,
        masterDetailSplit: masterDetailSplit ?? this.masterDetailSplit,
        viewerReadingMode: viewerReadingMode ?? this.viewerReadingMode,
        webtoonStripGap: webtoonStripGap ?? this.webtoonStripGap,
        mangaFirstPageSolo: mangaFirstPageSolo ?? this.mangaFirstPageSolo,
        viewerFilmstripVisible:
            viewerFilmstripVisible ?? this.viewerFilmstripVisible,
        videoEngine: videoEngine ?? this.videoEngine,
        cronetEnabled: cronetEnabled ?? this.cronetEnabled,
        proxyMode: proxyMode ?? this.proxyMode,
        proxyHost: proxyHost ?? this.proxyHost,
        proxyPort: proxyPort ?? this.proxyPort,
      );

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'defaultServerId': defaultServerId,
        'dohEnabled': dohEnabled,
        'dohEndpoint': dohEndpoint,
        'viewerSwipeMode': viewerSwipeMode,
        'edgeSwipeSwitchServer': edgeSwipeSwitchServer,
        'viewerFit': viewerFit,
        'videoLooping': videoLooping,
        'slideshowInterval': slideshowInterval,
        'viewerPreloadCount': viewerPreloadCount,
        'swipeDownAction': swipeDownAction,
        'dismissDirection': dismissDirection,
        'previewQuality': previewQuality,
        'downloadQuality': downloadQuality,
        'downloadNotifications': downloadNotifications,
        'wifiOnlyDownloads': wifiOnlyDownloads,
        'downloadForegroundService': downloadForegroundService,
        'downloadConcurrency': downloadConcurrency,
        'accentColor': accentColor,
        'tapAction': tapAction,
        'doubleTapAction': doubleTapAction,
        'longPressAction': longPressAction,
        'gridLongPressAction': gridLongPressAction,
        'downloadPath': downloadPath,
        'downloadFilenameTemplate': downloadFilenameTemplate,
        'downloadTagSidecar': downloadTagSidecar,
        'reduceAnimations': reduceAnimations,
        'amoledBlack': amoledBlack,
        'glassBlur': glassBlur,
        'gridColumns': gridColumns,
        'videoFeedLayout': videoFeedLayout,
        'uiScale': uiScale,
        'tagSuggestionLimit': tagSuggestionLimit,
        'tagDisplayMode': tagDisplayMode,
        'language': language,
        'onboardingComplete': onboardingComplete,
        'safeMode': safeMode,
        'ageConfirmed': ageConfirmed,
        'privacyScreen': privacyScreen,
        'incognitoMode': incognitoMode,
        'appLockEnabled': appLockEnabled,
        'appLockTimeoutSeconds': appLockTimeoutSeconds,
        'blacklistMode': blacklistMode,
        'diskCacheMaxMb': diskCacheMaxMb,
        'pinFavoriteThumbnails': pinFavoriteThumbnails,
        'syncRemoteFavorites': syncRemoteFavorites,
        'widgetFeedMode': widgetFeedMode.wireValue,
        'historyMaxEntries': historyMaxEntries,
        'masterDetailSplit': masterDetailSplit,
        'viewerReadingMode': viewerReadingMode,
        'webtoonStripGap': webtoonStripGap,
        'mangaFirstPageSolo': mangaFirstPageSolo,
        'viewerFilmstripVisible': viewerFilmstripVisible,
        'videoEngine': videoEngine,
        'cronetEnabled': cronetEnabled,
        'proxyMode': proxyMode,
        'proxyHost': proxyHost,
        'proxyPort': proxyPort,
      };
}

/// 磁盘图片缓存可选配额（MB）。
const List<int> kDiskCacheQuotaOptionsMb = <int>[256, 512, 1024, 2048];
const int defaultDiskCacheMaxMb = 512;

int _normalizeDiskCacheQuotaMb(int raw) =>
    kDiskCacheQuotaOptionsMb.contains(raw) ? raw : defaultDiskCacheMaxMb;

/// 浏览历史可选保留上限（条）。
const List<int> kHistoryMaxEntriesOptions = <int>[200, 1000, 2000, 5000];
const int defaultHistoryMaxEntries = 2000;

int _normalizeHistoryMaxEntries(int raw) =>
    kHistoryMaxEntriesOptions.contains(raw) ? raw : defaultHistoryMaxEntries;

/// 搜索页「全部」选项的哨兵值：显式要求「不加评级过滤」。
///
/// 需要一个独立取值，是因为 `null` 已经在表达「用户没选，用默认」——
/// 两者混为一谈时，「全部」会被当成「用默认」，于是被站点偏好/安全模式
/// 过滤掉，UI 与实际行为不一致。
const String kRatingAny = 'any';

/// 界面语言设置里代表「跟随系统」的值。
const String kLanguageSystem = 'system';

/// 支持的显式界面语言码列表。
const Set<String> kSupportedLanguages = <String>{
  'zh',
  'zh_Hant',
  'en',
  'ja',
  'ko',
};

/// 把语言**设置值**解析成实际使用的规范化语言码（`zh` / `zh_Hant` / `en` / `ja` / `ko`）。
String resolveLanguage(String setting, String systemLanguageTag) {
  if (kSupportedLanguages.contains(setting)) return setting;
  final lower = systemLanguageTag.trim().toLowerCase();
  if (lower.startsWith('en')) return 'en';
  if (lower.startsWith('ja')) return 'ja';
  if (lower.startsWith('ko')) return 'ko';
  if (lower == 'zh_hant' ||
      lower.startsWith('zh-hant') ||
      lower.startsWith('zh-tw') ||
      lower.startsWith('zh_tw') ||
      lower.startsWith('zh-hk') ||
      lower.startsWith('zh_hk') ||
      lower.startsWith('zh-mo')) {
    return 'zh_Hant';
  }
  return 'zh';
}

/// 系统语言是否在应用支持范围内（zh / zh_Hant / en / ja / ko）。
bool isSupportedSystemLanguage(String code) {
  final value = code.trim().toLowerCase();
  return value.startsWith('zh') ||
      value.startsWith('en') ||
      value.startsWith('ja') ||
      value.startsWith('ko');
}

/// 本次浏览实际使用的评级短码。
///
/// 安全模式开启且用户没有显式选评级时，只取安全档 `s`（各引擎自己把它
/// 映射成 `rating:g` / `rating:safe` / `rating:general`…）。用户显式选了
/// 评级就按他选的来——那是用户在这次搜索里的主动选择，不是「默认放行」。
///
/// 放在这里而不是 UI 里：首页首屏、切站、搜索提交三个入口都要用同一口径，
/// 各算一次必然分叉。
String? effectiveBrowseRating(String? chosen, AppSettings settings) {
  if (chosen != null && chosen.isNotEmpty) return chosen;
  return settings.safeMode ? 's' : null;
}

/// 某站点本次浏览实际使用的评级。
///
/// 优先级（从高到低）：
/// 1. 用户这次搜索**显式**选的评级（当次动作，按他选的来）；
/// 2. 站点级偏好 `visibleRating`；
/// 3. 全局安全模式（开启则安全档）。
///
/// **安全模式不可被站点设置放宽**：站点偏好写了 `e`，安全模式下仍然
/// 只取 `s`，避免站点偏好覆盖用户的全局限制。
String? effectiveRatingForServer({
  required AppSettings settings,
  required ServerPreferences preferences,
  String? chosen,
}) {
  // 「全部」是**显式**的「不加评级过滤」：它不能再落回站点默认，否则用户
  // 在搜索页选了「全部」却仍然被站点偏好过滤（等于这个选项骗人）。
  // 安全模式仍然兜底，选择「全部」也保留全局评级限制。
  if (chosen == kRatingAny) return settings.safeMode ? 's' : null;
  if (chosen != null && chosen.isNotEmpty) return chosen;
  if (settings.safeMode) return 's';
  return preferences.visibleRating;
}

/// 某站点实际使用的**预览**画质（站点偏好优先，否则跟随全局）。
String previewQualityFor(
  AppSettings settings,
  ServerPreferences preferences,
) =>
    preferences.previewQuality ?? settings.previewQuality;

/// 某站点实际使用的下载画质（站点偏好优先，否则跟随全局）。
String downloadQualityFor(
  AppSettings settings,
  ServerPreferences preferences,
) =>
    preferences.downloadQuality ?? settings.downloadQuality;

/// 搜索页排序的元标签写法。
///
/// 站点偏好里存语义键（`score`），查询串里需要元标签（`order:score`）。
/// 这层映射只在这里做一次：两处各拼一次必然分叉。
String sortMetaTag(String? sortKey) => switch (sortKey) {
      'score' => 'order:score',
      'date' => 'order:date',
      'rating' => 'order:rating',
      _ => '',
    };

/// 打开搜索页时应当预选的排序：站点有默认就用它，否则沿用当前选择。
String effectiveSortForServer({
  required ServerPreferences preferences,
  required String current,
}) =>
    preferences.defaultSort == null
        ? current
        : sortMetaTag(preferences.defaultSort);

/// 瀑布流列数取值范围。UI 循环按钮与设置反序列化共用这组边界。
const int minGridColumns = 2;
const int defaultGridColumns = 3;
const int maxGridColumns = 6;

/// 标签建议条数取值范围。UI 滑杆与反序列化共用这组边界。
const int minTagSuggestionLimit = 4;
const int defaultTagSuggestionLimit = 12;
const int maxTagSuggestionLimit = 20;

/// 查看器预加载张数取值范围（当前页前后各 N 张）。
const int minViewerPreloadCount = 0;
const int defaultViewerPreloadCount = 1;
const int maxViewerPreloadCount = 3;

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final box = HiveSetup.settingsBox;
    final raw = box.get('app_settings');
    final map = raw is Map ? Map<String, dynamic>.from(raw) : null;
    if (map != null) {
      return AppSettings.fromJson(map);
    }
    return const AppSettings();
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _persist();
  }

  Future<void> setDefaultServerId(String? id) async {
    state = state.copyWith(defaultServerId: id);
    await _persist();
  }

  Future<void> setDohEnabled(bool enabled) async {
    state = state.copyWith(dohEnabled: enabled);
    await _persist();
  }

  Future<void> setDohEndpoint(String endpoint) async {
    final trimmed = endpoint.trim();
    state = state.copyWith(
      dohEndpoint: trimmed.isEmpty ? kDefaultDohEndpoint : trimmed,
    );
    await _persist();
  }

  Future<void> setViewerSwipeMode(bool horizontal) async {
    state = state.copyWith(viewerSwipeMode: horizontal);
    await _persist();
  }

  Future<void> setEdgeSwipeSwitchServer(bool enabled) async {
    if (enabled == state.edgeSwipeSwitchServer) return;
    state = state.copyWith(edgeSwipeSwitchServer: enabled);
    await _persist();
  }

  /// 只重置手势相关偏好：不动语言、网络、下载目录等环境配置。
  ///
  /// 与「恢复默认偏好」共用同一套默认值，但范围更窄——用户只想把误调的
  /// 手势恢复时，不应该顺带把主题、列数、下载画质一起改掉。
  Future<void> resetGesturePreferences() async {
    state = state.copyWith(
      viewerSwipeMode: true,
      edgeSwipeSwitchServer: false,
      viewerFit: 'contain',
      swipeDownAction: 'close',
      dismissDirection: 'down',
      tapAction: 'detail',
      doubleTapAction: 'zoom',
      longPressAction: 'fav',
      gridLongPressAction: 'menu',
    );
    await _persist();
  }

  Future<void> setViewerFit(String fit) async {
    final next = fit == 'cover' ? 'cover' : 'contain';
    if (next == state.viewerFit) return;
    state = state.copyWith(viewerFit: next);
    await _persist();
  }

  Future<void> setVideoLooping(bool enabled) async {
    if (enabled == state.videoLooping) return;
    state = state.copyWith(videoLooping: enabled);
    await _persist();
  }

  Future<void> setVideoEngine(String engine) async {
    final next = engine == 'system' ? 'system' : 'mpv';
    if (next == state.videoEngine) return;
    state = state.copyWith(videoEngine: next);
    await _persist();
  }

  Future<void> setCronetEnabled(bool enabled) async {
    if (enabled == state.cronetEnabled) return;
    state = state.copyWith(cronetEnabled: enabled);
    await _persist();
  }

  Future<void> setProxy({
    required String mode,
    required String host,
    required int port,
  }) async {
    final nextMode = const ['none', 'http', 'socks5'].contains(mode)
        ? mode
        : 'none';
    final nextHost = host.trim().isEmpty ? '127.0.0.1' : host.trim();
    final nextPort = port.clamp(1, 65535);
    if (nextMode == state.proxyMode &&
        nextHost == state.proxyHost &&
        nextPort == state.proxyPort) {
      return;
    }
    state = state.copyWith(
      proxyMode: nextMode,
      proxyHost: nextHost,
      proxyPort: nextPort,
    );
    await _persist();
  }

  Future<void> setVideoFeedLayout(String layout) async {
    final next = layout == 'grid' ? 'grid' : 'card';
    if (next == state.videoFeedLayout) return;
    state = state.copyWith(videoFeedLayout: next);
    await _persist();
  }

  Future<void> setPrivacyScreen(bool enabled) async {
    if (enabled == state.privacyScreen) return;
    state = state.copyWith(privacyScreen: enabled);
    await _persist();
  }

  Future<void> setIncognitoMode(bool enabled) async {
    if (enabled == state.incognitoMode) return;
    state = state.copyWith(incognitoMode: enabled);
    await _persist();
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    if (enabled == state.appLockEnabled) return;
    state = state.copyWith(appLockEnabled: enabled);
    await _persist();
  }

  Future<void> setAppLockTimeoutSeconds(int seconds) async {
    final next = seconds.clamp(0, 3600);
    if (next == state.appLockTimeoutSeconds) return;
    state = state.copyWith(appLockTimeoutSeconds: next);
    await _persist();
  }

  Future<void> setDownloadFilenameTemplate(String template) async {
    final trimmed = template.trim();
    if (trimmed == state.downloadFilenameTemplate) return;
    state = state.copyWith(downloadFilenameTemplate: trimmed);
    await _persist();
  }

  Future<void> setDownloadTagSidecar(String mode) async {
    final next = const ['none', 'txt', 'json'].contains(mode) ? mode : 'none';
    if (next == state.downloadTagSidecar) return;
    state = state.copyWith(downloadTagSidecar: next);
    await _persist();
  }

  Future<void> setBlacklistMode(String mode) async {
    final next = mode == 'blur' ? 'blur' : 'hide';
    if (next == state.blacklistMode) return;
    state = state.copyWith(blacklistMode: next);
    await _persist();
  }

  Future<void> setSlideshowInterval(int seconds) async {
    state = state.copyWith(slideshowInterval: seconds);
    await _persist();
  }

  /// 设置查看器预加载张数，clamp 到 0–3；0 表示完全关闭预加载。
  Future<void> setViewerPreloadCount(int count) async {
    final clamped = count.clamp(minViewerPreloadCount, maxViewerPreloadCount);
    if (clamped == state.viewerPreloadCount) return;
    state = state.copyWith(viewerPreloadCount: clamped);
    await _persist();
  }

  Future<void> setSwipeDownAction(String action) async {
    state = state.copyWith(swipeDownAction: action);
    await _persist();
  }

  Future<void> setDismissDirection(String direction) async {
    if (!const ['down', 'up', 'both'].contains(direction)) return;
    state = state.copyWith(dismissDirection: direction);
    await _persist();
  }

  Future<void> setDownloadNotifications(bool enabled) async {
    if (enabled == state.downloadNotifications) return;
    state = state.copyWith(downloadNotifications: enabled);
    await _persist();
  }

  Future<void> setWifiOnlyDownloads(bool enabled) async {
    if (enabled == state.wifiOnlyDownloads) return;
    state = state.copyWith(wifiOnlyDownloads: enabled);
    await _persist();
  }

  Future<void> setDownloadForegroundService(bool enabled) async {
    if (enabled == state.downloadForegroundService) return;
    state = state.copyWith(downloadForegroundService: enabled);
    await _persist();
  }

  /// 批量下载并发数（1–6，越界自动夹紧）。
  Future<void> setDownloadConcurrency(int value) async {
    final clamped = value.clamp(minDownloadConcurrency, maxDownloadConcurrency);
    if (clamped == state.downloadConcurrency) return;
    state = state.copyWith(downloadConcurrency: clamped);
    await _persist();
  }

  Future<void> setPreviewQuality(String quality) async {
    if (quality == state.previewQuality) return;
    state = state.copyWith(previewQuality: quality);
    await _persist();
  }

  Future<void> setDownloadQuality(String quality) async {
    state = state.copyWith(downloadQuality: quality);
    await _persist();
  }

  Future<void> setAccentColor(int color) async {
    state = state.copyWith(accentColor: color);
    await _persist();
  }

  Future<void> setTapAction(String action) async {
    state = state.copyWith(tapAction: action);
    await _persist();
  }

  Future<void> setDoubleTapAction(String action) async {
    state = state.copyWith(doubleTapAction: action);
    await _persist();
  }

  Future<void> setLongPressAction(String action) async {
    state = state.copyWith(longPressAction: action);
    await _persist();
  }

  Future<void> setGridLongPressAction(String action) async {
    if (!const ['menu', 'peek', 'none'].contains(action)) return;
    if (action == state.gridLongPressAction) return;
    state = state.copyWith(gridLongPressAction: action);
    await _persist();
  }

  Future<void> setDownloadPath(String path) async {
    state = state.copyWith(downloadPath: path);
    await _persist();
  }

  Future<void> setReduceAnimations(bool enabled) async {
    state = state.copyWith(reduceAnimations: enabled);
    await _persist();
  }

  /// 恢复「偏好」默认值：外观、查看器、手势、搜索、下载。
  ///
  /// 刻意**不重置**服务器、语言、安全模式/年龄确认、hosts/DoH 与下载目录：
  /// 那些是用户配置的「环境」，不是随手可复原的观感偏好；一并清掉会让用户
  /// 重新配置网络与内容偏好，代价远大于收益。
  Future<void> resetPreferences() async {
    state = state.copyWith(
      themeMode: AppThemeMode.system,
      accentColor: 0xFF1976D2,
      amoledBlack: false,
      glassBlur: true,
      reduceAnimations: false,
      gridColumns: defaultGridColumns,
      videoFeedLayout: 'card',
      uiScale: 1.0,
      viewerSwipeMode: true,
      edgeSwipeSwitchServer: false,
      viewerFit: 'contain',
      videoLooping: false,
      videoEngine: 'mpv',
      slideshowInterval: 3,
      viewerPreloadCount: defaultViewerPreloadCount,
      swipeDownAction: 'close',
      dismissDirection: 'down',
      tapAction: 'detail',
      doubleTapAction: 'zoom',
      longPressAction: 'fav',
      gridLongPressAction: 'menu',
      tagSuggestionLimit: defaultTagSuggestionLimit,
      tagDisplayMode: 'bilingual',
      previewQuality: 'sample',
      downloadQuality: 'original',
      downloadNotifications: false,
      wifiOnlyDownloads: false,
      downloadForegroundService: false,
      downloadConcurrency: defaultDownloadConcurrency,
      masterDetailSplit: true,
      viewerReadingMode: 'pager',
      webtoonStripGap: 0.0,
      mangaFirstPageSolo: true,
      viewerFilmstripVisible: true,
    );
    await _persist();
  }

  Future<void> setAmoledBlack(bool enabled) async {
    state = state.copyWith(amoledBlack: enabled);
    await _persist();
  }

  Future<void> setGlassBlur(bool enabled) async {
    state = state.copyWith(glassBlur: enabled);
    await _persist();
  }

  /// 设置瀑布流列数，clamp 到 [minColumns]–[maxColumns]。
  Future<void> setUiScale(double scale) async {
    final next = scale.clamp(0.8, 1.4);
    if (next == state.uiScale) return;
    state = state.copyWith(uiScale: next);
    await _persist();
  }

  Future<void> setGridColumns(int columns) async {
    final clamped = columns.clamp(minGridColumns, maxGridColumns);
    if (clamped == state.gridColumns) return;
    state = state.copyWith(gridColumns: clamped);
    await _persist();
  }

  /// 设置标签建议条数，clamp 到 [minTagSuggestionLimit]–[maxTagSuggestionLimit]。
  Future<void> setTagSuggestionLimit(int limit) async {
    final clamped = limit.clamp(minTagSuggestionLimit, maxTagSuggestionLimit);
    if (clamped == state.tagSuggestionLimit) return;
    state = state.copyWith(tagSuggestionLimit: clamped);
    await _persist();
  }

  Future<void> setTagDisplayMode(String mode) async {
    final next = const ['original', 'bilingual', 'translated'].contains(mode)
        ? mode
        : 'bilingual';
    if (next == state.tagDisplayMode) return;
    state = state.copyWith(tagDisplayMode: next);
    await _persist();
  }

  Future<void> setDiskCacheMaxMb(int quotaMb) async {
    final next = _normalizeDiskCacheQuotaMb(quotaMb);
    if (next == state.diskCacheMaxMb) return;
    state = state.copyWith(diskCacheMaxMb: next);
    await _persist();
  }

  Future<void> setPinFavoriteThumbnails(bool enabled) async {
    if (enabled == state.pinFavoriteThumbnails) return;
    state = state.copyWith(pinFavoriteThumbnails: enabled);
    await _persist();
  }

  Future<void> setSyncRemoteFavorites(bool enabled) async {
    if (enabled == state.syncRemoteFavorites) return;
    state = state.copyWith(syncRemoteFavorites: enabled);
    await _persist();
  }

  Future<void> setWidgetFeedMode(WidgetFeedMode mode) async {
    if (mode == state.widgetFeedMode) return;
    state = state.copyWith(widgetFeedMode: mode);
    await _persist();
  }

  Future<void> setHistoryMaxEntries(int limit) async {
    final next = _normalizeHistoryMaxEntries(limit);
    if (next == state.historyMaxEntries) return;
    state = state.copyWith(historyMaxEntries: next);
    await _persist();
  }

  Future<void> setMasterDetailSplit(bool enabled) async {
    if (enabled == state.masterDetailSplit) return;
    state = state.copyWith(masterDetailSplit: enabled);
    await _persist();
  }

  Future<void> setViewerReadingMode(String mode) async {
    const allowed = ['pager', 'webtoonStrip', 'mangaLtr', 'mangaRtl'];
    final next = allowed.contains(mode) ? mode : 'pager';
    if (next == state.viewerReadingMode) return;
    state = state.copyWith(viewerReadingMode: next);
    await _persist();
  }

  Future<void> setWebtoonStripGap(double gap) async {
    final next = gap >= 4.0 ? 8.0 : 0.0;
    if (next == state.webtoonStripGap) return;
    state = state.copyWith(webtoonStripGap: next);
    await _persist();
  }

  Future<void> setMangaFirstPageSolo(bool enabled) async {
    if (enabled == state.mangaFirstPageSolo) return;
    state = state.copyWith(mangaFirstPageSolo: enabled);
    await _persist();
  }

  Future<void> setViewerFilmstripVisible(bool enabled) async {
    if (enabled == state.viewerFilmstripVisible) return;
    state = state.copyWith(viewerFilmstripVisible: enabled);
    await _persist();
  }

  /// 切换界面语言并同步 T 静态文案标志。
  ///
  /// [code] 可以是 'zh' / 'en' / 'system'；'system' 在落状态时就要算出真实
  /// 语言再喂给 `T.setLocale`，否则静态文案会停在上一门语言
  /// （`T` 是静态类，不看 MaterialApp 的 locale）。
  Future<void> setLanguage(String code) async {
    T.setLocale(resolveLanguage(
      code,
      WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
    ));
    state = state.copyWith(language: code);
    await _persist();
  }

  /// 设置安全模式。
  ///
  /// **调用方**负责在关闭前做年龄确认（见隐私页）；这里只落状态。
  Future<void> setSafeMode(bool enabled) async {
    if (enabled == state.safeMode) return;
    state = state.copyWith(safeMode: enabled);
    await _persist();
  }

  /// 记录一次本地年龄确认。
  Future<void> markAgeConfirmed() async {
    if (state.ageConfirmed) return;
    state = state.copyWith(ageConfirmed: true);
    await _persist();
  }

  Future<void> completeOnboarding() async {
    state = state.copyWith(onboardingComplete: true);
    await _persist();
  }

  Future<void> restore(AppSettings settings) async {
    state = settings;
    await _persist();
  }

  Future<void> _persist() async {
    await HiveSetup.settingsBox.put('app_settings', state.toJson());
  }
}
