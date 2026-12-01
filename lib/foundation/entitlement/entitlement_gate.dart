// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';

/// 统一的轻量配额与能力检查入口（不主动弹窗骚扰，仅在超限或主动点击高阶工具时温和引导）。
class EntitlementGate {
  EntitlementGate._();

  static EntitlementProviderSpi get _spi => EntitlementRegistry.instance;

  /// 单张无损原图下载（Free 30/天 · Plus 250/天 · Pro 无限）。
  static Future<bool> checkSingleImageDownload(BuildContext context) async {
    final decision = await _spi.checkAndConsume(
      QuotaAction.originalImageDownload,
    );
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle:
            '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 多选批量图片下载（Plus 3线程 / 250张 · Pro 6线程 / 无限）。
  static Future<bool> checkBatchImageDownload(
    BuildContext context, {
    required int itemCount,
  }) async {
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
        subtitle:
            '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 视频离线缓存或 Ugoira 转 GIF（Free 2/天 · Plus 20/天 · Pro 无限）。
  static Future<bool> checkVideoOrGifDownload(
    BuildContext context, {
    bool isBatch = false,
  }) async {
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
        subtitle:
            '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 流媒体协议源在线播放计数（Free 3部/天体验 · Plus & Pro 无限畅刷）。
  static Future<bool> checkStreamingSitePlay(BuildContext context) async {
    final decision = await _spi.checkAndConsume(QuotaAction.streamingSitePlay);
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle:
            '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }

  /// 新增本地收藏上限检查（仅在新增时检查；会员到期后历史收藏永久可浏览、搜索与导出）。
  static Future<bool> checkAddFavorite(
    BuildContext context, {
    required int currentCount,
  }) async {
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

  /// 内置以图搜源检查（Free 3/天 · Plus 30/天 · Pro 无限）。
  static Future<bool> checkReverseSearch(BuildContext context) async {
    final decision = await _spi.checkAndConsume(QuotaAction.reverseImageSearch);
    if (decision.allowed) return true;
    if (context.mounted) {
      await _spi.showUpgradeSheet(
        context,
        title: T.quotaReachedTitle,
        subtitle:
            '${decision.usedToday}/${decision.dailyLimit ?? 0}',
      );
    }
    return false;
  }
}
