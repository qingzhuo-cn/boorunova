// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LanguageSettingsPage extends ConsumerWidget {
  const LanguageSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(settingsProvider).language;
    final theme = Theme.of(context);
    final systemLocale = WidgetsBinding.instance.platformDispatcher.locale;
    final systemTag = systemLocale.toLanguageTag();
    final systemCode = systemLocale.languageCode;
    final resolved = resolveLanguage(kLanguageSystem, systemTag);
    final resolvedName = T.languageDisplayName(resolved);
    final supported = isSupportedSystemLanguage(systemCode);

    Widget tile(
      String code,
      IconData icon,
      String name,
      Widget subtitle,
    ) {
      final selected = code == kLanguageSystem
          ? language == kLanguageSystem
          : language == code;
      return ListTile(
        leading: Icon(icon,
            size: 20,
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant),
        title: Text(name),
        subtitle: subtitle,
        trailing: selected
            ? Icon(Icons.check, size: 20, color: theme.colorScheme.primary)
            : null,
        onTap: () {
          unawaited(ref.read(settingsProvider.notifier).setLanguage(code));
          unawaited(
            ref.read(appLocalePlatformProvider).syncSystemAppLocale(code),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(T.language)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          tile(
            'zh',
            Icons.language,
            T.langZhName,
            Text(language == 'zh' ? T.currentLanguage : 'Chinese (Simplified)'),
          ),
          tile(
            'zh_Hant',
            Icons.translate,
            T.langZhHantName,
            Text(language == 'zh_Hant'
                ? T.currentLanguage
                : 'Chinese (Traditional)'),
          ),
          tile(
            'en',
            Icons.abc,
            T.langEnName,
            Text(language == 'en' ? T.currentLanguage : 'English (US)'),
          ),
          tile(
            'ja',
            Icons.translate,
            T.langJaName,
            Text(language == 'ja' ? T.currentLanguage : 'Japanese'),
          ),
          tile(
            'ko',
            Icons.translate,
            T.langKoName,
            Text(language == 'ko' ? T.currentLanguage : 'Korean'),
          ),
          const Divider(height: 16, indent: 16, endIndent: 16),
          tile(
            kLanguageSystem,
            Icons.settings_suggest_outlined,
            T.langSystemName,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(T.langSystemSub),
                Text(
                  T.langSystemResolved(resolvedName),
                  style: const TextStyle(fontSize: 11),
                ),
                if (!supported)
                  Text(
                    T.langUnknownFallback(systemCode),
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
