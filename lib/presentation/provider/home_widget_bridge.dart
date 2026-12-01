// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 桌面画框小组件的内容策略（默认仅安全档本地收藏，保护桌面隐私）。
enum WidgetFeedMode {
  safeFavoritesOnly('safe'),
  allFavorites('all'),
  disabled('disabled');

  const WidgetFeedMode(this.wireValue);
  final String wireValue;

  static WidgetFeedMode fromWire(String? raw) {
    return switch (raw) {
      'all' => WidgetFeedMode.allFavorites,
      'disabled' => WidgetFeedMode.disabled,
      _ => WidgetFeedMode.safeFavoritesOnly,
    };
  }
}

/// 同步到原生桌面小组件的单条作品元数据（仅引用本机已缓存文件，零后台网络请求）。
class WidgetPostEntry {
  const WidgetPostEntry({
    required this.postId,
    required this.serverId,
    required this.imagePath,
    required this.caption,
    required this.rating,
  });

  final String postId;
  final String serverId;
  final String imagePath;
  final String caption;
  final String rating;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'postId': postId,
        'serverId': serverId,
        'imagePath': imagePath,
        'caption': caption,
        'rating': rating,
      };
}

/// 纯函数：从本地收藏中按隐私模式与本地缓存状态筛选最多 [maxItems] 张画框条目。
List<WidgetPostEntry> selectWidgetEntries(
  List<BooruPost> favorites, {
  required WidgetFeedMode mode,
  required Map<String, String?> cachedFilesByPostKey,
  int maxItems = 12,
}) {
  if (mode == WidgetFeedMode.disabled || favorites.isEmpty || maxItems <= 0) {
    return const [];
  }
  final out = <WidgetPostEntry>[];
  for (final post in favorites) {
    if (out.length >= maxItems) break;
    final summary = PostSummary.fromBooruPost(post);
    if (isVideoPost(summary) || isUgoiraPost(summary)) continue;
    final rating = post.rating.trim().toLowerCase();
    if (mode == WidgetFeedMode.safeFavoritesOnly &&
        rating != 's' &&
        rating != 'g' &&
        rating != 'safe' &&
        rating != 'general') {
      continue;
    }
    final key = postKeyOf(summary);
    final cachedPath = cachedFilesByPostKey[key]?.trim() ?? '';
    if (cachedPath.isEmpty) continue;
    final caption = post.tagArtist.isNotEmpty
        ? post.tagArtist.first.replaceAll('_', ' ')
        : (post.tagCharacter.isNotEmpty
            ? post.tagCharacter.first.replaceAll('_', ' ')
            : '#${post.id}');
    out.add(WidgetPostEntry(
      postId: post.id,
      serverId: post.serverId,
      imagePath: cachedPath,
      caption: caption,
      rating: rating,
    ));
  }
  return out;
}

/// Android 桌面画框小组件桥接通道。
abstract class HomeWidgetPlatform {
  Future<bool> syncFeed(List<WidgetPostEntry> entries, {required bool locked});
  Future<bool> isPinSupported();
  Future<bool> requestPinWidget();
}

class AndroidHomeWidgetPlatform implements HomeWidgetPlatform {
  AndroidHomeWidgetPlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/home_widget');
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<bool> syncFeed(
    List<WidgetPostEntry> entries, {
    required bool locked,
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await channel.invokeMethod<bool>(
        'syncFeed',
        <String, dynamic>{
          'locked': locked,
          'entries': [for (final e in entries) e.toJson()],
        },
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isPinSupported() async {
    if (!_isAndroid) return false;
    try {
      return (await channel.invokeMethod<bool>('isPinSupported')) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPinWidget() async {
    if (!_isAndroid) return false;
    try {
      return (await channel.invokeMethod<bool>('requestPinWidget')) ?? false;
    } catch (_) {
      return false;
    }
  }
}

final homeWidgetPlatformProvider = Provider<HomeWidgetPlatform>((ref) {
  return AndroidHomeWidgetPlatform();
});

/// 动态桌面快捷方式条目。
class DynamicShortcutSpec {
  const DynamicShortcutSpec({
    required this.id,
    required this.shortLabel,
    required this.longLabel,
    required this.uri,
  });

  final String id;
  final String shortLabel;
  final String longLabel;
  final String uri;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'shortLabel': shortLabel,
        'longLabel': longLabel,
        'uri': uri,
      };
}

/// Android 动态快捷方式桥接通道。
abstract class AppShortcutsPlatform {
  Future<void> setDynamicShortcuts(List<DynamicShortcutSpec> items);
}

class AndroidAppShortcutsPlatform implements AppShortcutsPlatform {
  AndroidAppShortcutsPlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/shortcuts');
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<void> setDynamicShortcuts(List<DynamicShortcutSpec> items) async {
    if (!_isAndroid) return;
    try {
      await channel.invokeMethod<void>(
        'setDynamicShortcuts',
        <String, dynamic>{
          'items': [for (final s in items) s.toJson()],
        },
      );
    } catch (_) {}
  }
}

final appShortcutsPlatformProvider = Provider<AppShortcutsPlatform>((ref) {
  return AndroidAppShortcutsPlatform();
});

/// Android 13+ 系统「分应用语言」同步通道（`LocaleManager`）。
abstract class AppLocalePlatform {
  Future<void> syncSystemAppLocale(String languageCode);
  Future<String?> readSystemAppLocale();
}

class AndroidAppLocalePlatform implements AppLocalePlatform {
  AndroidAppLocalePlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/locale');
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  /// 把 BooruNova 语言码（`zh` / `zh_Hant` / `en` / `ja` / `ko` / `system`）转为 BCP-47 标签。
  static String toBcp47Tag(String code) => switch (code) {
        'zh' => 'zh-Hans',
        'zh_Hant' => 'zh-Hant',
        'en' => 'en',
        'ja' => 'ja',
        'ko' => 'ko',
        _ => '',
      };

  @override
  Future<void> syncSystemAppLocale(String languageCode) async {
    if (!_isAndroid) return;
    try {
      await channel.invokeMethod<void>(
        'setAppLocale',
        <String, dynamic>{'localeTag': toBcp47Tag(languageCode)},
      );
    } catch (_) {}
  }

  @override
  Future<String?> readSystemAppLocale() async {
    if (!_isAndroid) return null;
    try {
      return await channel.invokeMethod<String>('getAppLocale');
    } catch (_) {
      return null;
    }
  }
}

final appLocalePlatformProvider = Provider<AppLocalePlatform>((ref) {
  return AndroidAppLocalePlatform();
});
