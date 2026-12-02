// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings_intl.dart';
import 'package:dio/dio.dart';

/// 全应用文案（支持 简体中文 / 繁體中文 / English / 日本語 / 한국어）。
///
/// 所有 getter 按当前 [T.localeCode] 返回对应语言。切换语言时更新
/// [T.localeCode] 与兼容标记 [T.isEn]，并通过 MaterialApp locale 重建刷新界面。
class T {
  T._();

  /// 当前激活的规范化语言码：`zh` / `zh_Hant` / `en` / `ja` / `ko`。
  static String localeCode = 'zh';

  /// 当前是否英文（向后兼容既有调用与单测）。
  static bool isEn = false;

  static void setLocale(String languageCode) {
    final normalized = languageCode.trim();
    final lower = normalized.toLowerCase();
    if (lower == 'zh_hant' ||
        lower == 'zh-hant' ||
        lower == 'zh-tw' ||
        lower == 'zh_tw' ||
        lower == 'zh-hk' ||
        lower == 'zh_hk' ||
        lower == 'zh-mo') {
      localeCode = 'zh_Hant';
    } else if (lower.startsWith('en')) {
      localeCode = 'en';
    } else if (lower.startsWith('ja')) {
      localeCode = 'ja';
    } else if (lower.startsWith('ko')) {
      localeCode = 'ko';
    } else {
      localeCode = 'zh';
    }
    isEn = localeCode == 'en';
  }

  // App
  static String get appTitle => _t('BooruNova', 'BooruNova');

  // 启动失败降级页（Hive 打不开时唯一能显示的界面，不能依赖任何 provider）
  static String get bootFailedTitle => _t('本地数据打不开', 'Local data unavailable');
  static String get bootFailedHint => _t(
      '应用数据文件可能已损坏或被占用。可尝试重启应用；若仍无法启动，请在系统设置里清除应用数据后重新添加站点。',
      'The app data files may be corrupted or locked. Try restarting; if it still fails, clear app data in system settings and add your sites again.');
  static String get recoveredDataHint => _t(
      '检测到本地数据损坏，已隔离损坏文件并重建（原文件保留在应用目录，后缀 .corrupt）。',
      'Local data was corrupted. The damaged file was quarantined (.corrupt suffix) and storage was rebuilt.');

  // Onboarding
  static String get obWelcome => _t('欢迎使用 BooruNova', 'Welcome to BooruNova');
  static String get obWelcomeSubtitle => _t(
      '一个应用，浏览所有 Booru 图站。先选择语言，再添加你想浏览的站点。',
      'One app for every booru. Pick a language, then add the sites you want to browse.');
  static String get obChooseLanguage => _t('选择语言', 'Choose language');
  static String get obChooseSites => _t('添加站点', 'Add sites');
  static String get obChooseSitesSubtitle => _t('勾选想浏览的站点，之后可以随时在「服务器」中添加或删除。',
      'Pick the sites you want to browse. You can add or remove more later in Servers.');
  static String get obSiteAuthNote => _t(
      '部分站点（如 Gelbooru / Rule34）之后需要在其编辑页填写 API Key 才能使用图集等功能。',
      'Some sites (e.g. Gelbooru / Rule34) need an API Key later in their editor for pools and more.');
  static String get obStart => _t('开始使用', 'Get started');
  static String get obSkip => _t('跳过', 'Skip');
  static String get obNext => _t('下一步', 'Next');
  static String get langSystemName => _t('跟随系统', 'Follow system');
  static String get langSystemSub =>
      _t('按系统语言自动选择（简中 / 繁中 / 英 / 日 / 韩）', 'Match the system language');
  static String langSystemResolved(String name) =>
      _t('当前系统解析为：$name', 'Resolved from system: $name');
  static String langUnknownFallback(String code) => _t(
      '系统语言「$code」暂不支持，将回落为简体中文',
      'System language "$code" is not supported; falling back to Simplified Chinese');
  static String get langZhName => '简体中文';
  static String get langZhHantName => '繁體中文';
  static String get langZhSub => _t('当前语言', 'Current language');
  static String get langEnName => 'English';
  static String get langEnSub => _t('切换界面语言', 'Switch UI language');
  static String get langJaName => '日本語';
  static String get langKoName => '한국어';

  /// 按规范化语言码返回用户可读的语言名。
  static String languageDisplayName(String code) => switch (code) {
        'en' => langEnName,
        'zh_Hant' => langZhHantName,
        'ja' => langJaName,
        'ko' => langKoName,
        _ => langZhName,
      };

  // Home
  static String get searchHint => _t('搜索...', 'Search...');
  static String get tapToSearch => _t('点击搜索', 'Tap to search');
  static String get noPostsYet => _t('暂无帖子', 'No posts yet');
  static String get noSearchResults => _t('没有找到帖子', 'No posts found');
  static String get offlineCacheBanner => _t('网络不可用，当前显示上次成功加载的离线缓存',
      'Network unavailable — showing the last successfully loaded offline cache');
  static String get addBooruServer =>
      _t('添加一个 Booru 服务器开始浏览', 'Add a booru server to start browsing');
  static String get addServer => _t('添加服务器', 'Add server');
  static String get tryDifferentSearch =>
      _t('换一个关键词试试，或清除筛选条件', 'Try another keyword or clear the filters');
  static String get engineNotAvailable => _t('引擎不可用：', 'Engine unavailable: ');
  static String get switchServerTip => _t('点击切换站点', 'Tap to switch site');
  static String get onlyOneServerHint => _t('只有一个站点，先去添加更多站点吧',
      'Only one site so far. Add more to switch between them.');
  static String get favorites => _t('收藏', 'Favorites');
  static String get history => _t('历史', 'History');
  static String get settings => _t('设置', 'Settings');
  static String get servers => _t('服务器', 'Servers');
  static String get downloads => _t('下载', 'Downloads');
  static String get results => _t('结果', 'results');
  static String get selected => _t('已选', 'selected');

  /// 瀑布流瓦片的读屏标签（OPT §5.2）。
  ///
  /// 此前瓦片对读屏用户是「一张图」，连「可以点开」都听不出来。视频帖额外
  /// 说明一下，因为它们的打开行为与图片不同（进入播放器）。
  static String viewPostSemantics(String postId, {bool isVideo = false}) =>
      isVideo
          ? _t('查看视频帖 $postId', 'View video post $postId')
          : _t('查看帖子 $postId', 'View post $postId');
  static String selectionCountSemantics(int count) =>
      _t('已选 $count 张', '$count selected');
  static String get selectAll => _t('全选', 'Select all');
  static String get clear => _t('清除', 'Clear');
  static String get clearFilters => _t('清除筛选', 'Clear filters');
  static String get filters => _t('筛选', 'Filters');
  static String get sortBy => _t('排序方式', 'Sort by');
  static String get ratingFilter => _t('分级筛选', 'Rating filter');
  static String get all => _t('全部', 'All');
  static String get safe => _t('安全', 'Safe');
  static String get questionable => _t('可疑', 'Questionable');
  static String get explicit => _t('限制级', 'Explicit');
  static String get sortColon => _t('排序：', 'Sort: ');
  static String get ratingColon => _t('分级：', 'Rating: ');

  // Drawer (end drawer explore features)
  static String get blacklist => _t('黑名单', 'Blacklist');
  static String get blacklistSub => _t('屏蔽标签管理', 'Manage blocked tags');
  static String get explore => _t('探索', 'Explore');
  static String get pools => _t('图集', 'Pools');

  // Search Bar
  static String get sortRelevance => _t('相关度', 'Relevance');
  static String get sortScore => _t('分数', 'Score');
  static String get sortDate => _t('日期', 'Date');
  static String get sortRating => _t('分级', 'Rating');

  // Post Viewer
  static String get share => _t('分享', 'Share');
  static String get moreActions => _t('更多操作', 'More actions');
  static String get safeModeUnsupportedChip =>
      _t('安全模式下不可用', 'Unavailable in safe mode');
  static String get noSearchableServers =>
      _t('当前没有可用于安全模式的站点', 'No sites available in safe mode');
  static String get savedToGallery => _t('已保存到相册', 'Saved to gallery');
  static String get downloadFailed => _t('下载失败', 'Download failed');
  static String get downloadNotFound =>
      _t('文件已不存在（404），可能已被删除', 'File no longer exists (404)');
  static String get downloadForbidden => _t('站点拒绝访问（403），可能需要登录',
      'Access denied (403) — the site may require sign-in');
  static String get downloadRateLimited =>
      _t('站点限流，请稍后再试', 'Rate limited by the site, try again later');
  static String get downloadServerError =>
      _t('站点服务器出错，请稍后再试', 'The site had a server error, try again later');
  static String get downloadNetwork =>
      _t('网络连接失败，检查网络后重试', 'Network error — check your connection and retry');
  static String get downloadNoSpace =>
      _t('存储空间不足，清理后再试', 'Not enough storage — free some space and retry');
  static String get downloadInvalidUrl =>
      _t('这个帖子没有可下载的文件地址', 'This post has no downloadable file');
  static String get downloadPlaylist => _t(
      '播放清单（m3u8/mpd）不能直接下载', 'Playlist files (m3u8/mpd) cannot be downloaded');
  static String get downloadCancelled => _t('已取消下载', 'Download cancelled');
  static String get alreadySaved => _t('已保存过，本次跳过', 'Already saved — skipped');
  static String get savedWithoutRecord => _t('已存入相册，但下载记录写入失败',
      'Saved to the gallery, but the download record could not be written.');
  static String get galleryPermissionDenied => _t(
      '没有相册写入权限，下载未保存。请在系统设置里允许本应用访问存储/照片后重试。',
      'No storage permission, so nothing was saved. Allow storage/photos access in system settings and try again.');
  static String get postDetails => _t('帖子详情', 'Post details');
  static String get stopSlideshow => _t('停止自动切换', 'Stop slideshow');
  static String get autoSlideshow => _t('自动切换', 'Auto slideshow');
  static String get videoPlayFailed =>
      _t('视频无法播放', 'This video cannot be played');

  // 视频播放地址解析失败（resolved_video）：此前状态层存裸英文串
  // （'no playback source' / 'playback url not found'）再在界面上直出，
  // 中文用户看到的是看不懂的英文。原因在这里按语言给出。
  static String get videoNoSource => _t('这个帖子属于另一个站点，当前无法解析播放地址',
      'This post belongs to a different site, so its playback address cannot be resolved');
  static String get videoSourceNotFound =>
      _t('没有解析到可播放的视频地址', 'No playable video address was found');
  static String get streamCannotSave =>
      _t('该视频只有流地址，无法保存到相册', 'Stream-only video cannot be saved');

  // 视频播放器控制
  static String get play => _t('播放', 'Play');
  static String get pause => _t('暂停', 'Pause');
  static String get replay => _t('重播', 'Replay');
  static String get mute => _t('静音', 'Mute');
  static String get unmute => _t('取消静音', 'Unmute');
  static String get fullscreen => _t('全屏', 'Fullscreen');
  static String get exitFullscreen => _t('退出全屏', 'Exit fullscreen');
  static String get playbackSpeed => _t('播放速度', 'Playback speed');

  // Post Detail
  static String get score => _t('分数', 'Score');

  /// 评分/数量的紧凑缩写：中文用 k / w（万），英文用 k / M（百万）。
  ///
  /// 此前固定输出 `1.2w`，英文用户不知道 w 是「万」。英文没有「万」这一档，
  /// 所以 10k–999k 必须继续用 k，只有到百万才进 M。
  static String compactScore(int score) {
    if (isEn) {
      if (score >= 1000000) return '${(score / 1000000).toStringAsFixed(1)}M';
      if (score >= 1000) return '${(score / 1000).toStringAsFixed(1)}k';
      return '$score';
    }
    if (score >= 10000) return '${(score / 10000).toStringAsFixed(1)}w';
    if (score >= 1000) return '${(score / 1000).toStringAsFixed(1)}k';
    return '$score';
  }

  static String get rating => _t('分级', 'Rating');
  static String get size => _t('尺寸', 'Dimensions');
  static String get source => _t('来源', 'Source');
  static String get postUrl => _t('帖子链接', 'Post link');
  static String get tags => _t('标签', 'Tags');
  static String get openFullViewer => _t('打开全屏查看', 'Open full viewer');

  /// 批量屏蔽一律**全局**：入口没有作用域选择，所以文案里明说，别让用户以为
  /// 它和「长按单个标签」一样能选范围。
  static String get blockTagsDone => _t('已全局屏蔽标签', 'Tags blocked everywhere');
  static String get copiedTags => _t('已复制标签', 'Tags copied');
  static String get searchAction => _t('搜索', 'Search');
  static String get appendAction => _t('追加', 'Append');
  static String get blockAction => _t('全局屏蔽', 'Block everywhere');
  static String get copyAction => _t('复制', 'Copy');

  // Favorites
  static String get noFavoritesYet => _t('还没有收藏', 'No favorites yet');
  static String get noFavoriteMatch => _t('没有匹配的收藏', 'No matching favorites');
  static String get tapHeartToSave =>
      _t('在查看器中点击心形图标收藏帖子', 'Tap the heart in the viewer to save posts');

  // History
  static String get clearHistory => _t('清除历史', 'Clear history');
  static String get clearHistoryTitle =>
      _t('清除浏览历史？', 'Clear browsing history?');
  static String get clearHistoryContent =>
      _t('这将删除所有浏览记录。', 'This will delete all browsing history.');
  static String get noHistory => _t('暂无浏览历史', 'No browsing history');
  static String get historyHint => _t('看过的帖子会出现在这里，点一下就能回到那张图',
      'Posts you have viewed show up here. Tap one to go back to it.');
  static String get browseNow => _t('去逛逛', 'Browse now');
  static String get justNow => _t('刚刚', 'just now');
  static String get minutesAgo => _t('分钟前', 'm ago');
  static String get hoursAgo => _t('小时前', 'h ago');
  static String get daysAgo => _t('天前', 'd ago');
  static String get cancel => _t('取消', 'Cancel');

