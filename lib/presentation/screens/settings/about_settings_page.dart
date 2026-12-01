// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/network/release_update_service.dart';
import 'package:boorunova/foundation/util/diagnostic_log.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_version.dart';
import 'package:boorunova/presentation/widgets/common/brand_icon.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _repoUrl = 'https://github.com/qingzhuo-cn/boorunova';
const _issuesUrl = '$_repoUrl/issues';

class AboutSettingsPage extends ConsumerStatefulWidget {
  const AboutSettingsPage({super.key, this.updateService});

  final ReleaseUpdateService? updateService;

  @override
  ConsumerState<AboutSettingsPage> createState() => _AboutSettingsPageState();
}

class _AboutSettingsPageState extends ConsumerState<AboutSettingsPage> {
  bool _checkingUpdate = false;
  CancelToken? _updateCancelToken;

  @override
  void dispose() {
    _updateCancelToken?.cancel('about page disposed');
    super.dispose();
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// 导出本地诊断日志。
  ///
  /// 走系统分享面板：日志只在用户主动选择接收方时离开设备——
  /// 这样「数据不出设备」的承诺与「偶发崩溃可被定位」不再互相排斥。
  Future<void> _exportDiagnostics() async {
    final messenger = ScaffoldMessenger.of(context);
    if (DiagnosticLog.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(T.noDiagnostics)));
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${DiagnosticLog.exportFileName()}');
      await file.writeAsString(DiagnosticLog.export());
      await Share.shareXFiles([XFile(file.path)], subject: 'BooruNova diagnostics');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(T.friendlyError(e.toString()))));
    }
  }

  /// 手动按需检查 GitHub Releases 最新版本；只提供外部浏览器跳转，不引入自更新权限。
  Future<void> _checkForUpdates(String currentVersion) async {
    if (_checkingUpdate) return;
    final messenger = ScaffoldMessenger.of(context);
    final cancelToken = CancelToken();
    _updateCancelToken = cancelToken;
    setState(() => _checkingUpdate = true);
    try {
      final service = widget.updateService ?? const ReleaseUpdateService();
      final latest = await service.checkLatest(cancelToken: cancelToken);
      if (!mounted) return;
      if (latest == null) {
        messenger.showSnackBar(SnackBar(content: Text(T.updateCheckFailed)));
        return;
      }
      if (compareSemanticVersions(latest.version, currentVersion) > 0) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(T.updateAvailableTitle(latest.tagName)),
            content: SingleChildScrollView(
              child: Text(
                latest.body.isEmpty ? T.updateAvailableSub : latest.body,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(T.cancel),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _openUrl(latest.htmlUrl);
                },
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(T.openReleasePage),
              ),
            ],
          ),
        );
      } else {
        messenger.showSnackBar(SnackBar(content: Text(T.updateUpToDate)));
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || !mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(T.updateCheckFailed)));
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(T.updateCheckFailed)));
    } finally {
      if (identical(_updateCancelToken, cancelToken)) {
        _updateCancelToken = null;
      }
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final version = ref.watch(appVersionProvider);

    return Scaffold(
      appBar: AppBar(title: Text(T.about)),
      body: ListView(children: [
        const SizedBox(height: 24),
        Center(
          child: Column(children: [
            const SizedBox(
              width: 72,
              height: 72,
              child: FittedBox(child: BrandIcon()),
            ),
            const SizedBox(height: 12),
            Text(T.appTitle, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('${T.versionLabel} $version',
                style: TextStyle(color: colorScheme.onSurface.withOpacity(0.5))),
          ]),
        ),
        const SizedBox(height: 24),
        ListTile(
          leading: const Icon(Icons.system_update_outlined),
          title: Text(T.checkForUpdates),
          subtitle: Text(T.checkForUpdatesSub),
          trailing: _checkingUpdate
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _checkingUpdate ? null : () => _checkForUpdates(version),
        ),
        ListTile(
          leading: const Icon(Icons.code),
          title: Text(T.sourceCode),
          subtitle: const Text('github.com/qingzhuo-cn/boorunova'),
          onTap: () => _openUrl(_repoUrl),
        ),
        ListTile(
          leading: const Icon(Icons.bug_report_outlined),
          title: Text(T.reportIssue),
          subtitle: const Text('GitHub Issues'),
          onTap: () => _openUrl(_issuesUrl),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(T.exportDiagnostics),
          subtitle: Text(T.exportDiagnosticsSub),
          onTap: _exportDiagnostics,
        ),
        ListTile(
          leading: const Icon(Icons.gavel_outlined),
          title: Text(T.openSource),
          subtitle: const Text('GNU AGPL-3.0'),
          onTap: () => _openUrl('$_repoUrl/blob/main/LICENSE'),
        ),
      ]),
    );
  }
}
