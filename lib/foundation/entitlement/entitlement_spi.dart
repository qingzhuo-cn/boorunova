// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 订阅权益档位（公开仓仅声明抽象模型与默认社区底座，具体商业验签与特效由外部插件包注入）。
enum SubscriptionTier {
  free,
  plus,
  pro,
}

/// 每日动态计次动作类型。
enum QuotaAction {
  originalImageDownload,
  videoOrGifDownload,
  streamingSitePlay,
  reverseImageSearch,
}

/// 各档位能力与容量配额定义（null 代表不设上限）。
///
/// 重要原则（不绑架历史数据）：
/// `maxRegularSites` / `maxFavorites` / `maxCustomCollections` 等容量型上限**仅在新增时检查**；
/// 若会员到期回退为 `free`，用户已有的全部历史收藏、画集与站点永久保留可浏览、可搜索、可导出。
@immutable
class EntitlementQuotas {
  const EntitlementQuotas({
    required this.dailyOriginalImageDownloads,
    required this.dailyVideoAndGifDownloads,
    required this.dailyStreamingSitePlays,
    required this.dailyReverseSearches,
    required this.maxRegularSites,
    required this.maxStreamingSites,
    required this.maxFavorites,
    required this.maxCustomCollections,
    required this.maxBlacklistTags,
    required this.maxBatchThreads,
    required this.allowBatchImageDownload,
    required this.allowBatchVideoDownload,
    required this.allowMultiSiteAggregate,
    required this.allowDualPinVault,
    required this.allowCustomJsonAndHydrus,
    required this.allowStarlightAuraFx,
    required this.allowSupernovaHoloAndShaderFx,
    required this.maxDevices,
  });

  final int? dailyOriginalImageDownloads;
  final int? dailyVideoAndGifDownloads;
  final int? dailyStreamingSitePlays;
  final int? dailyReverseSearches;
  final int? maxRegularSites;
  final int? maxStreamingSites;
  final int? maxFavorites;
  final int? maxCustomCollections;
  final int? maxBlacklistTags;
  final int maxBatchThreads;
  final bool allowBatchImageDownload;
  final bool allowBatchVideoDownload;
  final bool allowMultiSiteAggregate;
  final bool allowDualPinVault;
  final bool allowCustomJsonAndHydrus;
  final bool allowStarlightAuraFx;
  final bool allowSupernovaHoloAndShaderFx;
  final int maxDevices;

  /// 🌱 Community Free（良心蓄水与口碑档：支持无损原图 30 张/天、2000 收藏、站内动图完整播、流媒体源日试看 3 部）。
  static const EntitlementQuotas communityFree = EntitlementQuotas(
    dailyOriginalImageDownloads: 30,
    dailyVideoAndGifDownloads: 2,
    dailyStreamingSitePlays: 3,
    dailyReverseSearches: 3,
    maxRegularSites: 6,
    maxStreamingSites: 1,
    maxFavorites: 2000,
    maxCustomCollections: 3,
    maxBlacklistTags: 30,
    maxBatchThreads: 1,
    allowBatchImageDownload: false,
    allowBatchVideoDownload: false,
    allowMultiSiteAggregate: false,
    allowDualPinVault: false,
    allowCustomJsonAndHydrus: false,
    allowStarlightAuraFx: false,
    allowSupernovaHoloAndShaderFx: false,
    maxDevices: 1,
  );

  /// ✨ Plus 星辉主力版（¥19.9/月 黄金甜点档：流媒体源无限在线高清看 + 20次/天视频缓存 + 250张/天原图批量下载）。
  static const EntitlementQuotas plusStarlight = EntitlementQuotas(
    dailyOriginalImageDownloads: 250,
    dailyVideoAndGifDownloads: 20,
    dailyStreamingSitePlays: null,
    dailyReverseSearches: 30,
    maxRegularSites: 20,
    maxStreamingSites: 20,
    maxFavorites: 20000,
    maxCustomCollections: null,
    maxBlacklistTags: null,
    maxBatchThreads: 3,
    allowBatchImageDownload: true,
    allowBatchVideoDownload: false,
    allowMultiSiteAggregate: false,
    allowDualPinVault: false,
    allowCustomJsonAndHydrus: false,
    allowStarlightAuraFx: true,
    allowSupernovaHoloAndShaderFx: false,
    maxDevices: 3,
  );