  // Downloads
  static String get clearDownloadHistory =>
      _t('清除下载历史', 'Clear download history');
  static String get clearDownloadHistoryTitle =>
      _t('清除下载历史？', 'Clear download history?');
  static String get clearDownloadHistoryContent => _t('删除下载历史记录，已下载的图片仍保留在相册中。',
      'Deletes the download log. Images already saved stay in your gallery.');
  static String get downloadsHint => _t('下载过的图会列在这里，点一下可以预览',
      'Downloaded images show up here. Tap one to preview.');
  static String get openFile => _t('用其他应用打开', 'Open with another app');
  static String get fileUnavailable => _t('文件已不存在，可能被系统清理了',
      'File is gone. It may have been cleaned up by the system.');
  static String get removedFromDownloads =>
      _t('已从下载记录中移除', 'Removed from downloads');
  static String get noDownloadsYet => _t('还没有下载', 'No downloads yet');
  static String get transfersRunning => _t('进行中', 'Active');
  static String get transfersDone => _t('已完成', 'Completed');
  static String get transfersFailed => _t('失败', 'Failed');
  static String get retryAll => _t('重试全部', 'Retry all');
  static String get clearFinished => _t('清理已结束', 'Clear finished');
  static String get noRunningDownloads =>
      _t('没有正在下载的任务', 'No active downloads');
  static String get noFailedDownloads => _t('没有失败的任务', 'No failed downloads');
  static String get noDownloadForFilter =>
      _t('这个原因下没有失败任务', 'No failed downloads for this reason');
  static String get noFailedDownloadsHint => _t(
      '失败的下载会留在这里，可以单条或一键重试', 'Failed downloads stay here for one-tap retry');
  static String get tapDownloadToSave => _t('在查看器中点击下载按钮保存图片',
      'Tap the download button in the viewer to save images');

  // Batch
  static String get downloadSelected => _t('下载选中', 'Download selected');
  static String get favoriteSelected => _t('收藏选中', 'Favorite selected');
  static String get shareSelected => _t('分享选中', 'Share selected');
  static String get clearSelection => _t('清除选择', 'Clear selection');
  static String get downloadedCount => _t('已下载', 'Downloaded');
  static String get batchDownloadRunning =>
      _t('批量下载进行中', 'Batch download in progress');
  static String get batchDownloadPaused =>
      _t('批量下载已暂停', 'Batch download paused');
  static String get ofImages => _t('张图片', 'images');
  static String get addedToFavorites => _t('已添加到收藏', 'Added to favorites');

  // Quick actions (long press a post)
  static String get quickActions => _t('帖子操作', 'Post actions');
  static String get actionAddFavorite => _t('收藏', 'Favorite');
  static String get actionRemoveFavorite => _t('取消收藏', 'Unfavorite');
  static String get actionDownload => _t('下载', 'Download');
  static String get actionCopyTags => _t('复制标签', 'Copy tags');
  static String get actionCopyLink => _t('复制链接', 'Copy link');
  static String get actionBlockTag => _t('屏蔽此标签', 'Block this tag');
  static String get actionSelect => _t('选择', 'Select');
  static String get actionSelectAll => _t('全选', 'Select all');
  static String get copiedLink => _t('已复制链接', 'Link copied');
  static String get blockedTag => _t('已屏蔽标签', 'Tag blocked');
  static String get nothingToCopy => _t('没有可复制的内容', 'Nothing to copy');
  static String get blockTagHint =>
      _t('可在 设置 → 黑名单 中管理', 'Manage in Settings → Blocklist');
  static String get noDownloadUrl =>
      _t('这个帖子没有可下载的地址', 'No download URL for this post');
  static String get actionFailed => _t('操作失败', 'Action failed');

  // Settings - main page
  static String get sectionGeneral => _t('通用', 'General');
  static String get sectionBrowsing => _t('浏览', 'Browsing');
  static String get sectionData => _t('数据', 'Data');
  static String get sectionServer => _t('服务器', 'Servers');
  static String get sectionOther => _t('其他', 'Other');
  static String get appearanceSub => _t('主题、颜色', 'Theme, colors');
  static String get language => _t('语言', 'Language');
  static String get languageSub => _t('界面语言', 'UI language');
  static String get viewerEntry => _t('图片查看器', 'Image viewer');
  static String get viewerEntrySub =>
      _t('滑动、幻灯片、视频', 'Swipe, slideshow, video');
  static String get gestures => _t('手势', 'Gestures');
  static String get gesturesSub =>
      _t('滑动、点击、长按动作', 'Swipe, tap and long-press actions');
  static String get searchEntry => _t('搜索', 'Search');
  static String get searchEntrySub => _t('搜索选项、过滤', 'Search options, filters');
  static String get searchHistoryEntry => _t('搜索历史', 'Search history');
  static String get searchHistoryEntrySub =>
      _t('查看管理搜索记录', 'View and manage search history');
  static String get downloadEntry => _t('下载', 'Download');
  static String get downloadEntrySub => _t('下载路径、质量', 'Download path, quality');
  static String get dataAndStorage => _t('数据与存储', 'Data & storage');
  static String get dataAndStorageSub =>
      _t('缓存管理、存储空间', 'Cache management, storage');
  static String get backup => _t('备份恢复', 'Backup & restore');
  static String get backupSub => _t('导出/导入数据', 'Export / import data');
  static String get serverManage => _t('服务器管理', 'Server management');
  static String get serverManageSub => _t('添加、编辑、排序', 'Add, edit, reorder');
  static String get manualAdd => _t('手动添加', 'Add manually');
  static String get pasteUrl => _t('从剪贴板粘贴', 'Paste from clipboard');
  static String get pasteFailed =>
      _t('剪贴板里没有可用的地址', 'No usable URL in the clipboard');
  static String get noServerMatch => _t('没有匹配的站点', 'No matching servers');
  static String get ratingLabel => _t('评级', 'Rating');
  static String get previewLabel => _t('预览', 'Preview');
  static String get dohEntrySub => _t('加密域名解析', 'Encrypted DNS resolution');

  // Network / DoH
  static String get dohTitle =>
      _t('DNS over HTTPS（DoH）', 'DNS over HTTPS (DoH)');
  static String get dohSub => _t('开启后使用所选加密 DNS；关闭后使用手机的系统 DNS 或私人 DNS。',
      'When on, use the selected encrypted DNS. When off, use the device system or Private DNS.');
  static String get dohProvider => _t('服务商', 'Provider');
  static String get dohEndpointInvalid =>
      _t('请输入有效的 HTTPS 地址', 'Enter a valid HTTPS URL');
  static String get dohCustomHint => _t(
      '填写支持 DNS wire-format 的 HTTPS 端点，保存后可测试解析。',
      'Use an HTTPS endpoint supporting DNS wire format, then test the lookup.');
  static String get dohCustom => _t('自定义', 'Custom');
  static String get dohEndpointLabel => _t('端点 URL', 'Endpoint URL');
  static String get dohTest => _t('诊断解析', 'Diagnose lookup');
  static String get dohDiagnosticNotice => _t('诊断只测试所选服务商，不会启用 DoH 或更改当前设置。',
      'Diagnostics only test the selected provider; they do not enable DoH or change settings.');
  static String settingsSubDoh(String state) =>
      _t('加密域名解析 · $state', 'Encrypted DNS · $state');
  static String get dohTestHint =>
      _t('输入域名，例如 example.com', 'Domain, e.g. example.com');
  static String get dohTestResult => _t('解析结果', 'Result');
  static String get dohTestFailed =>
      _t('解析失败（会回退系统 DNS）', 'Lookup failed (falls back to system DNS)');
  static String get dohChainHint => _t('DoH 解析失败时回退系统 DNS；只需上方一个开关启用。',
      'Failed DoH lookups fall back to system DNS; the switch above is the only enable control.');

  // Appearance
  static String get themeMode => _t('主题模式', 'Theme mode');

  /// 「跟随系统」现在就是跟随系统（深色即普通深色）；午夜是独立外观。
  static String get themeModeSystemNote => _t('「跟随系统」跟随系统明暗；「午夜」是近黑外观，可再开纯黑。',
      '“System” follows the system brightness; “Midnight” is a near-black look that can go fully black.');
  static String get accentColor => _t('主题色', 'Accent color');
  static String get reduceAnimations => _t('减少动画', 'Reduce animations');
  static String get reduceAnimationsSub =>
      _t('提升低端设备流畅度', 'Better performance on low-end devices');
  static String get amoledBlack => _t('纯黑外观（AMOLED）', 'Pure black (AMOLED)');
  static String get amoledBlackSub => _t('深色下用纯黑底，OLED 屏更省电；卡片层级会略微提亮以保持层次',
      'Use a true black canvas on dark themes. Saves power on OLED; cards lift slightly to keep depth.');
  static String get glassBlur => _t('玻璃模糊', 'Glass blur');
  static String get glassBlurSub => _t('关闭后底栏/侧栏改为实色表面，低端设备更流畅（不影响页面转场）',
      'Turns the frosted bars into solid surfaces for smoother scrolling. Page transitions are unaffected.');
  static String get gridColumns => _t('网格列数', 'Grid columns');
  static String get gridColumnsSub => _t('首页 / 收藏 / 探索 / 图集统一使用这个列数',
      'Used by home, favorites, explore and pools alike');
  static String get modeSystem => _t('系统', 'System');
  static String get modeLight => _t('浅色', 'Light');
  static String get modeDark => _t('深色', 'Dark');
  static String get modeMidnight => _t('午夜', 'Midnight');

  static String get viewerFit => _t('填充方式', 'Image fit');
  static String get fitContain => _t('完整显示', 'Contain');
  static String get fitCover => _t('铺满裁切', 'Cover');
  static String get viewerInfoLayer => _t('信息层', 'Info overlay');
  static String get toggleChrome => _t('隐藏/显示界面', 'Hide/show UI');
  static String get tapHideUi => _t('隐藏界面', 'Hide UI');
  static String get viewerInfoSource => _t('来源', 'Source');
  static String get viewerInfoSize => _t('尺寸', 'Size');

  static String get dismissDirection => _t('关闭方向', 'Dismiss direction');
  static String get dismissDown => _t('下滑', 'Swipe down');
  static String get dismissUp => _t('上滑', 'Swipe up');
  static String get dismissBoth => _t('上下均可', 'Either way');
  static String get pinServer => _t('置顶站点', 'Pin server');
  static String get unpinServer => _t('取消置顶', 'Unpin server');
  static String get searchSettingsHint => _t('搜索设置项', 'Search settings');
  static String get noSettingMatch => _t('没有匹配的设置项', 'No matching settings');
  static String get resetPreferences => _t('恢复默认偏好', 'Reset preferences');
  static String get resetPreferencesSub => _t(
      '重置外观、查看器、手势、搜索与下载偏好。服务器、语言、网络与安全设置会保留。',
      'Reset appearance, viewer, gestures, search and download preferences. Servers, language, network and safety settings are kept.');
  static String get resetPreferencesSubHint => _t('只影响观感与浏览偏好，不动服务器与网络配置',
      'Only affects look & browsing preferences, not servers or network');
  static String get uiScale => _t('界面字号', 'Text size');
  static String get cleanupPartials => _t('未完成的下载文件', 'Incomplete downloads');
  static String get cleanupPartialsSub => _t('清理下载目录里的 .part 半截文件（不会被任何记录引用）',
      'Remove leftover .part files in the download folder');
  static String cleanedPartials(int count) =>
      _t('已清理 $count 个未完成文件', 'Removed $count incomplete files');
  static String get stateOn => _t('已开启', 'On');
  static String get stateOff => _t('已关闭', 'Off');
  static String get dnsSystem => _t('系统 DNS', 'System DNS');
  static String get verticalSwipe => _t('垂直滑动', 'Vertical swipe');
  static String settingsSubTheme(String theme, int cols) =>
      _t('$theme · $cols 列', '$theme · $cols columns');
  static String settingsSubViewer(String axis, String fit) =>
      _t('$axis · $fit', '$axis · $fit');
  static String settingsSubGestures(String tap) => _t('单击：$tap', 'Tap: $tap');
  static String settingsSubSearch(int count) =>
      _t('$count 条建议', '$count suggestions');
  static String settingsSubDownload(int concurrency, String quality) =>
      _t('$concurrency 并发 · $quality', '$concurrency parallel · $quality');

  // Viewer settings
  static String get sectionSwipe => _t('滑动', 'Swipe');
  static String get horizontalSwipe => _t('水平滑动', 'Horizontal swipe');
  static String get horizontalSwipeSub =>
      _t('关闭则使用垂直滑动切换图片', 'When off, swipe vertically to switch images');
  static String get sectionSlideshow => _t('幻灯片', 'Slideshow');
  static String get autoInterval => _t('自动播放间隔', 'Auto-advance interval');
  static String get seconds => _t('秒', 's');
  static String get viewerPreload => _t('预加载张数', 'Preload pages');
  static String viewerPreloadSub(int count) => count <= 0
      ? _t('不预加载', 'Off')
      : _t('当前页前后各 $count 张', '$count page(s) on each side');
  static String get increase => _t('增加', 'Increase');
  static String get decrease => _t('减少', 'Decrease');

  // Gestures
  static String get sectionGridNav => _t('网格与导航', 'Grid & navigation');
  static String get edgeSwipeSwitch =>
      _t('边缘横滑切站', 'Edge swipe to switch sites');
  static String get edgeSwipeSwitchSub => _t('在屏幕左右边缘 24dp 内横滑，切换到上一个 / 下一个站点',
      'Swipe within 24dp of the left or right edge to switch to the previous / next site');
  static String get edgeSwipeConflictHint => _t('开启后，左右边缘横滑不再打开侧栏',
      'When enabled, edge swipes no longer open the side drawers');
  static String get gridLongPressAction => _t('网格长按', 'Grid long press');
  static String get gridLongPressMenu => _t('快捷菜单', 'Quick actions');
  static String get gridLongPressPeek => _t('速览大图', 'Peek preview');
  static String get gridLongPressNone => _t('无操作', 'None');
  static String get resetGestures => _t('恢复默认手势', 'Reset gestures');
  static String get gesturesReset =>
      _t('手势已恢复默认', 'Gestures reset to defaults');
  static String get sectionViewer => _t('图片查看器', 'Image viewer');
  static String get swipeDownAction => _t('下滑动作', 'Swipe down');
  static String get tapAction => _t('单击图片', 'Single tap');
  static String get doubleTapAction => _t('双击图片', 'Double tap');
  static String get addedToFavoritesShort => _t('已收藏', 'Added to favorites');
  static String get removedFromFavorites =>
      _t('已取消收藏', 'Removed from favorites');
  static String favoritesRemoved(int count) =>
      _t('已取消收藏 $count 张', 'Removed $count favorite(s)');
  static String get batchShare => _t('分享所选', 'Share selected');
  static String get shareLinks => _t('分享链接', 'Share links');
  static String get exportJson => _t('导出 JSON', 'Export JSON');
  static String get importFavorites => _t('导入收藏', 'Import favorites');
  static String get previewFirstPost => _t('预览图集首帖', 'Preview first post');
  static String importedFavorites(int count) =>
      _t('已导入 $count 条收藏', 'Imported $count favorite(s)');
  static String get noNewFavorites =>
      _t('没有新的收藏可导入', 'No new favorites to import');
  static String get importFavoritesFailed =>
      _t('导入失败：文件格式不正确', 'Import failed: invalid file format');
  static String get swipeDownNeedsHorizontal =>
      _t('仅在「横向翻页」模式下生效', 'Only applies in horizontal paging mode');
  static String get longPressAction => _t('长按图片', 'Long press');
  static String get actionClose => _t('关闭', 'Close');
  static String get actionDetail => _t('查看详情', 'View details');
  static String get actionNone => _t('无', 'None');
  static String get actionFav => _t('收藏', 'Favorite');

