// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/settings/cloudflare_verification_dialog.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 站点级偏好与反封杀精细策略页（支持分级/画质/子目录/UA伪装/过盾Cookie/独立代理/单页条数/隐式词）。
class ServerPreferencesPage extends ConsumerStatefulWidget {
  const ServerPreferencesPage({super.key, required this.serverId});

  final String serverId;

  @override
  ConsumerState<ServerPreferencesPage> createState() =>
      _ServerPreferencesPageState();
}

class _ServerPreferencesPageState extends ConsumerState<ServerPreferencesPage> {
  late final TextEditingController _subdirController;
  late final TextEditingController _customUaController;
  late final TextEditingController _customProxyController;
  late final TextEditingController _implicitTagsController;
  late ServerPreferences _preferences;
  bool _subdirValid = true;

  @override
  void initState() {
    super.initState();
    final server = ref.read(userServerRepoProvider).getById(widget.serverId);
    _preferences = server?.preferences ?? const ServerPreferences();
    _subdirController =
        TextEditingController(text: _preferences.downloadSubdir);
    _customUaController =
        TextEditingController(text: _preferences.customUserAgent);
    _customProxyController =
        TextEditingController(text: _preferences.customProxyUrl);
    _implicitTagsController =
        TextEditingController(text: _preferences.implicitTags);
  }

  @override
  void dispose() {
    _subdirController.dispose();
    _customUaController.dispose();
    _customProxyController.dispose();
    _implicitTagsController.dispose();
    super.dispose();
  }

  Future<void> _update(ServerPreferences next) async {
    setState(() => _preferences = next);
    await ref
        .read(userServerRepoProvider)
        .savePreferences(widget.serverId, next);
    if (!mounted) return;
    ref.invalidate(userServerRepoProvider);

    final pageState = ref.read(booruPageStateProvider);
    if (pageState.serverId != widget.serverId) return;
    final notifier = ref.read(booruPageStateProvider.notifier);
    await notifier.search(
      notifier.currentQuery,
      rating: effectiveRatingForServer(
        settings: ref.read(settingsProvider),
        preferences: next,
      ),
      preferences: next,
    );
  }

  void _commitSubdir() {
    final raw = _subdirController.text;
    final sanitized = sanitizeSubdirName(raw);
    final valid = raw.trim().isEmpty || sanitized == raw.trim();
    setState(() => _subdirValid = valid);
    if (!valid) return;
    _update(_preferences.copyWith(downloadSubdir: sanitized));
  }