  /// 👑 Pro 超新星典藏版（¥29.9/月 旗舰无界档：全无限 + 视频批量 + 双密码平行隐藏保险箱 + 跨源聚合 + 3D全息钛金卡）。
  static const EntitlementQuotas proSupernova = EntitlementQuotas(
    dailyOriginalImageDownloads: null,
    dailyVideoAndGifDownloads: null,
    dailyStreamingSitePlays: null,
    dailyReverseSearches: null,
    maxRegularSites: null,
    maxStreamingSites: null,
    maxFavorites: null,
    maxCustomCollections: null,
    maxBlacklistTags: null,
    maxBatchThreads: 6,
    allowBatchImageDownload: true,
    allowBatchVideoDownload: true,
    allowMultiSiteAggregate: true,
    allowDualPinVault: true,
    allowCustomJsonAndHydrus: true,
    allowStarlightAuraFx: true,
    allowSupernovaHoloAndShaderFx: true,
    maxDevices: 5,
  );

  static EntitlementQuotas forTier(SubscriptionTier tier) => switch (tier) {
        SubscriptionTier.free => communityFree,
        SubscriptionTier.plus => plusStarlight,
        SubscriptionTier.pro => proSupernova,
      };

  int? limitForAction(QuotaAction action) => switch (action) {
        QuotaAction.originalImageDownload => dailyOriginalImageDownloads,
        QuotaAction.videoOrGifDownload => dailyVideoAndGifDownloads,
        QuotaAction.streamingSitePlay => dailyStreamingSitePlays,
        QuotaAction.reverseImageSearch => dailyReverseSearches,
      };
}

@immutable
class QuotaDecision {
  const QuotaDecision({
    required this.allowed,
    required this.usedToday,
    required this.dailyLimit,
    required this.tier,
  });

  final bool allowed;
  final int usedToday;
  final int? dailyLimit;
  final SubscriptionTier tier;

  int? get remaining =>
      dailyLimit == null ? null : (dailyLimit! - usedToday).clamp(0, dailyLimit!);
}

/// 开源底座与私有商业套件之间的唯一解耦接口（Service Provider Interface）。
abstract class EntitlementProviderSpi {
  SubscriptionTier get currentTier;

  Stream<SubscriptionTier> get tierChanges;

  /// 是否启用商业版配额/功能门禁。
  /// 公开开源社区构建默认 `false`（保持纯开源无障碍与全量单测畅通）；
  /// 官方商业发行包由 `boorunova_pro_kit` 覆写为 `true`。
  bool get enforceCommercialGates => false;

  EntitlementQuotas get currentQuotas => EntitlementQuotas.forTier(currentTier);

  DateTime? get leaseExpiresAt => null;

  String? get maskedLicenseKey => null;

  /// 检查并扣减一次或多次当日配额。
  Future<QuotaDecision> checkAndConsume(QuotaAction action, {int count = 1});

  /// 仅查询当日已用配额，不触发扣减。
  Future<QuotaDecision> peekQuota(QuotaAction action);

  /// 接收来自图站 CDN 响应头 `Date:` 的权威网络 UTC 时间（用于防改手机本地时间刷额度）。
  void observeAuthoritativeHttpDate(DateTime utcServerTime) {}

  /// 顶栏或设置页可选会员徽章（社区开源版返回 null）。
  Widget? buildMembershipBadge(BuildContext context) => null;

  /// 设置页会员与激活入口卡片（社区开源版返回 null）。
  Widget? buildMembershipSettingsTile(BuildContext context) => null;

  /// 看图详情页可选氛围光包裹器（Plus / Pro 注入特效；开源版原样透传 child）。
  Widget wrapArtworkAmbientAura(
    BuildContext context, {
    required Widget child,
    Color? dominantColor,
  }) =>
      child;

  /// 当触发额度上限或高阶功能时，展示温和半屏对比引导（开源版仅弹简短提示）。
  Future<void> showUpgradeSheet(
    BuildContext context, {
    String? title,
    String? subtitle,
  });
}

/// 公开仓库内置的纯净默认实现（不含任何闭源密钥、验签算法或商业服务端逻辑）。
class CommunityDefaultEntitlementSpi extends EntitlementProviderSpi {
  final StreamController<SubscriptionTier> _controller =
      StreamController<SubscriptionTier>.broadcast();