  /// 瓦片上的收藏按钮读屏标签（OPT §5.2）：状态不同，说法也该不同，
  /// 否则读屏用户听到「收藏」却不知道点下去是加还是取消。
  static String favoriteToggleSemantics(bool isFavorite) => isFavorite
      ? _t('取消收藏', 'Remove from favorites')
      : _t('收藏这张', 'Add to favorites');
  static String get actionZoom => _t('缩放', 'Zoom');

  // Language page
  static String get currentLanguage => _t('当前语言', 'Current language');

  // Search settings
  static String get sectionTagSuggest => _t('标签建议', 'Tag suggestions');
  static String get suggestionCount => _t('建议标签数量', 'Suggestion count');
  // 英文侧不能回退空串：调用方是 '$n${T.countUnit}'，空串会渲染成
  // 「12 」这种悬空数字。给一个可读单位（items），中文保持「12 个」。
  static String get countUnit => _t('个', ' items');

  // Data storage
  static String get sectionCache => _t('缓存', 'Cache');
  static String get sectionRecords => _t('记录', 'Records');
  static String get offlineCache => _t('离线缓存', 'Offline cache');
  static String get offlineFeedCache => _t('首页离线快照', 'Offline feed snapshots');
  static String get offlineFeedCacheSub => _t('只存帖子元数据，图片仍由磁盘缓存提供；断网时可继续看已缓存列表',
      'Post metadata only; images still come from the disk cache. Cached feeds stay browsable offline.');
  static String get clearOfflineCacheTitle =>
      _t('清除首页离线快照？', 'Clear offline feed snapshots?');
  static String get clearOfflineCacheContent => _t(
      '将删除已缓存的查询与帖子元数据，不影响收藏、历史、下载或图片缓存。',
      'This removes cached queries and post metadata. Favorites, history, downloads and image cache are unaffected.');
  static String offlineFeedSummary(int feeds, int posts) =>
      _t('$feeds 个查询 · $posts 条帖子', '$feeds queries · $posts posts');
  static String get offlineCacheCleared =>
      _t('首页离线快照已清除', 'Offline feed snapshots cleared');
  static String get offlineFavoritesHint => _t('收藏、浏览历史与下载记录保存在本机，断开网络后仍可访问。',
      'Favorites, browsing history and download records are stored on this device and remain available offline.');
  static String get storageBreakdown => _t('占用明细', 'Storage breakdown');
  static String get diskImageCache => _t('图片磁盘缓存', 'Image disk cache');
  static String get downloadFiles => _t('下载文件', 'Downloaded files');
  static String get databaseSize => _t('数据库', 'Database');
  static String get cache => _t('缓存', 'Cache');
  static String memoryCacheUsage(String usedMb, int maxImages, int capMb) => _t(
      '$usedMb MB / 上限 $maxImages 张、$capMb MB',
      '$usedMb MB / cap $maxImages images, $capMb MB');
  static String diskCacheUsage(String usedMb, int capMb) => _t(
      '磁盘缓存 $usedMb MB（超过 $capMb MB 自动清理最旧的）',
      'Disk cache $usedMb MB (auto-evicts oldest above $capMb MB)');
  static String get imageCache => _t('图片缓存', 'Image cache');
  static String get calculating => _t('计算中...', 'Calculating...');
  static String get unknown => _t('未知', 'Unknown');
  static String get recordsUnit => _t('条记录', 'records');
  static String get filesUnit => _t('个文件', 'files');
  static String get imagesUnit => _t('张', ' images, ');
  static String get clearedCacheFiles => _t('已清除 ', 'Cleared ');
  static String get browsingHistory => _t('浏览历史', 'Browsing history');
  static String get searchDownloadRecords =>
      _t('搜索下载记录', 'Search download records');
  static String get noDownloadMatch =>
      _t('没有匹配的下载记录', 'No matching download records');
  static String get deleteSelected => _t('删除选中', 'Delete selected');
  static String deleteServersConfirm(int count) => _t(
      '将删除选中的 $count 个站点及其凭据与站点偏好。此操作不可撤销。',
      'This deletes $count selected site(s), including credentials and preferences. This cannot be undone.');
  static String get serversDeleted => _t('已删除所选站点', 'Selected sites deleted');
  static String get downloadHistory => _t('下载历史', 'Download history');
  static String get clearAction => _t('清除', 'Clear');

  // Download settings
  static String get sectionQuality => _t('质量', 'Quality');
  static String get sectionPath => _t('路径', 'Path');
  static String get downloadQuality => _t('下载质量', 'Download quality');
  static String get qualitySample => _t('预览', 'Sample');
  static String get qualityOriginal => _t('原图', 'Original');
  static String get downloadPath => _t('下载路径', 'Download path');
  static String get defaultPathPrefix => _t('默认: ', 'Default: ');
  static String get resetDefaultPath => _t('重置为默认路径', 'Reset to default path');
  static String get downloadSettingsTitle => _t('下载设置', 'Download settings');
  static String get sectionNotifications => _t('通知', 'Notifications');
  static String get wifiOnlyDownloads =>
      _t('仅 Wi-Fi 下载', 'Wi-Fi only downloads');
  static String get wifiOnlyDownloadsSub => _t('移动数据下阻止新的下载；已开始的下载不受影响',
      'Block new downloads on mobile data; downloads already running continue');
  static String get downloadWifiOnly => _t('当前不在 Wi-Fi 网络，已按「仅 Wi-Fi 下载」设置阻止下载',
      'Not on Wi-Fi; blocked by the Wi-Fi only downloads setting');
  static String get downloadNotifications =>
      _t('下载完成通知', 'Download notifications');
  static String get downloadNotificationsSub => _t(
      '下载完成或失败时发系统通知（默认关闭，仅本机，不上传）',
      'Show a system notification when downloads finish or fail (off by default, local only)');
  static String get notificationPermissionDenied => _t('通知权限被拒绝，无法开启下载通知',
      'Notification permission was denied, so download notifications stay off');
  static String get downloadForegroundService =>
      _t('下载前台服务', 'Download foreground service');
  static String get downloadForegroundServiceSub => _t(
      '下载期间保持前台服务与常驻通知，降低后台被系统回收的概率',
      'Keep a foreground service and ongoing notification while downloading to reduce background kills');
  static String foregroundDownloadText(int count) =>
      _t('正在下载 $count 项', 'Downloading $count item(s)');
  static String get notificationChannelName =>
      _t('下载通知', 'Download notifications');
  static String get notificationChannelDescription =>
      _t('下载完成与失败提醒', 'Download completion and failure alerts');
  static String notificationsSaved(int count) =>
      _t('$count 张图片已保存到相册', '$count image(s) saved to the gallery');
  static String notificationsFailed(int count) =>
      _t('$count 张图片下载失败', '$count download(s) failed');
  static String notificationsMixed(int ok, int failed) =>
      _t('$ok 张已保存，$failed 张失败', '$ok saved, $failed failed');

  // Search history page
  static String get aggregateSearch => _t('聚合搜索', 'Aggregate search');
  static String get aggregateSearchHint =>
      _t('一次搜索多个站点', 'Search across multiple sites');
  static String get aggregateSearchSelectServers => _t(
      '先在上方选择要查询的站点，再输入标签搜索', 'Select sites above, then enter tags to search');
  static String get aggregateSearchFailed => _t('查询失败', 'Search failed');
  static String get selectAtLeastOneServer =>
      _t('至少选择一个站点', 'Select at least one site');
  static String get searchHistoryTitle => _t('搜索历史', 'Search history');
  static String get noSearchHistoryMatch =>
      _t('没有匹配的搜索历史', 'No matching search history');
  static String searchHistoryRemoved(int count) =>
      _t('已删除 $count 条搜索历史', 'Removed $count history entrie(s)');
  static String get noSearchHistory => _t('暂无搜索历史', 'No search history');
  static String get searchHistoryPin => _t('置顶', 'Pin');
  static String get searchHistoryUnpin => _t('取消置顶', 'Unpin');
  static String get searchHistoryEditTitle =>
      _t('编辑搜索历史', 'Edit search history');
  static String get searchHistoryHint => _t(
      '在首页搜索过的关键词会出现在这里', 'Keywords you search on the home page appear here');
  static String get clearSearchHistoryTip =>
      _t('清空搜索历史', 'Clear search history');
  static String get deleteAction => _t('删除', 'Delete');

  // Backup
  static String get backupTitle => _t('数据备份恢复', 'Backup & restore');
  static String get backupContentHeader => _t('备份内容', 'Backup content');
  static String get serversCountUnit => _t(' 个', ' servers');
  static String get exportBackup => _t('导出备份', 'Export backup');
  static String get exportBackupSub => _t('保存为 JSON 文件', 'Save as JSON file');
  static String get backupFormats => _t('导入格式', 'Import formats');
  static String get backupFormatHint => _t(
      '同时支持完整备份 JSON/ZIP、收藏导出 JSON 与黑名单导出 JSON；导入前会显示各段数量预览。',
      'Supports full backup JSON/ZIP, favorites JSON and blocklist JSON. A section count preview is shown before import.');
  static String get backupPreviewTitle => _t('导入预览', 'Import preview');
  static String get importFavoritesDetected =>
      _t('检测到收藏导出', 'Favorites export detected');
  static String get importBlockedTagsDetected =>
      _t('检测到黑名单导出', 'Blocklist export detected');
  static String get importBackup => _t('导入备份', 'Import backup');
  static String get exportZipBackup => _t('导出 ZIP 备份', 'Export ZIP backup');
  static String get exportZipBackupSub => _t('备份 JSON + 图片清单（不含图片本体）',
      'Backup JSON + image manifest (no image binaries)');
  static String get importBackupSub =>
      _t('从 JSON / ZIP 文件恢复', 'Restore from a JSON / ZIP file');
  static String get backupImported => _t('备份已导入', 'Backup imported');
  static String get importFailed => _t('导入失败', 'Import failed');
  static String get exportFailed => _t('导出失败', 'Export failed');
  static String get exportedTo => _t('已导出: ', 'Exported: ');
  static String get backupShared => _t('已调起分享面板，请选择保存位置或发送方式',
      'Share sheet opened — pick where to save or send it.');
  static String get confirmAction => _t('确认', 'Confirm');
  static String backupVersionTooNew(int supported) => _t(
      '备份版本过新，当前应用最高支持 v$supported',
      'Backup is from a newer version; this app supports up to v$supported');
  static String get unsavedChanges => _t('未保存的更改', 'Unsaved changes');
  static String get importConfirmTitle => _t('确认导入备份？', 'Import this backup?');
  static String get importConfirmBody => _t(
      '导入会合并服务器、收藏、下载记录、浏览与搜索历史、黑名单、保存的搜索和图集进度，并覆盖应用设置。旧 Hosts 数据将被忽略。此操作不可撤销。',
      'Import merges servers, favorites, downloads, viewing and search history, blocked tags, saved searches and pool progress, and overwrites app settings. Legacy host mappings are ignored. This cannot be undone.');
  static String backupLegacyHostsWarning(int count) => _t(
      '此备份还包含 $count条旧 Hosts映射；这些记录不会恢复，其余数据将继续导入。',
      'This backup also contains $count legacy Hosts mappings. They will not be restored; all other data will be imported.');
  static String get backupNothingToImport =>
      _t('没有可导入的数据', 'No importable data');
  static String get skippedRecords => _t('跳过', 'skipped');

  // Privacy
  static String get privacyTitle => _t('隐私', 'Privacy');
  static String get sectionDataManage => _t('数据管理', 'Data management');
  static String get clearSearchHistory => _t('清除搜索历史', 'Clear search history');
  static String get clearSearchHistorySub =>
      _t('删除所有搜索关键词记录', 'Delete all saved search keywords');
  static String get clearViewHistory => _t('清除浏览历史', 'Clear browsing history');
  static String get clearViewHistorySub =>
      _t('删除所有浏览记录', 'Delete all viewing history');
  static String get clearDownloadRecords =>
      _t('清除下载记录', 'Clear download records');
  static String get clearDownloadRecordsSub => _t('删除下载历史（已保存的图片不受影响）',
      'Delete the download log (saved images are not affected)');
  // 用户可选的安全评级过滤与关闭确认
  static String get safeModeTitle => _t('安全模式', 'Safe mode');
  static String get safeModeSubOn => _t('浏览时只取安全档内容（各站点按自己的口径映射）',
      'Browsing only requests safe-rated content (mapped per site)');
  static String get safeModeSubOff =>
      _t('已关闭：可能显示成人内容', 'Off: adult content may appear');
  static String get ageGateTitle => _t('确认年龄', 'Confirm your age');
  static String get ageGateBody => _t(
      '关闭安全模式后可能看到成人内容。请确认你已达到所在地区的法定成年年龄；本确认只保存在本机，不上传。',
      'Turning safe mode off may show adult content. Please confirm you are of legal age where you live. This confirmation is stored only on this device and is never uploaded.');
  static String get ageGateConfirm =>
      _t('我已成年，继续', 'I am of legal age, continue');

  // 内容来源与举报（IFF：可屏蔽 / 可举报 / 有申诉）
  static String get contentSourceEntry =>
      _t('内容来源与举报', 'Content sources & reporting');
  static String get contentSourceSub => _t(
      '管理站点来源、评级过滤与内容屏蔽', 'Manage sites, rating filters and blocked content');
  static String get contentSourceIntro => _t(
      '本应用提供常见图站的连接模板，也支持自定义服务器。图片和视频由你选择的服务器提供，应用不托管内容。你可以随时移除站点，或用评级筛选和标签黑名单控制浏览内容。',
      'This app includes connection templates for common image boards and supports custom servers. Images and videos come from the servers you choose; the app does not host content. Remove sites or use rating filters and blocked tags to control browsing.');
  static String get contentSourceServersHeader =>
      _t('你添加的服务器', 'Servers you added');
  static String get contentSourceServersHint => _t(
      '内容来自这些服务器。点一条可在浏览器中打开该站，使用它自己的举报入口。',
      'Content comes from these servers. Tap one to open it in a browser and use that site\'s own reporting entry.');
  static String get contentSourceBlockHeader => _t('屏蔽内容', 'Blocking content');
  static String get contentSourceBlockBody => _t(
      '标签黑名单可以屏蔽特定标签（首页、探索、图集都生效）；移除服务器则会彻底断开该站的一切访问。',
      'The tag blacklist hides specific tags (applies to home, explore and pools). Removing a server cuts off all access to that site.');
  static String get contentSourceReportHeader =>
      _t('举报内容', 'Reporting content');
  static String get contentSourceReportBody => _t(
      '内容托管在你添加的服务器上，因此举报的正确去向是该站自身的举报入口（在上面的列表里打开站点，找到对应的帖子/图片并使用站内举报）。应用自身不托管、不中转任何内容。',
      'Content is hosted by the servers you added, so reports belong to that site\'s own reporting entry (open it above, find the post and use the site\'s report action). This app hosts and relays nothing.');
  static String get contentSourceAppealHeader => _t('联系我们', 'Contact');
  static String get contentSourceAppealBody => _t(
      '应用功能问题和建议请前往「关于」页面打开 GitHub Issues。内容相关问题请联系来源站点。',
      'For app issues and suggestions, open GitHub Issues from the About page. Contact the source site about its content.');
  static String get openInBrowser => _t('在浏览器中打开', 'Open in browser');
  static String get noServerToOpen => _t('还没有添加任何服务器', 'No servers added yet');

