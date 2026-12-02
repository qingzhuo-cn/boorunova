// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';

/// 统一的轻量配额与能力检查入口（不主动弹窗骚扰，仅在超限或主动点击高阶工具时温和引导）。
class EntitlementGate {
  EntitlementGate._();

  static EntitlementProviderSpi get _spi => EntitlementRegistry.instance;

  static bool get _active => _spi.enforceCommercialGates;

  /// 按当前档位约束批量并发线程数。
  static int effectiveBatchThreads(int requested) {
    if (!_active) return requested.clamp(1, 16);
    final cap = _spi.currentQuotas.maxBatchThreads;
    return requested.clamp(1, cap < 1 ? 1 : cap);
  }

  /// 单帖下载统一入口：自动区分无损原图与视频/动图额度。
  static Future<bool> checkSingleDownload(
    BuildContext context, {
    required bool isVideoOrGif,
  }) {
    if (isVideoOrGif) {
      return checkVideoOrGifDownload(context);
    }
    return checkSingleImageDownload(context);
  }

  /// 单张无损原图下载（Free 30/天 · Plus 250/天 · Pro 无限）。
  static Future<bool> checkSingleImageDownload(BuildContext context) async {
    if (!_active) return true;
    final decision = await _spi.checkAndConsume(
      QuotaAction.originalImageDownload,
    );
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle: '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 多选批量下载统一入口（支持区分纯图片批量与含视频批量）。
  static Future<bool> checkBatchDownload(
    BuildContext context, {
    required int itemCount,
    bool hasVideoOrGif = false,
  }) async {
    if (!_active) return true;
    if (hasVideoOrGif && !_spi.currentQuotas.allowBatchVideoDownload) {
      if (context.mounted) {
        await _spi.showUpgradeSheet(
          context,
          title: T.featureUpgradePromptTitle,
        );
      }
      return false;
    }
    return checkBatchImageDownload(context, itemCount: itemCount);
  }

  /// 多选批量图片下载（Plus 3线程 / 250张 · Pro 6线程 / 无限）。
  static Future<bool> checkBatchImageDownload(
    BuildContext context, {
    required int itemCount,
  }) async {
    if (!_active) return true;
    if (!_spi.currentQuotas.allowBatchImageDownload) {
      if (context.mounted) {
        await _spi.showUpgradeSheet(
          context,
          title: T.featureUpgradePromptTitle,
        );
      }
      return false;
    }
    final decision = await _spi.checkAndConsume(
      QuotaAction.originalImageDownload,
      count: itemCount,
    );
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle: '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 视频离线缓存或 Ugoira 转 GIF（Free 2/天 · Plus 20/天 · Pro 无限）。
  static Future<bool> checkVideoOrGifDownload(
    BuildContext context, {
    bool isBatch = false,
  }) async {
    if (!_active) return true;
    if (isBatch && !_spi.currentQuotas.allowBatchVideoDownload) {
      if (context.mounted) {
        await _spi.showUpgradeSheet(
          context,
          title: T.featureUpgradePromptTitle,
        );
      }
      return false;
    }
    final decision = await _spi.checkAndConsume(
      QuotaAction.videoOrGifDownload,
    );
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle: '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 流媒体协议源在线播放计数（Free 3部/天体验 · Plus & Pro 无限畅刷）。
  static Future<bool> checkStreamingSitePlay(BuildContext context) async {
    if (!_active) return true;
    final decision = await _spi.checkAndConsume(QuotaAction.streamingSitePlay);
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle: '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 新增本地收藏上限检查（仅在新增时检查；会员到期后历史收藏永久可浏览、搜索与导出）。
  static Future<bool> checkAddFavorite(
    BuildContext context, {
    required int currentCount,
  }) async {
    if (!_active) return true;
    final limit = _spi.currentQuotas.maxFavorites;
    if (limit == null || currentCount < limit) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.featureUpgradePromptTitle,
        subtitle: '$currentCount/$limit',
      );
    }
    return false;
  }

  /// 新增非预置自定义站点上限检查（出厂 8 个全年龄预设不计入上限）。
  static Future<bool> checkAddCustomSite(
    BuildContext context, {
    required bool isStreaming,
    required int currentCustomCount,
  }) async {
    if (!_active) return true;
    final limit = isStreaming
        ? _spi.currentQuotas.maxStreamingSites
        : _spi.currentQuotas.maxRegularSites;
    if (limit == null || currentCustomCount < limit) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.featureUpgradePromptTitle,
        subtitle: '$currentCustomCount/$limit',
      );
    }
    return false;
  }

  /// 跨站并发聚合检索（Pro 档能力）。
  static Future<bool> checkMultiSiteAggregate(BuildContext context) async {
    if (!_active) return true;
    if (_spi.currentQuotas.allowMultiSiteAggregate) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.featureUpgradePromptTitle,
      );
    }
    return false;
  }

  /// Custom JSON 万能规则与 Hydrus 局域网直推（Pro 档能力）。
  static Future<bool> checkCustomJsonOrHydrus(BuildContext context) async {
    if (!_active) return true;
    if (_spi.currentQuotas.allowCustomJsonAndHydrus) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.featureUpgradePromptTitle,
      );
    }
    return false;
  }

  /// 内置以图搜源检查（仅对消耗 API 配额的引擎扣减；IQDB / Trace.moe 等免费公用端免扣）。
  static Future<bool> checkReverseSearch(
    BuildContext context, {
    bool consumesQuota = true,
  }) async {
    if (!_active || !consumesQuota) return true;
    final decision = await _spi.checkAndConsume(QuotaAction.reverseImageSearch);
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle: '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }
}