  /// 内存态当日简易计数（正式商业版 APK 会由 `boorunova_pro_kit` 替换为 Keystore HMAC 防篡改实现）。
  String _dayKey = _utcDayKey(DateTime.now().toUtc());
  DateTime _highWaterUtc = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  final Map<QuotaAction, int> _counts = <QuotaAction, int>{};

  static String _utcDayKey(DateTime utc) =>
      '${utc.year.toString().padLeft(4, '0')}-${utc.month.toString().padLeft(2, '0')}-${utc.day.toString().padLeft(2, '0')}';

  DateTime _effectiveUtcNow() {
    final localUtc = DateTime.now().toUtc();
    return localUtc.isBefore(_highWaterUtc) ? _highWaterUtc : localUtc;
  }

  void _rolloverIfNeeded() {
    final today = _utcDayKey(_effectiveUtcNow());
    if (today != _dayKey) {
      _dayKey = today;
      _counts.clear();
    }
  }

  @override
  SubscriptionTier get currentTier => SubscriptionTier.free;

  @override
  Stream<SubscriptionTier> get tierChanges => _controller.stream;

  @override
  void observeAuthoritativeHttpDate(DateTime utcServerTime) {
    final utc = utcServerTime.toUtc();
    if (utc.isAfter(_highWaterUtc)) {
      _highWaterUtc = utc;
      _rolloverIfNeeded();
    }
  }

  @override
  Future<QuotaDecision> peekQuota(QuotaAction action) async {
    _rolloverIfNeeded();
    final limit = currentQuotas.limitForAction(action);
    final used = _counts[action] ?? 0;
    return QuotaDecision(
      allowed: limit == null || used < limit,
      usedToday: used,
      dailyLimit: limit,
      tier: currentTier,
    );
  }

  @override
  Future<QuotaDecision> checkAndConsume(
    QuotaAction action, {
    int count = 1,
  }) async {
    _rolloverIfNeeded();
    final limit = currentQuotas.limitForAction(action);
    final used = _counts[action] ?? 0;
    if (limit != null && used + count > limit) {
      return QuotaDecision(
        allowed: false,
        usedToday: used,
        dailyLimit: limit,
        tier: currentTier,
      );
    }
    final next = used + count;
    _counts[action] = next;
    return QuotaDecision(
      allowed: true,
      usedToday: next,
      dailyLimit: limit,
      tier: currentTier,
    );
  }

  @override
  Future<void> showUpgradeSheet(
    BuildContext context, {
    String? title,
    String? subtitle,
  }) async {
    if (!context.mounted) return;
    final msg = subtitle ?? title ?? 'Community edition limit reached';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// 全局插件槽位注册中心：官方构建脚本在 `main()` 启动前调用 [install] 注入 `boorunova_pro_kit`。
class EntitlementRegistry {
  EntitlementRegistry._();

  static EntitlementProviderSpi _instance = CommunityDefaultEntitlementSpi();
  static final StreamController<SubscriptionTier> _globalChanges =
      StreamController<SubscriptionTier>.broadcast();
  static StreamSubscription<SubscriptionTier>? _sub;

  static EntitlementProviderSpi get instance => _instance;

  static Stream<SubscriptionTier> get changes => _globalChanges.stream;

  static void install(EntitlementProviderSpi provider) {
    _sub?.cancel();
    _instance = provider;
    _sub = provider.tierChanges.listen(_globalChanges.add);
    _globalChanges.add(provider.currentTier);
  }
}

final entitlementSpiProvider = Provider<EntitlementProviderSpi>((ref) {
  ref.watch(subscriptionTierStreamProvider);
  return EntitlementRegistry.instance;
});

final subscriptionTierStreamProvider = StreamProvider<SubscriptionTier>((ref) {
  return EntitlementRegistry.changes;
});

final subscriptionTierProvider = Provider<SubscriptionTier>((ref) {
  final asyncTier = ref.watch(subscriptionTierStreamProvider);
  return asyncTier.valueOrNull ?? EntitlementRegistry.instance.currentTier;
});

final entitlementQuotasProvider = Provider<EntitlementQuotas>((ref) {
  final tier = ref.watch(subscriptionTierProvider);
  return EntitlementQuotas.forTier(tier);
});