  // 安全模式与引擎能力冲突（引擎不支持按评级过滤）
  static String get safeModeBlockedTitle =>
      _t('该站点不支持评级过滤', 'This site cannot filter by rating');
  static String get safeModeBlockedBody => _t(
      '安全模式只放行安全档内容，而当前站点（视频站 / zerochan / shimmie2 一类）不支持按评级查询——继续浏览等于把安全模式当摆设。请切换到支持评级过滤的站点，或关闭安全模式（需先确认年龄）。',
      'Safe mode only allows safe-rated content, but the current site (video sites, zerochan, shimmie2 and the like) cannot query by rating — browsing it would make safe mode meaningless. Switch to a site that supports rating filters, or turn safe mode off (age confirmation required).');
  static String get openServers => _t('切换站点', 'Switch site');
  static String get openSafeModeSettings => _t('安全模式设置', 'Safe mode settings');

  /// 限流等待提示（OPT §3.8）：告诉用户为什么进度不动、以及会自动继续。
  static String rateLimitedRetry(int seconds) => _t('服务器限流，$seconds 秒后自动重试',
      'Server is rate limiting; retrying in $seconds s');

  /// 未完成下载的续跑提示（OPT §3.3）。
  static String get resumeDownloadsTitle =>
      _t('有未完成的下载', 'Unfinished downloads');
  static String resumeDownloadsBody(int count) => _t(
      '上次有 $count 个下载没完成，要继续吗？（已下载的部分会接着下）',
      '$count download(s) were left unfinished. Continue? (partial files resume)');
  static String get resumeAction => _t('继续', 'Continue');
  static String get ignoreAction => _t('忽略', 'Ignore');
  static String get downloadStalled => _t('下载超时：服务端长时间没有数据，请重试',
      'Download timed out: the server sent no data for a while, please retry');

  static String get sectionPrivacyNote => _t('隐私声明', 'Privacy notes');
  static String get dataCollection => _t('数据收集', 'Data collection');
  static String get dataCollectionSub => _t(
      'BooruNova 不会收集或上传任何个人信息。所有数据（设置、收藏、历史记录）仅存储在本地设备中。',
      'BooruNova never collects or uploads personal data. Everything (settings, favorites, history) stays on this device.');
  static String get networkRequests => _t('网络请求', 'Network requests');
  static String get networkRequestsSub => _t(
      '仅在你主动浏览、搜索和下载时向 Booru 服务器发起请求，不会连接第三方分析或追踪服务。',
      'Requests are only made to booru servers when you browse, search or download. No third-party analytics or tracking.');
  static String get searchHistoryCleared =>
      _t('搜索历史已清除', 'Search history cleared');
  static String get viewHistoryCleared =>
      _t('浏览历史已清除', 'Browsing history cleared');
  static String get downloadRecordsCleared =>
      _t('下载记录已清除', 'Download records cleared');

  // Settings
  static String get appearance => _t('外观', 'Appearance');
  static String get theme => _t('主题', 'Theme');
  static String get defaultServer => _t('默认服务器', 'Default server');
  static String get defaultServerSubtitle =>
      _t('启动时默认加载的服务器', 'Server loaded on startup');
  static String get chooseTheme => _t('选择主题', 'Choose theme');
  static String get system => _t('跟随系统', 'System');
  static String get light => _t('浅色', 'Light');
  static String get dark => _t('深色', 'Dark');
  static String get midnight => _t('午夜', 'Midnight');
  static String get noneAutoSelect =>
      _t('无（自动选择第一个）', 'None (first one automatically)');
  static String get dataManagement => _t('数据管理', 'Data management');
  static String get clearCache => _t('清除缓存', 'Clear cache');
  static String get clearCacheSubtitle =>
      _t('删除已下载的图片缩略图', 'Delete downloaded thumbnails');
  static String get about => _t('关于', 'About');
  static String get aboutSub => _t('版本信息、开源许可', 'Version info, license');
  static String get privacyEntrySub => _t('隐私设置', 'Privacy settings');
  static String get openSource => _t('开源协议', 'License');
  static String get tempFiles => _t(' 个临时文件', ' temp files');
  static String get historyCleared => _t('历史已清除', 'History cleared');
  static String get downloadHistoryCleared =>
      _t('下载历史已清除', 'Download history cleared');

  // Server Page
  static String get noServersAdded => _t('还没有添加服务器', 'No servers added');
  static String get addBooruSite =>
      _t('添加一个 Booru 站点开始浏览图片', 'Add a booru site to start browsing');
  static String get myServers => _t('我的服务器', 'My servers');
  static String get editExisting => _t('编辑现有', 'Edit existing');
  static String get addAnotherHint => _t('点击可再添加一个', 'Tap to add another');
  static String get popularSites => _t('热门站点', 'Popular sites');
  static String get removeServer => _t('删除服务器？', 'Remove server?');
  static String get deleteConfirm => _t('确认删除"', 'Remove "');
  static String get deleteConfirmEnd =>
      _t('？此操作不可撤销。', '"? This cannot be undone.');
  static String get delete => _t('删除', 'Delete');
  static String get edit => _t('编辑', 'Edit');
  static String get editServer => _t('编辑服务器', 'Edit server');
  static String get addNewServer => _t('添加服务器', 'Add server');
  static String get serverName => _t('服务器名称', 'Server name');

  /// 自定义站点输入使用示例域名，与预置站点选择分开。
  static String get serverNameHint => _t('我的图站', 'My board');
  static String get serverUrl => _t('服务器地址', 'Server URL');
  static String get serverUrlHint =>
      _t('https://your-board.example.com', 'https://your-board.example.com');
  static String get engineType => _t('引擎类型', 'Engine type');
  static String get searchTagHint => _t('搜索标签...', 'Search tags...');
  static String get required => _t('必填', 'Required');
  static String get authenticationOptional =>
      _t('身份验证（可选）', 'Authentication (optional)');
  static String get apiKey => _t('API Key', 'API Key');
  static String get apiKeyHint => _t('如不需要请留空', 'Leave empty if not needed');
  static String get login => _t('登录名 / 用户名', 'Login / username');
  static String get loginHint => _t('如不需要请留空', 'Leave empty if not needed');
  static String get saveChanges => _t('保存修改', 'Save changes');
  static String get addServerBtn => _t('添加服务器', 'Add server');
  static String get addSite => _t('添加站点', 'Add site');
  static String get engineMatchResults => _t('引擎匹配结果', 'Engine match results');
  static String get confirmAdd => _t('确认添加', 'Confirm');
  static String get enterUrlToMatch =>
      _t('输入站点地址自动匹配引擎', 'Enter a site URL to auto-match the engine');
  static String get urlHint =>
      _t('https://your-board.example.com', 'https://your-board.example.com');
  static String get reorder => _t('排序', 'Reorder');
  static String get done => _t('完成', 'Done');
  static String get addedTag => _t('已添加', 'Added');

  // Server probe / scan
  static String get scanTitle => _t('服务器探测', 'Server probe');
  static String get scanCancel => _t('取消', 'Cancel');
  static String get scanContinue => _t('继续', 'Continue');
  static String get scanStart => _t('探测', 'Probe');
  static String get scanClose => _t('关闭', 'Close');
  static String get scanIdleHint =>
      _t('点击"探测"开始匹配引擎', 'Tap "Probe" to match an engine');

  /// 探测页的输入提示（日志区第一行）。
  static String get probeInputHint =>
      _t('输入站点地址后点击"探测"', 'Enter a site URL, then tap "Probe"');

  // Content / Browse
  static String get content => _t('内容', 'Content');
  static String get tapToView => _t('点击查看', 'Tap to view');
  static String get nsfw => _t('NSFW', 'NSFW');
  static String get noContent => _t('暂无内容', 'Nothing here yet');
  static String get poolEmpty => _t('该图集暂无内容', 'This pool is empty');
  static String poolLoadedOf(int loaded, int total) =>
      _t('已加载 $loaded / 共 $total', '$loaded of $total loaded');
  static String get poolJumpTo => _t('跳到指定张', 'Jump to item');
  static String get poolJumpHint =>
      _t('输入序号（从 1 开始）', 'Item number (starts at 1)');
  static String get poolJumpInvalid => _t('请输入有效序号', 'Enter a valid number');
  static String poolContinueAt(int oneBased) =>
      _t('继续上次：第 $oneBased 张', 'Continue at item $oneBased');

  static String get domain => _t('域名', 'Domain');
  static String get domainHint =>
      _t('例如 your-board.example.com', 'e.g. your-board.example.com');
  static String get ipAddress => _t('IP 地址', 'IP address');
  static String get ipHint => _t('例如 1.2.3.4', 'e.g. 1.2.3.4');
  static String get add => _t('添加', 'Add');
  static String get importSuccess => _t('导入成功', 'Imported');
  static String get save => _t('保存', 'Save');
  static String get saved => _t('已保存', 'Saved');

  // Blacklist page
  static String get blockThisTag => _t('屏蔽这个标签？', 'Block this tag?');
  static String blockThisTagBody(String tag) => _t(
      '「$tag」将不再出现在列表里。选「全局」则在所有站点生效。',
      '“$tag” will no longer appear in lists. Choose global to hide it on every site.');
  static String get blockGlobally => _t('全局屏蔽', 'Block everywhere');
  static String get blockOnThisSite => _t('仅本站屏蔽', 'Block on this site');
  static String get blockScope => _t('作用域', 'Scope');
  static String get scopeGlobal => _t('全局（所有站点）', 'Global (all sites)');
  static String get scopeGlobalShort => _t('全局', 'Global');
  static String get scopeSiteHint => _t(
      '站点作用域只在该站点生效；各站标签体系不同，所以「只想在某站屏蔽」是常见需求',
      'A site scope applies only on that site — tag taxonomies differ per site, so this is a common need');
  static String blockScopeFor(String name) => _t('仅 $name', '$name only');

  static String get importBlockedTags => _t('导入黑名单', 'Import blocklist');
  static String get exportBlockedTags => _t('导出黑名单', 'Export blocklist');
  static String get editBlockedTag => _t('编辑屏蔽标签', 'Edit blocked tag');
  static String get blockedTagUpdated => _t('屏蔽标签已更新', 'Blocked tag updated');
  static String get blockedTagUpdateFailed =>
      _t('屏蔽标签更新失败', 'Failed to update blocked tag');
  static String importedBlockedTags(int count) =>
      _t('已导入 $count 个屏蔽标签', 'Imported $count blocked tag(s)');
  static String get blockedTagsImportFailed =>
      _t('导入失败：文件格式不正确', 'Import failed: invalid file format');
  static String get searchBlockedTags =>
      _t('搜索屏蔽标签或站点', 'Search blocked tags or sites');
  static String get noBlockedTagsMatch =>
      _t('没有匹配的屏蔽标签', 'No matching blocked tags');
  static String get blacklistTitle => _t('已屏蔽标签', 'Blocked tags');
  static String get addBlockedTag => _t('添加屏蔽标签', 'Add blocked tag');
  static String get addBlockedTagHint =>
      _t('输入标签名，多个用空格分隔', 'Enter tag names separated by spaces');
  static String get noBlockedTags => _t('暂无屏蔽标签', 'No blocked tags yet');
  static String get removeAction => _t('移除', 'Remove');

  // Explore page
  static String get randomPost => _t('随机一图', 'Random post');
  static String get dailyHot => _t('每日热门', 'Daily popular');
  static String get favoritesPreview => _t('收藏速览', 'Favorites preview');
  static String get randomFavorite => _t('随机收藏', 'Random favorite');
  static String get exploreHot => _t('热门', 'Popular');
  static String get exploreLatest => _t('最新', 'Latest');
  static String get exploreRandom => _t('随机', 'Random');

  // Pools page
  static String get poolsUnsupported =>
      _t('当前站点不支持图集，或暂无图集', 'This site has no pools, or does not support them');
  static String get poolCountUnit => _t('张', 'images');

  // Search page
  static String get noMatchingTags => _t('没有匹配的标签', 'No matching tags');
  static String get insertTag => _t('插入标签', 'Insert tag');
  static String get recentCombos => _t('最近组合', 'Recent combinations');
  static String get suggestionsFailed =>
      _t('建议加载失败', 'Failed to load suggestions');
  static String get switchColumns => _t('切换列数', 'Cycle columns');
  static String get backToTop => _t('回到顶部', 'Back to top');
  static String get backAction => _t('返回', 'Back');
  static String get recentSearches => _t('最近搜索', 'Recent searches');
  static String get savedSearches => _t('我的搜索', 'Saved searches');
  static String get saveSearch => _t('收藏当前查询', 'Save this search');
  static String get saveSearchName => _t('名称', 'Name');
  static String get saveSearchHint => _t('例如：高分原神', 'e.g. high score');
  static String get savedSearchSaved => _t('已收藏这个查询', 'Search saved');
  static String get savedSearchRemoved =>
      _t('已删除保存的搜索', 'Saved search removed');
  static String get trendingTags => _t('热门标签', 'Trending tags');
  static String get noTrendingTags =>
      _t('当前站点暂无热门标签', 'No trending tags on this site');
  static String get trendingTagsFailed =>
      _t('热门标签加载失败', 'Failed to load trending tags');
  static String searchFor(String query) => _t('搜索「$query」', 'Search "$query"');

  // About page
  static String get versionLabel => _t('版本', 'Version');
  static String get sourceCode => _t('源代码', 'Source code');
  static String get reportIssue => _t('反馈问题', 'Report an issue');

  // 诊断导出（本地错误日志，用户主动分享才离开设备）
  static String get exportDiagnostics => _t('导出诊断信息', 'Export diagnostics');
  static String get exportDiagnosticsSub => _t('本地错误日志，仅在你主动分享时离开设备',
      'Local error log; it only leaves the device when you share it');

  /// 删除下载记录时的勾选项：是否连带删除本机那份文件。
  static String get deleteLocalFile => _t('同时删除本机文件（相册里的副本不受影响）',
      'Also delete the file on this device (the gallery copy stays)');
  static String get noDiagnostics =>
      _t('暂无诊断记录（没有捕获到错误）', 'No diagnostics recorded (no errors captured)');