  Future<void> _openWebViewCookieHelper(BooruServer server) async {
    final uri = Uri.tryParse(server.baseUrl);
    if (uri == null) return;
    // 仅在用户显式配置了自定义 UA 时强制覆盖 WebView UA；其余场景交给验证窗使用
    // 平台原生浏览器 UA（Windows 上即真实 Edge WebView2 UA），避免与 Client Hints 冲突。
    final explicitCustomUa = _preferences.uaMode == 'custom' &&
            _preferences.customUserAgent.trim().isNotEmpty
        ? _preferences.customUserAgent.trim()
        : null;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CloudflareVerificationDialog(
        uri: uri,
        captureAllCookies: true,
        customUserAgent: explicitCustomUa,
      ),
    );
    if ((ok ?? false) && mounted) {
      CloudflareChallengeBus.notifyVerified(uri);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.serverSessionCookieSaved)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final server = ref.watch(userServerRepoProvider).getById(widget.serverId);
    if (server == null) {
      return Scaffold(
        appBar: AppBar(title: Text(T.serverPreferences)),
        body: EmptyState(
          icon: Icons.dns_outlined,
          title: T.noServerSelected,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(T.serverPreferences)),
      body: ListView(children: [
        ListTile(
          title: Text(server.name),
          subtitle: Text(server.baseUrl,
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const Divider(),
        SectionHeader(title: T.visibleRating),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(T.visibleRatingSub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, children: [
            _chip(T.ratingFollowGlobal, null, _preferences.visibleRating),
            _chip(T.safe, 's', _preferences.visibleRating),
            _chip(T.questionable, 'q', _preferences.visibleRating),
            _chip(T.explicit, 'e', _preferences.visibleRating),
          ]),
        ),
        const SizedBox(height: 8),
        SectionHeader(title: T.previewQuality),
        ListTile(
          subtitle: Text(T.previewQualitySub, style: theme.textTheme.bodySmall),
          trailing: _qualitySelector(
            value: _preferences.previewQuality,
            onChanged: (v) => _update(v == null
                ? _preferences.copyWith(clearPreviewQuality: true)
                : _preferences.copyWith(previewQuality: v)),
          ),
        ),
        SectionHeader(title: T.downloadQuality),
        ListTile(
          subtitle: Text(T.serverQualitySub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant)),
          trailing: _qualitySelector(
            value: _preferences.downloadQuality,
            onChanged: (v) => _update(v == null
                ? _preferences.copyWith(clearDownloadQuality: true)
                : _preferences.copyWith(downloadQuality: v)),
          ),
        ),
        SectionHeader(title: T.defaultSort),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(T.defaultSortSub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, children: [
            _sortChip(T.sortFollowSearch, null),
            _sortChip(T.sortScore, 'score'),
            _sortChip(T.sortDate, 'date'),
            _sortChip(T.sortRating, 'rating'),
          ]),
        ),
        const SizedBox(height: 8),
        SectionHeader(title: T.serverPageLimitTitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, children: [
            _pageLimitChip(T.serverPageLimitDefault, null),
            for (final v in ServerPreferences.pageLimitValues)
              _pageLimitChip('$v', v),
          ]),
        ),
        const SizedBox(height: 8),
        SectionHeader(title: T.serverImplicitTagsTitle),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(T.serverImplicitTagsSub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _implicitTagsController,
            decoration: InputDecoration(
              hintText: T.serverImplicitTagsHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onSubmitted: (v) => _update(_preferences.copyWith(implicitTags: v)),
            onEditingComplete: () => _update(
                _preferences.copyWith(implicitTags: _implicitTagsController.text)),
            onTapOutside: (_) => _update(
                _preferences.copyWith(implicitTags: _implicitTagsController.text)),
          ),
        ),
        const SizedBox(height: 8),
        const Divider(),
        SectionHeader(title: T.serverUaStrategyTitle),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(T.serverUaStrategySub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            _uaChip(T.serverUaSmart, null),
            _uaChip(T.serverUaBrowser, 'browser'),
            _uaChip(T.serverUaClient, 'app'),
            _uaChip(T.serverUaCustom, 'custom'),
          ]),
        ),
        if (_preferences.uaMode == 'custom')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _customUaController,
              decoration: InputDecoration(
                hintText: T.serverUaCustomHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (v) =>
                  _update(_preferences.copyWith(customUserAgent: v)),
              onTapOutside: (_) => _update(_preferences.copyWith(
                  customUserAgent: _customUaController.text)),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.cookie_outlined),
          title: Text(T.serverWebViewCookieAction),
          subtitle: Text(T.serverWebViewCookieSub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant)),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => _openWebViewCookieHelper(server),
        ),
        SectionHeader(title: T.serverProxyOverrideTitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            _proxyChip(T.serverProxyFollowGlobal, null),
            _proxyChip(T.serverProxyForceDirect, 'direct'),
            _proxyChip(T.serverProxyCustom, 'custom'),
          ]),
        ),
        if (_preferences.proxyOverride == 'custom')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _customProxyController,
              decoration: InputDecoration(
                hintText: T.serverProxyCustomHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (v) =>
                  _update(_preferences.copyWith(customProxyUrl: v)),
              onTapOutside: (_) => _update(_preferences.copyWith(
                  customProxyUrl: _customProxyController.text)),
            ),
          ),
        const SizedBox(height: 8),
        const Divider(),
        SectionHeader(title: T.downloadSubdir),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(T.downloadSubdirSub,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _subdirController,
            decoration: InputDecoration(
              hintText: T.downloadSubdirHint,
              errorText: _subdirValid ? null : T.invalidSubdir,
            ),
            onSubmitted: (_) => _commitSubdir(),
            onEditingComplete: _commitSubdir,
            onTapOutside: (_) => _commitSubdir(),
          ),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }

  Widget _sortChip(String label, String? value) {
    return ChoiceChip(
      label: Text(label),
      selected: _preferences.defaultSort == value,
      onSelected: (_) => _update(value == null
          ? _preferences.copyWith(clearDefaultSort: true)
          : _preferences.copyWith(defaultSort: value)),
    );
  }

  Widget _pageLimitChip(String label, int? value) {
    return ChoiceChip(
      label: Text(label),
      selected: _preferences.pageLimit == value,
      onSelected: (_) => _update(value == null
          ? _preferences.copyWith(clearPageLimit: true)
          : _preferences.copyWith(pageLimit: value)),
    );
  }

  Widget _uaChip(String label, String? value) {
    final active = _preferences.uaMode == value ||
        (value == null && _preferences.uaMode == 'smart');
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => _update(value == null
          ? _preferences.copyWith(clearUaMode: true)
          : _preferences.copyWith(uaMode: value)),
    );
  }

  Widget _proxyChip(String label, String? value) {
    return ChoiceChip(
      label: Text(label),
      selected: _preferences.proxyOverride == value,
      onSelected: (_) => _update(value == null
          ? _preferences.copyWith(clearProxyOverride: true)
          : _preferences.copyWith(proxyOverride: value)),
    );
  }

  Widget _qualitySelector({
    required String? value,
    required ValueChanged<String?> onChanged,
  }) {
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: 'global', label: Text(T.ratingFollowGlobal)),
        ButtonSegment(value: 'original', label: Text(T.qualityOriginal)),
        ButtonSegment(value: 'sample', label: Text(T.qualitySample)),
      ],
      selected: {value ?? 'global'},
      onSelectionChanged: (s) {
        final picked = s.first;
        onChanged(picked == 'global' ? null : picked);
      },
    );
  }

  Widget _chip(String label, String? value, String? current) {
    return ChoiceChip(
      label: Text(label),
      selected: current == value,
      onSelected: (_) => _update(value == null
          ? _preferences.copyWith(clearVisibleRating: true)
          : _preferences.copyWith(visibleRating: value)),
    );
  }
}