  // Server editor
  static String get engineTypeNotSet => _t('引擎类型未设置', 'Engine type not set');
  static String get engineTypeNotSetMessage => _t('未选择引擎类型，此站点可能无法正常浏览。是否仍要保存？',
      'No engine type selected. This site may not work correctly. Save anyway?');
  static String get engineAutoOther => _t('自动/其他', 'Auto / Other');
  static String get engineNotImplemented => _t('此引擎尚未实现，添加后可能无法正常浏览',
      'This engine is not implemented yet, so browsing may not work.');
  // 站点级偏好（§6.4）：全部免费的核心可用性
  // 站点健康面板（OPT §5.4）
  static String get serverHealth => _t('站点健康', 'Site health');
  static String get healthSummary => _t('健康概览', 'Health overview');
  static String get healthDetail => _t('健康详情', 'Health details');
  static String get checkAllServers => _t('检查全部', 'Check all');
  static String get healthUnknown => _t('未检查', 'Not checked');
  static String get healthChecking => _t('检查中', 'Checking');
  static String get healthOk => _t('正常', 'Reachable');
  static String get healthSlow => _t('偏慢', 'Slow');
  static String get healthRejected => _t('被拒绝（403/401）', 'Rejected (403/401)');
  static String get healthError => _t('服务端错误', 'Server error');
  static String get healthUnreachable => _t('连不上', 'Unreachable');
  static String healthLatency(int ms) => _t('$ms ms', '$ms ms');

  static String get serverPreferences => _t('站点偏好', 'Site preferences');
  static String get serverPreferencesSub =>
      _t('只影响这个站点', 'Applies to this site only');
  static String get visibleRating => _t('可见评级', 'Visible rating');
  static String get visibleRatingSub => _t('浏览这个站点时默认取哪一档；安全模式开启时仍然只取安全档',
      'Default rating tier when browsing this site; safe mode still limits it to safe');
  static String get ratingFollowGlobal => _t('跟随全局', 'Follow global');
  static String get serverQualitySub =>
      _t('下载这个站点的图片时用的画质', 'Quality used when downloading from this site');
  static String get cloudflareTitle => _t('站点验证', 'Site verification');
  static String get cloudflareHint => _t(
      '该站点启用了 Cloudflare 验证。完成下方页面中的验证后，点「完成验证」保存 Cookie，再重试刚才的操作。',
      'This site uses Cloudflare verification. Complete the challenge below, tap “Finish verification” to save cookies, then retry.');
  static String get cloudflareComplete => _t('完成验证', 'Finish verification');
  static String get cloudflareDetected =>
      _t('已检测到 cf_clearance', 'cf_clearance detected');
  static String get cloudflareNoCookie => _t('还没有检测到验证 Cookie，请先完成页面中的挑战',
      'Verification cookie not found yet. Complete the challenge first.');
  static String get cloudflareVerifiedRetry =>
      _t('验证完成，请重试刚才的操作', 'Verification complete. Retry the previous action.');
  static String get downloadConcurrency =>
      _t('批量下载并发数', 'Batch download concurrency');
  static String downloadConcurrencyValue(int n) => _t('同时下载 $n 张（1 最省流量、6 最快）',
      'Download $n at a time (1 = gentlest, 6 = fastest)');
  static String get previewQuality => _t('预览画质', 'Preview quality');
  static String get previewQualitySub => _t('查看器里加载哪张（跟随全局时用设置 → 下载里的预览画质）',
      'Which image the viewer loads (follows the global preview quality in Settings → Downloads)');
  static String get defaultSort => _t('默认排序', 'Default sort');
  static String get defaultSortSub => _t('打开搜索页时预选的排序；「搜索页当前选择」= 不干预',
      'Pre-selected sort when opening search; “Search page choice” means no override');
  static String get sortFollowSearch => _t('搜索页当前选择', 'Search page choice');
  static String get downloadSubdir => _t('下载子目录', 'Download subfolder');
  static String get downloadSubdirSub => _t('相对全局下载目录；留空则直接放在全局目录里',
      'Relative to the global download folder; empty means the global folder itself');
  static String get downloadSubdirHint => _t('例如 danbooru', 'e.g. danbooru');
  static String get invalidSubdir => _t(
      '只能是一层目录名（不能有斜杠或 ..）', 'Must be a single folder name (no slashes or ..)');
  static String get credentialsNotStored => _t(
      '站点已保存，但凭据没能写入系统安全存储（本次会话内有效，重启后需要重新填写）',
      'Site saved, but the credentials could not be written to secure storage (valid for this session only; re-enter after restart)');
  static String get engineNoAuthNeeded => _t(
      '此引擎无需凭据（登录信息只对 Danbooru / Gelbooru / Moebooru / e621 / Rule34 这类站点有效）',
      'This engine needs no credentials (login only applies to Danbooru / Gelbooru / Moebooru / e621 / Rule34 style sites)');
  static String get engineNotImplementedSuffix =>
      _t('（未实现）', ' (not implemented)');
  static String get invalidUrl =>
      _t('请输入有效的站点地址', 'Enter a valid site address');
  static String get urlSchemeUnsupported => _t('只支持 http:// 或 https:// 开头的地址',
      'Only http:// or https:// addresses are supported');
  static String get urlSchemeWillBeAdded => _t('未填写协议，保存时会自动补全为 https://',
      'No scheme entered. https:// will be added on save.');
  static String get urlInsecureWarning => _t(
      'http:// 是明文传输，登录名与 API Key 可能被窃听，建议改用 https://',
      'http:// is not encrypted. Your login and API key could be intercepted; prefer https://.');
  static String get serverUrlExistsTitle =>
      _t('该地址已存在', 'Address already added');
  static String serverUrlExistsMessage(String name) => _t(
      '「$name」已经在用这个地址。要改为编辑它吗？',
      '"$name" already uses this address. Edit it instead?');
  static String get saveAnyway => _t('仍然保存', 'Save anyway');

  // Invalid route page (router)
  static String get invalidLink => _t('链接无效', 'Invalid link');
  static String get invalidLinkHint =>
      _t('请从主页重新进入', 'Please re-enter from the home page');
  static String get backToHome => _t('返回主页', 'Back to home');

  // Errors
  static String get somethingWentWrong => _t('出错了', 'Something went wrong');
  static String get retry => _t('重试', 'Retry');

  // 加载更多
  static String get loadMoreFailed => _t('加载更多失败', 'Failed to load more');
  static String get retryLoadMore => _t('重试加载', 'Retry loading');
  static String get loadMore => _t('继续加载', 'Load more');

  // 下载目录
  static String get downloadDirNotWritable => _t('这个目录不可写（系统限制或存储权限），请换一个目录',
      "That folder isn't writable (system restriction or storage permission). Pick another one.");

  // 整页都被黑名单屏蔽（不能和「没有结果」共用文案，否则用户以为搜不到）
  static String get allPostsBlocked =>
      _t('结果均被黑名单屏蔽', 'All results are blocked');
  static String get allPostsBlockedHint => _t(
      '这一页的帖子都命中了你的标签黑名单。继续加载下一页，或去设置里调整黑名单。',
      'Every post on this page matched your tag blacklist. Load the next page, or adjust the blacklist in settings.');
  static String get noServerSelected => _t('尚未选择站点，请先在「服务器」中添加一个',
      'No site selected yet. Add one in Servers first.');

  // 底层异常 → 用户提示（供 _friendlyError 使用）
  static String get errTimeout => _t('连接超时，请检查网络或 DoH设置',
      'Connection timed out. Check your network or DoH settings.');
  static String get errReceiveTimeout =>
      _t('服务器响应超时，请稍后重试', 'Server took too long to respond. Try again later.');
  static String get errRefused =>
      _t('连接被拒绝，请检查服务器地址是否正确', 'Connection refused. Check the server address.');
  static String get errDns => _t('域名解析失败，请检查网络或服务器地址',
      'DNS lookup failed. Check your network or the server address.');
  static String get errTls => _t('安全连接失败（证书校验未通过），请检查系统时间或网络环境',
      'Secure connection failed (certificate not verified). Check the system clock or network.');
  static String get err403 => _t('访问被拒绝（403），可能需要登录或 API 密钥',
      'Access denied (403). You may need to sign in or set an API key.');
  static String get err404 => _t('资源不存在（404），服务器地址可能已变更',
      'Not found (404). The server address may have changed.');
  static String get err429 =>
      _t('请求过于频繁（429），请稍后再试', 'Too many requests (429). Try again later.');
  static String get err5xx =>
      _t('服务器内部错误（5xx），请稍后再试', 'Server error (5xx). Try again later.');
  static String get errNetwork =>
      _t('网络异常，请检查网络连接', 'Network error. Check your connection.');
  static String get errUnknown =>
      _t('请求失败，请稍后重试', 'Request failed. Please try again later.');
  static String get errBadPayload => _t('服务器返回数据异常，可能不是有效的 Booru 站点',
      'Unexpected response. This may not be a valid booru site.');

  // Sort options - labels for display
  static String sortLabel(String key) {
    switch (key) {
      case 'relevance':
        return sortRelevance;
      case 'score':
        return sortScore;
      case 'date':
        return sortDate;
      case 'rating':
        return sortRating;
      default:
        return key;
    }
  }

  /// 底层异常 → 面向用户的提示。
  ///
  /// 放在文案层而不是某个页面里：此前它是 `home_content` 的私有函数，
  /// 其他页面（探索/图集/图集详情）只能把 `e.toString()` 的英文栈丢给用户。
  /// 全应用一份映射，也保证同一个错误在任何页面说法一致。
  static String friendlyError(Object error) {
    final raw = error.toString();
    // 哨兵错误码（page_state 在「未选站点」时写入）在这里映射成文案，
    // 避免状态层硬编码语言。
    const noServerSentinel = 'noServerSelected';
    if (raw.contains(noServerSentinel)) {
      return noServerSelected;
    }

    // 结构化优先：DioException 自带**类型**与**状态码**，比在字符串里找
    // 'connection timeout' / 'status code of 404' 可靠得多——dio 换一句
    // 文案、换一个语言，字符串匹配就默默失效，用户又看到裸异常。
    // 字符串匹配仍然保留在下面，兜住被包装过的、非 dio 的异常。
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
          return errTimeout;
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return errReceiveTimeout;
        case DioExceptionType.badCertificate:
          return errTls;
        case DioExceptionType.badResponse:
          final code = error.response?.statusCode ?? 0;
          if (code == 403) return err403;
          if (code == 404) return err404;
          if (code == 429) return err429;
          if (code >= 500) return err5xx;
        case DioExceptionType.connectionError:
          // 具体是 DNS 还是拒绝连接，要看内层 SocketException 的文案
          final inner = error.error?.toString() ?? '';
          if (inner.contains('Failed host lookup') ||
              inner.contains('No address associated with hostname')) {
            return errDns;
          }
          if (inner.contains('Connection refused')) return errRefused;
          return errNetwork;
        case DioExceptionType.transformTimeout:
          // 解析超时：用户该做的动作和接收超时一样（等等再试）
          return errReceiveTimeout;
        case DioExceptionType.cancel:
        case DioExceptionType.unknown:
          break;
      }
    }
    if (raw.contains('connection timeout') ||
        raw.contains('Connection timeout') ||
        raw.contains('connectionTimeout')) {
      return errTimeout;
    }
    if (raw.contains('receiveTimeout') || raw.contains('Receive timeout')) {
      return errReceiveTimeout;
    }
    if (raw.contains('Connection refused')) {
      return errRefused;
    }
    if (raw.contains('Failed host lookup') ||
        raw.contains('No address associated with hostname')) {
      return errDns;
    }
    if (raw.contains('HandshakeException') || raw.contains('CERTIFICATE')) {
      return errTls;
    }
    if (RegExp(r'status (code )?of 403').hasMatch(raw)) {
      return err403;
    }
    if (RegExp(r'status (code )?of 404').hasMatch(raw)) {
      return err404;
    }
    if (RegExp(r'status (code )?of 429').hasMatch(raw)) {
      return err429;
    }
    if (RegExp(r'status (code )?of 5\d\d').hasMatch(raw)) {
      return err5xx;
    }
    if (raw.contains('SocketException')) {
      return errNetwork;
    }
    if (raw.contains('XML') || raw.contains('parser') || raw.contains('json')) {
      return errBadPayload;
    }
    // 没命中任何已知形态：给一句通用文案，**不要**把原文丢给用户。
    //
    // 此前这里会返回原文的前两行——而原文是
    // `DioException [bad response]: ...\n#0 DioMixin.fetch ...` 这种英文栈，
    // 用户看不懂，也做不了任何事。技术细节有诊断日志（diagnostic_log）负责，
    // 面向用户的这一层只负责说「失败了，可以重试」。
    return errUnknown;
  }

  // 查看器 / 视频 / 站点 / 隐私体验增强
  static String get videoLoop => _t('视频自动循环', 'Loop videos');
  static String get videoLoopSub =>
      _t('短视频播完后自动从头重播', 'Automatically replay videos when finished');
  static String get rewind10s => _t('快退 10 秒', 'Rewind 10s');
  static String get forward10s => _t('快进 10 秒', 'Forward 10s');
  static String get speedBoostActive => _t('2x 倍速播放', '2x speed');
  static String get shareImage => _t('分享图片', 'Share image');
  static String get shareLink => _t('分享链接', 'Share link');
  static String get reverseImageSearch => _t('以图搜图', 'Reverse image search');
  static String get setDefaultServer => _t('设为默认站点', 'Set as default');
  static String get unsetDefaultServer => _t('取消默认站点', 'Clear default');
  static String get defaultServerBadge => _t('默认', 'Default');
  static String get copyServerInfo => _t('复制站点信息', 'Copy site info');
  static String get serverInfoCopied =>
      _t('已复制站点信息（不含凭据）', 'Site info copied (without credentials)');
  static String get privacyScreenTitle =>
      _t('防截屏与后台模糊', 'Secure screen & recents blur');
  static String get privacyScreenSub => _t(
      '禁止系统截屏并在多任务切换界面隐藏应用画面（仅 Android）',
      'Block screenshots and hide app preview in recent apps (Android)');
  static String get copiedToClipboard => _t('已复制', 'Copied');
  static String get videoLayoutSingle => _t('单列大图', 'Large cards');
  static String get videoLayoutTwoCol => _t('双列卡片', '2-col cards');
  static String get videoDuration => _t('时长', 'Duration');
  static String get videoFeedBadge => _t('视频模式', 'Video view');
  static String get videoQuality => _t('清晰度', 'Quality');
  static String get clearSearch => _t('清除搜索', 'Clear search');
  static String get modeSepia => _t('暖纸', 'Warm Paper');
  static String get modeNord => _t('北欧蓝灰', 'Nord');
  static String get modeRose => _t('绯樱暗调', 'Dusk Rose');
  static String get modeForest => _t('松林深绿', 'Deep Forest');

  // 下载命名模板 / 标签侧车 / 无痕浏览 / 本地应用锁
  static String get downloadTemplateTitle =>
      _t('文件名与子目录模板', 'Filename & folder template');
  static String get downloadTemplateSub => _t(
      '默认格式；可按 {site}/{artist}/{id}_{character} 自动归档',
      'Default naming; customize with {site}/{artist}/{id}_{character}');
  static String get downloadTemplateDefault => _t('默认（站点_ID_原文件名）', 'Default');
  static String get downloadTemplateCustom => _t('自定义模板', 'Custom template');
  static String get downloadTemplateTokens => _t(
      '可用变量：{site} {artist} {character} {copyright} {id} {rating} {score} {ext}',
      'Tokens: {site} {artist} {character} {copyright} {id} {rating} {score} {ext}');
  static String downloadTemplatePreview(String sample) =>
      _t('预览：$sample', 'Preview: $sample');
  static String get downloadSidecarTitle =>
      _t('导出标签侧车文件', 'Export tag sidecar');
  static String get downloadSidecarSub => _t(
      '下载时同步保存 .txt（逗号标签）或 .json 元数据，便于素材库检索',
      'Save companion .txt tags or .json metadata beside downloads');
  static String get downloadSidecarNone => _t('关闭', 'Off');
  static String get incognitoTitle => _t('无痕浏览', 'Incognito mode');
  static String get incognitoSub => _t(
      '开启期间不记录浏览历史与搜索历史',
      'Pause recording viewing history and search history');
  static String get incognitoActiveBadge => _t('无痕中', 'Incognito');
  static String get appLockTitle => _t('应用隐私锁（PIN）', 'App lock (PIN)');
  static String get appLockSub => _t(
      '启动与从后台返回时要求输入 4–6 位数字 PIN 解锁',
      'Require a 4-6 digit PIN on launch and when returning from background');
  static String get appLockChangePin => _t('修改 PIN 码', 'Change PIN');
  static String get appLockTimeoutTitle => _t('后台锁定延迟', 'Auto-lock delay');
  static String get appLockTimeoutImmediate => _t('立即锁定', 'Immediately');
  static String get appLockTimeout1m => _t('1 分钟后', 'After 1 min');
  static String get appLockTimeout5m => _t('5 分钟后', 'After 5 min');
  static String get appLockSetupTitle => _t('设置 4–6 位 PIN 码', 'Set 4-6 digit PIN');
  static String get appLockConfirmTitle => _t('再次输入确认 PIN', 'Confirm PIN');
  static String get appLockEnterTitle => _t('输入 PIN 解锁 BooruNova', 'Enter PIN to unlock');
  static String get appLockInvalidPin => _t('请输入 4–6 位纯数字', 'Enter 4-6 digits');
  static String get appLockMismatch => _t('两次输入不一致，请重试', 'PINs do not match');
  static String get appLockWrongPin => _t('PIN 码错误，请重试', 'Incorrect PIN');
  static String get appLockSaved => _t('应用隐私锁已启用', 'App lock enabled');
  static String get appLockDisabled => _t('应用隐私锁已关闭', 'App lock disabled');
  static String get appLockUnlock => _t('解锁', 'Unlock');

  // 多收藏夹与智能画集
  static String get collectionAll => _t('全部收藏', 'All');
  static String get collectionPortrait => _t('竖屏壁纸', 'Portrait HD');
  static String get collectionLandscape => _t('横屏画作', 'Landscape HD');
  static String get collectionVideos => _t('视频', 'Videos');
  static String get collectionCreate => _t('新建画集', 'New collection');
  static String get collectionRename => _t('重命名画集', 'Rename collection');
  static String get collectionDelete => _t('删除画集', 'Delete collection');
  static String get collectionDeleteHint => _t(
      '仅删除画集分组，不会取消这些作品的收藏。',
      'Only removes the collection folder; favorited posts remain saved.');
  static String get collectionNameHint => _t('输入画集名称', 'Collection name');
  static String get collectionAssign => _t('归入画集', 'Add to collection');
  static String get collectionRemoveFromCurrent =>
      _t('移出当前画集', 'Remove from collection');
  static String get collectionUpdated => _t('画集已更新', 'Collections updated');
  static String get collectionEmptyHint =>
      _t('暂无自定义画集，点击下方新建一个吧', 'No collections yet. Create one below.');
  static String get backupSectionCollections => _t('收藏画集', 'Collections');

  // 关联差分 / 画师档案 / 翻译注释层
  static String get relatedPostsTitle => _t('关联差分', 'Related variants');
  static String get relatedParentBadge => _t('原帖', 'Parent');
  static String get artistProfileTitle => _t('画师信息', 'Artist profile');
  static String get artistOtherNames => _t('别名', 'Aliases');
  static String get artistLinks => _t('外部主页', 'Artist links');
  static String get artistNoLinks => _t('未找到画师外链', 'No external links found');
  static String get viewerNotes => _t('翻译注释', 'Translation notes');
  static String get viewerNotesHide => _t('隐藏翻译注释', 'Hide notes');
  static String get viewerNotesEmpty => _t('该图暂无翻译注释', 'No notes on this post');

  // 离线标签词典与可视化搜索构建器
  static String get tagDictSection => _t('离线标签词典', 'Offline tag dictionary');
  static String get tagDisplayModeTitle => _t('标签显示方式', 'Tag display mode');
  static String get tagDisplayOriginal => _t('仅原名', 'Original');
  static String get tagDisplayBilingual => _t('双语', 'Bilingual');
  static String get tagDisplayTranslated => _t('译名', 'Translated');
  static String tagDictStats(int builtin, int custom) => _t(
      '内置 $builtin 条高频词 + 自定义导入 $custom 条',
      '$builtin built-in + $custom custom entries');
  static String get tagDictImport => _t('导入扩展词典（CSV / JSON）', 'Import dictionary (CSV / JSON)');
  static String get tagDictImportSub => _t(
      '支持社区 Danbooru 译名表（tag,中文）与 JSON 词典，导入后支持中文直搜英文标签',
      'Import CSV (tag,translation) or JSON to search tags in your language');
  static String tagDictImported(int count) =>
      _t('已导入 $count 条标签翻译', 'Imported $count tag translations');
  static String get tagDictImportEmpty =>
      _t('未识别到有效词条', 'No valid dictionary entries found');
  static String get tagDictClearCustom => _t('清除自定义词典', 'Clear custom dictionary');
  static String get tagDictCleared => _t('已清除自定义词典', 'Custom dictionary cleared');
  static String get queryBuilderTitle => _t('高级搜索构建器', 'Advanced query builder');
  static String get qbExcludeTags => _t('排除标签（NOT）', 'Exclude tags (NOT)');
  static String get qbExcludeHint => _t('输入要排除的标签名', 'Tag to exclude');
  static String get qbOrientation => _t('画幅方向', 'Orientation');
  static String get qbPortrait => _t('竖屏', 'Portrait');
  static String get qbLandscape => _t('横屏', 'Landscape');
  static String get qbSquare => _t('方形', 'Square');
  static String get qbMinResolution => _t('最低分辨率', 'Minimum resolution');
  static String get qbMinScore => _t('最低评分', 'Minimum score');
  static String get qbMediaType => _t('媒体类型', 'Media type');
  static String get qbImagesOnly => _t('仅静态图', 'Images only');
  static String get qbVideosOnly => _t('仅视频', 'Videos only');
  static String get qbApply => _t('应用到搜索框', 'Apply to search');

  // 关注订阅流（Watchlist）
  static String get watchlistTitle => _t('关注订阅', 'Watchlist');
  static String get watchlistAdd => _t('添加订阅', 'Add subscription');
  static String get watchlistCheckNow => _t('检查更新', 'Check for updates');
  static String get watchlistMarkAllRead => _t('全部标为已读', 'Mark all read');
  static String get watchlistMarkRead => _t('标为已读', 'Mark read');
  static String get watchlistUnsubscribe => _t('取消订阅', 'Unsubscribe');
  static String get watchlistEmpty => _t('暂无关注订阅', 'No subscriptions yet');
  static String get watchlistEmptySub => _t(
      '关注画师、角色或标签组合，下拉一键检查新作品更新',
      'Watch artists, characters, or tag combos and pull to check new posts');
  static String get watchlistLastChecked => _t('上次检查', 'Checked');
  static String get watchlistPullHint => _t('下拉刷新检查更新', 'Pull down to check');
  static String get watchlistServerMissing => _t('站点已删除', 'Site removed');
  static String get watchlistSubscribeAction => _t('关注更新', 'Watch updates');
  static String get watchlistSubscribedToast =>
      _t('已加入关注订阅', 'Added to Watchlist');
  static String get watchlistToggleSave =>
      _t('加入关注订阅（追踪新帖）', 'Track new posts in Watchlist');

  // 播放器进阶手势 / 逐帧 / 流媒体外链 / 色板与 AI 参数
  static String get videoStepBackFrame => _t('上一帧', 'Previous frame');
  static String get videoStepForwardFrame => _t('下一帧', 'Next frame');
  static String get videoBrightness => _t('亮度', 'Brightness');
  static String get videoVolume => _t('音量', 'Volume');
  static String get streamHandoffTitle => _t('流媒体外链处理', 'Stream link actions');
  static String get openExternalPlayer => _t('外部播放器打开', 'Open in external player');
  static String get copyStreamUrl => _t('复制播放地址', 'Copy stream URL');
  static String get dominantColorsTitle => _t('作品主色调', 'Color palette');
  static String get aiMetadataTitle => _t('AI 生成参数', 'AI generation metadata');
  static String get aiMetadataInspect => _t('查看生成参数', 'Inspect AI prompt');
  static String get aiMetadataEmpty =>
      _t('未在该原图中检测到 AI 生成参数', 'No AI generation metadata found');
  static String get aiPositivePrompt => _t('正向提示词', 'Positive prompt');
  static String get aiNegativePrompt => _t('负向提示词', 'Negative prompt');
  static String get aiCopyPrompt => _t('复制提示词', 'Copy prompt');

  // 高级黑名单规则与毛玻璃折叠模式
  static String get blacklistModeTitle => _t('命中处理方式', 'Blocked post display');
  static String get blacklistModeHide => _t('彻底隐藏', 'Hide');
  static String get blacklistModeBlur => _t('毛玻璃折叠', 'Blur & fold');
  static String get blacklistRuleSyntaxHint => _t(
      '支持组合（a + b）、通配符（guro*）与例外（a + -safe）',
      'Supports combos (a + b), wildcards (guro*), and exceptions (a + -safe)');
  static String get blacklistRuleComboBadge => _t('组合', 'Combo');
  static String get blacklistRuleWildcardBadge => _t('通配', 'Wildcard');
  static String get blacklistTapToReveal => _t('点击单次查看', 'Tap to peek');

  // 聚合搜索跨站去重折叠
  static String get aggregateDedupToggle => _t('合并跨站重复', 'Collapse duplicates');
  static String aggregateDedupSaved(int hidden) =>
      _t('已折叠 $hidden 条重复', '$hidden duplicate(s) collapsed');
  static String get aggregateMirrorsTitle => _t('跨站镜像来源', 'Cross-site mirrors');

  // Hydrus 与自定义 JSON 站点规则引擎
  static String get hydrusAccessKeyHint => _t(
      '在 Hydrus 客户端「服务 → 管理客户端 API」申请访问密钥，填入上方 API Key',
      'Create an access key in Hydrus Client (Services → Manage Client API) and paste it into API Key');
  static String get pushToHydrus => _t('推送到 Hydrus', 'Push to Hydrus');
  static String pushToHydrusOk(String name) =>
      _t('已推送到 $name', 'Sent to $name');
  static String get pushToHydrusFailed =>
      _t('推送到 Hydrus 失败，请检查地址与密钥', 'Failed to send to Hydrus');
  static String get customJsonSectionTitle =>
      _t('自定义 JSON 规则映射', 'Custom JSON rule mapping');
  static String get customJsonEditTest => _t('编辑并实时测试', 'Edit & live test');
  static String get customJsonImport => _t('导入规则 JSON', 'Import rule JSON');
  static String get customJsonExport => _t('导出规则 JSON', 'Export rule JSON');
  static String get customJsonSavedTemplates =>
      _t('已保存模板', 'Saved templates');
  static String get customJsonLiveTest => _t('实时测试请求', 'Run live test');
  static String customJsonTestPassed(int count) =>
      _t('测试成功：解析到 $count 条帖子', 'Test passed: parsed $count post(s)');
  static String get customJsonTestEmpty =>
      _t('请求成功，但未按当前字段映射解析出帖子', 'Request succeeded but parsed 0 posts');
  static String get customJsonInvalid =>
      _t('规则 JSON 格式无效', 'Invalid rule JSON');
  static String get customJsonSearchPath =>
      _t('搜索路径模板（支持 {tags}/{page}/{offset}/{limit}）',
          'Search path template ({tags}/{page}/{offset}/{limit})');
  static String get customJsonItemsPath =>
      _t('帖子数组路径（留空表示根数组）', 'Items array path (empty = root array)');
  static String get customJsonPagination => _t('分页模式', 'Pagination mode');
  static String get customJsonRawTab => _t('原始 JSON', 'Raw JSON');
  static String get customJsonVisualTab => _t('基础配置', 'Basic fields');

  // 应用内以图搜图工作台
  static String get reverseWorkbenchTitle =>
      _t('以图搜图工作台', 'Reverse image search');
  static String get reverseWorkbenchInApp =>
      _t('应用内以图搜图（SauceNAO / Trace.moe / IQDB）',
          'In-app search (SauceNAO / Trace.moe / IQDB)');
  static String get reversePickLocalPhoto => _t('选择本地图片', 'Pick local image');
  static String get reverseSauceNaoKeyTitle =>
      _t('SauceNAO API Key（可选）', 'SauceNAO API key (optional)');
  static String get reverseSauceNaoKeyHint => _t(
      '配置自己的密钥可大幅提升每日额度，仅加密保存在本机安全存储中',
      'Optional personal key for higher daily quota; stored encrypted on device only');
  static String get reverseNoMatches => _t('未找到相似作品', 'No similar matches found');
  static String get reversePickPrompt => _t(
      '选择一张本地图片，或在任意帖子菜单中选择「以图搜图」',
      'Pick a local photo or launch from any post menu');
  static String get reverseOpenInApp => _t('站内打开原帖', 'Open in BooruNova');
  static String get reverseOpenExternal => _t('浏览器打开', 'Open in browser');
  static String get reverseSafeModeHidden =>
      _t('安全模式已开启，该匹配项为非全年龄内容', 'Hidden by Safe Mode (non-safe match)');
  static String get reversePostNotFound =>
      _t('未能从目标站点拉取该帖子', 'Could not load post from target site');

  // 原生集成：壁纸裁剪、视频画中画
  static String get setAsWallpaper => _t('设为壁纸', 'Set as wallpaper');
  static String get wallpaperCropTitle => _t('裁剪并设为壁纸', 'Crop wallpaper');
  static String get wallpaperResetCrop => _t('重置缩放', 'Reset crop');
  static String get wallpaperTargetHome => _t('主屏幕', 'Home screen');
  static String get wallpaperTargetLock => _t('锁屏', 'Lock screen');
  static String get wallpaperTargetBoth => _t('同时设置', 'Both');
  static String get wallpaperDimLabel => _t('暗度蒙层', 'Dim scrim');
  static String get wallpaperApplyAction => _t('应用壁纸', 'Apply wallpaper');
  static String get wallpaperApplied => _t('壁纸已设置', 'Wallpaper applied');
  static String get wallpaperApplyFailed =>
      _t('设置壁纸失败，请检查设备权限', 'Failed to apply wallpaper');
  static String get videoPip => _t('画中画', 'Picture-in-Picture');

  // Sprint 3D：视觉去重、Cloudflare 状态与自愈、DoH 测速、缓存配额与收藏保护
  static String get favoritesFindDuplicates => _t('查找重复收藏', 'Find duplicates');
  static String get favoritesScanningDuplicates =>
      _t('正在扫描收藏夹 MD5 / 来源与本地缓存指纹…', 'Scanning favorites MD5, source & cached hashes…');
  static String get favoritesNoDuplicates =>
      _t('未发现重复收藏', 'No duplicate favorites found');
  static String favoritesKeepHighestRes(int removeCount) =>
      _t('保留最高清（移除 $removeCount）', 'Keep highest res (remove $removeCount)');
  static String get cloudflareChallengeBanner =>
      _t('当前站点触发了 Cloudflare 验证', 'Cloudflare verification required for this site');
  static String get cloudflareVerifyAction => _t('去验证', 'Verify');
  static String get cloudflareStatusValid => _t('CF 已验证', 'CF verified');
  static String get cloudflareStatusExpiring =>
      _t('CF 即将过期', 'CF expiring soon');
  static String get dohBenchmark => _t('测速选优', 'Benchmark presets');
  static String get dohBenchmarkRunning =>
      _t('正在并发测试所有 DoH 节点…', 'Benchmarking DoH presets…');
  static String get dohUseFastest => _t('选用最快节点', 'Use fastest');
  static String get dohBenchmarkFailed => _t('超时 / 不可达', 'Timeout / failed');
  static String get diskCacheQuotaTitle => _t('磁盘图片缓存上限', 'Disk image cache quota');
  static String get pinFavoriteThumbnailsTitle =>
      _t('保护已收藏作品缩略图', 'Pin favorite thumbnails');
  static String get pinFavoriteThumbnailsSub => _t(
      '自动按 LRU 清理磁盘缓存时优先跳过已收藏帖子的缩略图，离线浏览更完整',
      'Keep favorited post thumbnails during automatic LRU disk cache eviction');

  // Phase 4 Sprint 4A：评论流、远端互动同步、Ugoira 播放与作画帧工具
  static String get commentsTitle => _t('评论', 'Comments');
  static String get commentsLoad => _t('加载评论', 'Load comments');
  static String get commentsEmpty => _t('暂无评论', 'No comments yet');
  static String get remoteSyncFavoriteTitle =>
      _t('收藏同步至远端账号', 'Sync favorites to remote account');
  static String get remoteSyncFavoriteSub => _t(
      '仅对已配置账号凭据且支持的站点生效，失败不影响本地收藏',
      'Opt-in for authenticated sites; local favorites remain primary');
  static String get remoteVoteUp => _t('赞', 'Upvote');
  static String get remoteVoteDown => _t('踩', 'Downvote');
  static String get remoteVoteDone => _t('已同步评分', 'Vote submitted');
  static String get remoteSyncFailed =>
      _t('远端同步失败（本地收藏已保留）', 'Remote sync failed (local favorite kept)');
  static String get ugoiraLoading => _t('正在解压动图帧包…', 'Decoding Ugoira frames…');
  static String get ugoiraLoadFailed =>
      _t('动图帧包加载失败', 'Failed to load Ugoira frames');
  static String get videoAbLoop => _t('A-B 循环', 'A-B loop');
  static String get videoSaveFrame => _t('保存当前帧 PNG', 'Save frame PNG');
  static String get videoFrameSaved => _t('当前帧已保存到相册', 'Frame saved to gallery');
  static String get videoFrameSaveFailed =>
      _t('保存当前帧失败', 'Failed to save frame');
  static String get videoFrameHlsUnsupported =>
      _t('HLS 直播/分片流暂不支持直接抽帧导出', 'Frame export is not supported for HLS streams');

  // Phase 4 Sprint 4B：桌面画框小组件与快捷方式
  static String get homeWidgetTitle => _t('桌面画框小组件', 'Home screen gallery widget');
  static String get homeWidgetSub => _t(
      '仅使用本机已缓存的收藏图片展示，开启应用锁或无痕模式时自动隐藏',
      'Displays cached local favorites only; auto-hides while App Lock or Incognito is active');
  static String get homeWidgetSafeOnly => _t('仅安全档', 'Safe only');
  static String get homeWidgetAllFavs => _t('全部收藏', 'All favorites');
  static String get homeWidgetDisabled => _t('关闭', 'Off');
  static String get homeWidgetPinAction => _t('添加到手机桌面', 'Pin widget to home');
  static String get homeWidgetPinRequested =>
      _t('已请求桌面添加画框小组件', 'Requested launcher to pin gallery widget');
  static String get homeWidgetPinUnsupported =>
      _t('当前桌面不支持自动添加，请在桌面小组件列表中手动添加 BooruNova',
          'Launcher does not support pinning; add BooruNova manually from widgets');
  static String get incognitoEnabledToast =>
      _t('已开启无痕浏览模式', 'Incognito mode enabled');
  static String get incognitoDisabledToast =>
      _t('已退出无痕浏览模式', 'Incognito mode disabled');

  // Phase 4 Sprint 4C：分片历史检索、多镜像容灾与手动检查更新
  static String get historySearchHint =>
      _t('搜索历史标签、站点或链接…', 'Search history tags, site, or URL…');
  static String get historyNoMatches =>
      _t('未找到匹配的历史记录', 'No matching history');
  static String get historyNoMatchesHint =>
      _t('请尝试其他关键词或清除筛选条件', 'Try another keyword or clear filters');
  static String get historyRetentionTitle =>
      _t('历史保留条数上限', 'History retention cap');
  static String get serverMirrorsLabel =>
      _t('备用镜像地址（可选）', 'Backup mirror URLs (optional)');
  static String get serverMirrorsHint => 'https://mirror1.example.com\nhttps://mirror2.example.com';
  static String get serverMirrorsHelper => _t(
      '每行一个地址；主站超时或 5xx 时仅对只读 GET 自动故障转移',
      'One URL per line; read-only GET requests automatically fail over on timeout or 5xx');
  static String get checkForUpdates => _t('检查更新', 'Check for updates');
  static String get checkForUpdatesSub =>
      _t('手动查询 GitHub Releases 最新版本（不自动联网）', 'Manually check GitHub Releases (no background telemetry)');
  static String updateAvailableTitle(String tag) =>
      _t('发现新版本 $tag', 'New version $tag available');
  static String get updateAvailableSub =>
      _t('可前往 GitHub Releases 页面查看详情并下载安装包', 'Open GitHub Releases to view release notes and download');
  static String get openReleasePage => _t('前往发布页', 'Open release page');
  static String get updateUpToDate => _t('当前已是最新版本', 'You are already up to date');
  static String get updateCheckFailed =>
      _t('检查更新失败，请稍后重试', 'Failed to check for updates');

  // Phase 4 Sprint 4D：平板/桌面双栏分屏检查面板
  static String get masterDetailSplitTitle =>
      _t('宽屏双栏分屏预览', 'Wide-screen split inspector');
  static String get masterDetailSplitSub => _t(
      '在平板或桌面（宽度 >= 840dp）下右侧常驻预览与标签面板，点击帖子即时检视',
      'Show a side preview & tag inspector on tablets and desktops (>= 840dp)');
  static String get inspectorSelectHint =>
      _t('点击左侧作品在此处预览详情、标签与评论', 'Select a post to inspect preview, tags, and comments');

  // Phase 5 Sprint 5A：条漫/双页阅读模式、胶片条与差分对比工作台
  static String get actionHideUi => _t('隐藏/显示界面', 'Toggle UI');
  static String get readingModeSection => _t('阅读与漫画模式', 'Reading & comic modes');
  static String get readingModePager => _t('单页翻阅', 'Single page');
  static String get readingModeStrip => _t('纵向条漫', 'Webtoon strip');
  static String get readingModeMangaLtr => _t('双页对开 (左→右)', 'Manga spread (LTR)');
  static String get readingModeMangaRtl => _t('日漫对开 (右→左)', 'Manga spread (RTL)');
  static String get webtoonGapTitle => _t('条漫页间留白', 'Webtoon page gap');
  static String get webtoonGapSub => _t('开启后页面间留 8dp 间距，关闭为无缝长条', 'Add 8dp gap between pages; off for seamless strip');
  static String get mangaCoverSoloTitle => _t('双页模式封面独显', 'Solo first page in spread');
  static String get mangaCoverSoloSub => _t('第 1 页单独居中展示，避免正文跨页错位', 'Keep cover page solo so spreads align properly');
  static String get viewerFilmstripTitle => _t('底部缩略图胶片条', 'Bottom thumbnail filmstrip');
  static String get viewerFilmstripSub => _t('多图浏览时在底部展示快速跳转缩略图条', 'Show quick-scrubbing thumbnail bar in multi-post viewer');
  static String get poolReadNow => _t('阅读图集', 'Read pool');
  static String get compareVariantsTitle => _t('差分 / 镜像对比', 'Compare variants');
  static String get compareModeWipe => _t('拉幕对比', 'Split wipe');
  static String get compareModeSideBySide => _t('并排对比', 'Side by side');
  static String get compareSwapSides => _t('交换左右', 'Swap sides');
  static String get compareNeedTwoPosts => _t('至少需要两张作品才能对比', 'Need at least two posts to compare');
  static String get compareWithNext => _t('与下一张对比', 'Compare with next');

  // Phase 5 Sprint 5C：图库洞察、智能规则、标签词典管理与加密/校验备份 v4
  static String get libraryInsightsTitle => _t('图库洞察', 'Library insights');
  static String get insightsHighRes => _t('高清 (≥1920px)', 'High-res (≥1920px)');
  static String get insightsRatingBreakdown => _t('分级分布', 'Rating breakdown');
  static String get insightsByServer => _t('站点分布', 'By server');
  static String get insightsTopTags => _t('高频标签', 'Top tags');
  static String get insightsTopArtists => _t('高频画师', 'Top artists');
  static String get smartRuleCreateTitle => _t('新建智能规则', 'Create smart rule');
  static String get smartRuleEditTitle => _t('编辑智能规则', 'Edit smart rule');
  static String get smartRuleNameLabel => _t('规则名称', 'Rule name');
  static String get smartRuleIncludeTags =>
      _t('必须包含标签（空格分隔）', 'Include tags (space-separated)');
  static String get smartRuleExcludeTags =>
      _t('排除标签（空格分隔）', 'Exclude tags (space-separated)');
  static String get smartRuleMinScore => _t('最低评分（可选）', 'Minimum score (optional)');
  static String get smartRuleDownloadedOnly =>
      _t('仅限本地已下载作品', 'Downloaded posts only');
  static String get smartRuleCreateChip => _t('新建规则', 'Smart rule');
  static String get smartRuleDelete => _t('删除规则', 'Delete rule');
  static String get favoriteSortLabel => _t('排序方式', 'Sort by');
  static String get sortNewest => _t('最新收藏', 'Newest');
  static String get sortOldest => _t('最早收藏', 'Oldest');
  static String get sortScoreDesc => _t('评分最高', 'Highest score');
  static String get sortResolutionDesc => _t('分辨率最高', 'Highest resolution');
  static String get sortRandom => _t('随机漫游', 'Shuffle');
  static String get tagDictManageTitle => _t('浏览与编辑词条', 'Browse & edit dictionary');
  static String get tagDictManageSub =>
      _t('搜索内置与自定义词典，随时新增、修改或删除单条译名', 'Search built-in & custom entries, add or edit translations');
  static String get tagDictAddEntry => _t('新增词条', 'Add entry');
  static String get tagDictEditEntry => _t('编辑词条', 'Edit entry');
  static String get tagDictTagField => _t('英文标准标签', 'Standard English tag');
  static String get tagDictNoCustomEntries =>
      _t('暂无自定义词条，可搜索内置词典或点击右上角新增', 'No custom entries yet; search built-in tags or add one');
  static String get relatedFromLibrary => _t('来自你的图库', 'From your library');
  static String get backupEncryptTitle => _t('导出加密备份 (.bnbackup)', 'Export encrypted backup (.bnbackup)');
  static String get backupEncryptSub =>
      _t('使用口令派生密钥与认证加密保护，防篡改且不含站点凭据', 'Passphrase-protected Encrypt-then-MAC archive without site credentials');
  static String get backupEncryptPassphraseHint =>
      _t('请输入至少 6 位加密口令（请妥善保管，丢失无法找回）', 'Enter a passphrase (min 6 chars; cannot be recovered if lost)');
  static String get backupPassphraseTooShort =>
      _t('口令至少需要 6 个字符', 'Passphrase must be at least 6 characters');
  static String get backupDecryptTitle => _t('输入备份解密口令', 'Enter backup passphrase');
  static String get backupDecryptFailed =>
      _t('解密失败：口令错误或备份文件已被篡改', 'Decryption failed: wrong passphrase or tampered file');
  static String get backupIntegrityValid =>
      _t('SHA-256 完整性校验通过', 'SHA-256 integrity verified');
  static String get backupIntegrityFailed =>
      _t('备份完整性校验失败：文件可能已损坏或被篡改，已中止导入', 'Backup integrity check failed: file may be corrupted or tampered; import aborted');
  static String get backupSelectSections =>
      _t('选择要导入的数据段', 'Select sections to import');
  static String get backupSectionSmartRules => _t('智能规则', 'Smart rules');
  static String get backupSectionCustomTagDict => _t('自定义词典', 'Custom tag dictionary');

  // Phase 5 Sprint 5D：统一下载控制中心、队列续跑、本地校验、关注未读精选与镜像诊断
  static String get pendingQueueSection => _t('待续跑下载队列', 'Pending download queue');
  static String get resumeQueueAction => _t('续跑队列', 'Resume queue');
  static String get clearQueueAction => _t('清空队列', 'Clear queue');
  static String get verifyLocalFiles => _t('校验本地文件', 'Verify local files');
  static String verifyLocalFilesClean(int removed) => _t(
      '校验完成，已清理 $removed 条失效记录', 'Verified: pruned $removed missing record(s)');
  static String get verifyLocalFilesAllOk =>
      _t('校验完成，全部本地文件均完好', 'Verified: all local files intact');
  static String get cancelItemTooltip => _t('取消此项', 'Cancel item');
  static String get watchlistDigestTitle => _t('未读精选速览', 'Unread digest');
  static String get watchlistDigestEmpty =>
      _t('暂无已拉取的未读预览，请先刷新关注流', 'No unread previews yet; refresh your watchlist first');
  static String get mirrorDiagnosticsTitle => _t('镜像与网络诊断', 'Mirror & network diagnostics');
  static String get mirrorRunProbe => _t('测速诊断', 'Probe mirrors');
  static String get mirrorResetSticky => _t('恢复主站', 'Reset sticky');
  static String get mirrorPrimaryBadge => _t('主站', 'Primary');
  static String get mirrorActiveBadge => _t('当前生效', 'Active');
  static String get mirrorNoMirrorsConfigured =>
      _t('未配置备用镜像地址', 'No backup mirrors configured');
  static String get mirrorStickyCleared =>
      _t('已清除粘性镜像记忆，将优先尝试主站', 'Cleared sticky mirror; primary URL will be tried first');
  static String historyRemovedSelected(int count) =>
      _t('已移除 $count 条历史记录', 'Removed $count history item(s)');

  // Phase 6 Sprint 6C：远端收藏同步一致化、批量推送 Hydrus 与自定义 JSON 高级配置
  static String get pushBatchToHydrus =>
      _t('推送到 Hydrus', 'Push to Hydrus');
  static String pushBatchToHydrusResult(int ok, int total) =>
      _t('已推送 $ok/$total 项到 Hydrus', 'Pushed $ok/$total item(s) to Hydrus');
  static String get selectHydrusTarget =>
      _t('选择目标 Hydrus 实例', 'Select Hydrus instance');
  static String get customJsonAdvancedFields =>
      _t('高级字段与请求头', 'Advanced fields & headers');
  static String get customJsonCustomHeaders =>
      _t('自定义请求头（每行 Key: Value）', 'Custom headers (Key: Value per line)');
  static String get customJsonCustomHeadersHint =>
      'X-Custom-Header: value';

  // Phase 6 Sprint 6D：可确认清理失效下载记录
  static String get verifyLocalFilesConfirmTitle =>
      _t('清理失效下载记录', 'Prune missing records');
  static String verifyLocalFilesConfirmBody(int count) => _t(
      '扫描发现 $count 条记录对应的本地文件已不存在，是否从下载历史中移除这些记录？（完好文件不受影响）',
      'Found $count record(s) whose local files no longer exist. Remove them from download history? Intact files are untouched.');
  static String get verifyLocalFilesPruneAction => _t('清理记录', 'Prune');

  // v2.0 底层内核升级：libmpv 视频引擎 / 动图导出 / SQLite / 代理与 HTTP/3
  static String get videoEngineTitle => _t('视频播放内核', 'Video engine');
  static String get videoEngineSub => _t(
      'libmpv 支持 WebM / AV1 / MKV 硬解与无损截帧，兼容性远超系统播放器',
      'libmpv decodes WebM, AV1, and MKV with hardware acceleration and lossless screenshots');
  static String get videoEngineMpv => _t('libmpv（推荐）', 'libmpv (Recommended)');
  static String get videoEngineSystem => _t('系统播放器', 'System player');
  static String get ugoiraExportGif => _t('导出动图 GIF', 'Export animated GIF');
  static String get ugoiraGifSaved => _t('动图 GIF 已保存到相册', 'Animated GIF saved to gallery');
  static String get ugoiraGifFailed => _t('导出动图 GIF 失败', 'Failed to export animated GIF');
  static String get cronetTitle => _t('HTTP/2 & HTTP/3 (Cronet) 加速', 'HTTP/2 & HTTP/3 (Cronet)');
  static String get cronetSub => _t(
      '直连模式下启用 Chromium Cronet 多路复用与 QUIC，显著提升缩略图加载速度',
      'Enables Chromium Cronet multiplexing & QUIC in direct mode for faster loading');
  static String get proxySectionTitle => _t('自定义网络代理', 'Custom network proxy');
  static String get proxyDirect => _t('直连', 'Direct');
  static String get proxyHttp => _t('HTTP 代理', 'HTTP proxy');
  static String get proxySocks5 => _t('SOCKS5 代理', 'SOCKS5 proxy');
  static String get proxyHostLabel => _t('代理主机', 'Proxy host');
  static String get proxyPortLabel => _t('端口', 'Port');
  static String get proxySavedToast => _t('代理配置已生效', 'Proxy settings applied');

  // 外部图源包与 BN1$ 防吞评分享口令
  static String get sourcePackTitle =>
      _t('导入与分享图源包', 'Import & share source packs');
  static String get sourcePackInputLabel => _t(
      '粘贴口令、JSON、书签或含网址的任意文本',
      'Paste BN1\$ code, JSON, bookmarks, or text with URLs');
  static String get sourcePackInputHint => _t(
      '支持 BN1\$ 口令、Source Spec JSON、Boorusama/Flexbooru 备份、浏览器书签或整段网页文本自动提取协议',
      'Supports BN1\$ codes, Source Spec JSON, Boorusama/Flexbooru backups, browser bookmarks, or arbitrary text with gallery URLs');
  static String get sourcePackImportAction => _t('解析并预览导入', 'Parse & preview');
  static String get sourcePackPasteAndImport =>
      _t('粘贴剪贴板并解析', 'Paste clipboard & parse');
  static String get sourcePackImportFile => _t(
      '从文件导入（.json / .html / .zip / .txt）',
      'Import from file (.json / .html / .zip / .txt)');
  static String get sourcePackCopyWithGuide =>
      _t('复制口令（附导入指引）', 'Copy code with guide');
  static String get sourcePackGuideHeader => _t(
      '复制本段内容后打开 BooruNova「站点管理」即可一键导入：',
      'Copy this message and open BooruNova > Servers to import:');
  static String sourcePackPreviewTitle(int count) => _t(
      '确认导入站点（识别到 $count 个）',
      'Confirm sources to import ($count found)');
  static String get sourcePackSelectAll => _t('全选', 'Select all');
  static String get sourcePackDeselectAll => _t('取消全选', 'Deselect all');
  static String sourcePackSelectedImport(int count) =>
      _t('导入已选（$count）', 'Import selected ($count)');
  static String get sourcePackExportPickerTitle => _t(
      '选择要分享的站点（默认排除局域网/私有地址）',
      'Choose sources to share (private/LAN unchecked by default)');
  static String sourcePackProbingUrls(int count) => _t(
      '正在并发嗅探 $count 个候选域名协议...',
      'Probing $count candidate domain(s)...');
  static String get sourcePackOfflineGuessedBadge =>
      _t('路径预判（待连通验证）', 'Heuristic (unverified)');
  static String get sourcePackDapiKeyRequiredBadge =>
      _t('需配置 API Key', 'API key required');
  static String get dapiAuthRequiredBanner => _t(
      '已识别为 DAPI 协议站，但该站要求填写免费 API Key 与 User ID 才能访问接口',
      'DAPI board detected, but this site requires a free API Key & User ID');
  static String get dapiOpenKeyPage =>
      _t('打开该站账号设置页获取 Key', 'Open site account options for Key');
  static String reverseSearchAddSite(String host) =>
      _t('收入源库：$host', 'Add $host');
  static String reverseSearchSiteAdded(String host) =>
      _t('已将 $host 加入我的站点', 'Added $host to your servers');
  static String get reverseSearchSauceNaoKeyRequired => _t(
      'SauceNAO 已限制匿名调用 JSON 接口，请填写免费 API Key 或改用免 Key 的 IQDB',
      'SauceNAO blocks anonymous API calls. Add a free API key or switch to IQDB.');
  static String get onboardingImportPack => _t(
      '已有 BN1\$ 口令 / 书签 / 备份？一键导入',
      'Have a BN1\$ code, bookmarks, or backup? Import');
  static String get serverPasteQuickAction =>
      _t('粘贴口令 / 网址', 'Paste code / URL');
  static String get sourcePackExportSection =>
      _t('分享当前已配置图源（自动剥离账号与密钥）', 'Share configured sources (credentials stripped)');
  static String get sourcePackCopyShareCode =>
      _t('复制 BN1\$ 防吞评口令', 'Copy BN1\$ share code');
  static String get sourcePackCopyJson =>
      _t('复制 JSON 配置', 'Copy JSON config');
  static String get sourcePackShareCodeCopied => _t(
      '已复制 BN1\$ 图源分享口令（不含任何个人密钥）',
      'Copied BN1\$ source share code (credentials excluded)');
  static String get sourcePackJsonCopied =>
      _t('已复制图源 JSON 配置', 'Copied source JSON config');
  static String sourcePackImportResult(int added, int skipped, int capped) => _t(
      '成功导入 $added 个新图源（跳过重复 $skipped 个${capped > 0 ? '，超出当前档位上限跳过 $capped 个' : ''}）',
      'Imported $added source(s) ($skipped duplicate(s) skipped${capped > 0 ? ', $capped over tier limit' : ''})');
  static String get sourcePackInvalidInput =>
      _t('未识别到有效的图源口令、JSON 或订阅地址', 'No valid BN1\$ code, JSON, or subscription URL found');
  static String sourcePackClipboardDetected(int count) => _t(
      '检测到剪贴板包含 $count 个新图源配置，是否一键导入？',
      'Found $count new source(s) in clipboard. Import now?');
  static String get sourcePackImportNow => _t('立即导入', 'Import');
  static String get siteNetworkDohBadge => _t('DoH 可辅助', 'DoH assisted');
  static String get siteNetworkProxyBadge => _t('海外需自备代理', 'Proxy required in CN');

  // 单站点精细防封策略（Boorusama 风格增强）
  static String get serverUaStrategyTitle =>
      _t('请求身份伪装（User-Agent）', 'User-Agent strategy');
  static String get serverUaStrategySub => _t(
      '默认按引擎智能伪装移动端浏览器 UA，防止源站防火墙拦截客户端',
      'Automatically uses mobile browser UA on web/media sites to prevent WAF blocks');
  static String get serverUaSmart => _t('智能分流（推荐）', 'Smart auto (Recommended)');
  static String get serverUaBrowser => _t('移动端 Chrome', 'Mobile Chrome');
  static String get serverUaClient => _t('标准客户端标识', 'Client UA');
  static String get serverUaCustom => _t('自定义 UA', 'Custom UA');
  static String get serverUaCustomHint =>
      _t('输入自定义 User-Agent 字符串', 'Enter custom User-Agent');
  static String get serverWebViewCookieAction =>
      _t('网页登录 / 过盾提取通行 Cookie', 'Web login & Cloudflare cookie pass');
  static String get serverWebViewCookieSub => _t(
      '遇到 5 秒盾拦截或需登录查看隐藏内容时，在内置浏览器完成后自动保存通行证',
      'Pass Cloudflare challenge or sign in via built-in browser to capture session cookies');
  static String get serverSessionCookieSaved =>
      _t('已保存该站点的浏览器通行 Cookie', 'Saved browser session cookies for this site');
  static String get serverProxyOverrideTitle =>
      _t('单站点网络分流', 'Per-site proxy routing');
  static String get serverProxyFollowGlobal =>
      _t('跟随全局网络设置', 'Follow global proxy');
  static String get serverProxyForceDirect =>
      _t('强制直连（局域网 / 国内源）', 'Force direct (LAN / domestic)');
  static String get serverProxyCustom => _t('单站独立代理', 'Custom site proxy');
  static String get serverProxyCustomHint =>
      'socks5://127.0.0.1:10808';
  static String get serverPageLimitTitle => _t('单页加载条数', 'Posts per page');
  static String get serverPageLimitDefault => _t('引擎默认', 'Default');
  static String get serverImplicitTagsTitle =>
      _t('默认隐式附加过滤词', 'Default implicit tags');
  static String get serverImplicitTagsSub => _t(
      '每次在该站点搜索或浏览时自动附加（如 -ai_generated 或 score:>10）',
      'Automatically appended to queries on this site (e.g. -ai_generated)');
  static String get serverImplicitTagsHint => '-ai_generated';

  // 会员门禁、网络连通性边界说明与优雅降级
  static String get membershipCenterTitle =>
      _t('会员与激活管理', 'Membership & Activation');
  static String get membershipCenterSub => _t(
      '管理 Plus / Pro 权益状态、查看今日配额或输入订单号激活',
      'Manage Plus / Pro status, view daily quotas, or activate with order ID');
  static String get membershipTierFree => 'Free';
  static String get membershipTierPlus => 'Plus';
  static String get membershipTierPro => 'Pro';
  static String get networkBoundaryNoticeTitle =>
      _t('网络连通性与使用说明', 'Network Connectivity Notice');
  static String get networkBoundaryNoticeBody => _t(
      '内置 DoH 仅用于加密 DNS 解析，不改变底层网络连通性。Plus / Pro 仅解锁客户端本地效率功能与配额，不包含任何内容托管或网络代理服务。',
      'Built-in DoH only encrypts DNS lookups. Plus/Pro unlocks local app capabilities and quotas only, never media hosting or proxy services.');
  static String get networkPrecheckButton =>
      _t('付费前一键实测已配站点连通性', 'Test site connectivity before subscribing');
  static String networkPrecheckPass(int ok, int total) => _t(
      '连通性检测通过：$ok/$total 个已配站点可正常连接',
      'Connectivity check passed: $ok/$total configured site(s) reachable');
  static String networkPrecheckFail(int total) => _t(
      '注意：当前已配的 $total 个站点均无法连接！请先在免费版配通网络环境后再考虑订阅',
      'Warning: 0/$total configured sites reachable! Fix your network connection in Free mode before subscribing');
  static String get quotaReachedTitle => _t('今日当前档位额度已用满', 'Daily quota reached');
  static String get featureUpgradePromptTitle =>
      _t('解锁高阶效率与流媒体体验', 'Unlock Plus / Pro capabilities');
  static String get upgradeViewPlansAction =>
      _t('查看 Plus / Pro 权益对比', 'Compare Plus / Pro plans');
  static String get revealInFolder => _t('在文件夹中显示', 'Show in folder');
  static String get openDownloadFolder => _t('打开下载文件夹', 'Open download folder');
  static String get desktopGalleryTab => _t('画廊', 'Gallery');
  static String get desktopSidebarToggle => _t('折叠或展开侧边栏', 'Toggle sidebar');
  static String get desktopWorkspaceSection => _t('工作区', 'Workspace');
  static String get desktopDiscoverSection => _t('发现与工具', 'Discover');
  static String get desktopRefresh => _t('刷新', 'Refresh');

  /// 多语言分发：简中 / 繁中 / 英文 / 日语 / 韩语。
  static String _t(String zh, String en) => translateIntl(localeCode, zh, en);
}
