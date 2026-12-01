// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/download_notifications.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart'
    show SectionHeader;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DownloadSettingsPage extends ConsumerStatefulWidget {
  const DownloadSettingsPage({super.key});
  @override
  ConsumerState<DownloadSettingsPage> createState() =>
      _DownloadSettingsPageState();
}

class _DownloadSettingsPageState extends ConsumerState<DownloadSettingsPage> {
  String _defaultPath = '';

  @override
  void initState() {
    super.initState();
    _loadPath();
  }

  Future<void> _loadPath() async {
    final dir = await defaultDownloadDir();
    if (mounted) setState(() => _defaultPath = dir.path);
  }

  Future<void> _pickPath() async {
    final result = await FilePicker.platform.getDirectoryPath();
    if (result == null) return;
    // 选中的目录必须先证明可写再保存：scoped storage 下公共目录
    // （如 /storage/emulated/0/Download）能选中却写不进去，保存后每次下载
    // 都在写盘时失败。这里直接拒绝，让用户当场换一个目录。
    if (!await isWritableDirectory(result)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.downloadDirNotWritable)),
      );
      return;
    }
    if (!mounted) return;
    await ref.read(settingsProvider.notifier).setDownloadPath(result);
  }

  Future<void> _editFilenameTemplate(String current) async {
    final controller = TextEditingController(text: current);
    const sampleCtx = DownloadTemplateContext(
      site: 'danbooru',
      postId: '123456',
      artist: 'mika_pikazo',
      character: 'hatsune_miku',
      copyright: 'vocaloid',
      rating: 's',
      score: 420,
    );
    try {
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) {
            final rendered = renderDownloadTemplate(
              controller.text,
              url: 'https://example.com/image.png',
              context: sampleCtx,
              postId: '123456',
              namespace: 'danbooru',
            );
            final preview = rendered.subdir.isEmpty
                ? rendered.fileName
                : '${rendered.subdir}/${rendered.fileName}';
            return AlertDialog(
              title: Text(T.downloadTemplateTitle),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in kDownloadFilenameTemplatePresets)
                          ChoiceChip(
                            label: Text(
                              preset.isEmpty
                                  ? T.downloadTemplateDefault
                                  : preset,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: controller.text.trim() == preset,
                            onSelected: (_) => setState(() {
                              controller.text = preset;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        labelText: T.downloadTemplateCustom,
                        hintText: '{site}/{artist}/{id}_{character}',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      T.downloadTemplateTokens,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      T.downloadTemplatePreview(preview),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(ctx).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(T.cancel),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop(controller.text.trim()),
                  child: Text(T.save),
                ),
              ],
            );
          },
        ),
      );
      if (result != null && mounted) {
        await ref
            .read(settingsProvider.notifier)
            .setDownloadFilenameTemplate(result);
      }
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(T.downloadSettingsTitle)),
      body: ListView(children: [
        SectionHeader(title: T.sectionQuality),
        // 预览与下载分开：常见组合是「预览用 sample 省流量、下载存原图」
        ListTile(
          title: Text(T.previewQuality),
          subtitle:
              Text(T.previewQualitySub, style: const TextStyle(fontSize: 11)),
          trailing: SegmentedButton<String>(
            segments: [
              ButtonSegment(
                  value: 'sample',
                  label: Text(T.qualitySample,
                      style: const TextStyle(fontSize: 12))),
              ButtonSegment(
                  value: 'original',
                  label: Text(T.qualityOriginal,
                      style: const TextStyle(fontSize: 12))),
            ],
            selected: {settings.previewQuality},
            onSelectionChanged: (v) =>
                ref.read(settingsProvider.notifier).setPreviewQuality(v.first),
          ),
        ),
        ListTile(
          title: Text(T.downloadQuality),
          trailing: SegmentedButton<String>(
            segments: [
              ButtonSegment(
                  value: 'sample',
                  label: Text(T.qualitySample,
                      style: const TextStyle(fontSize: 12))),
              ButtonSegment(
                  value: 'original',
                  label: Text(T.qualityOriginal,
                      style: const TextStyle(fontSize: 12))),
            ],
            selected: {settings.downloadQuality},
            onSelectionChanged: (v) =>
                ref.read(settingsProvider.notifier).setDownloadQuality(v.first),
          ),
        ),
        // 并发数：1 = 串行最省流量/最稳，6 = 最快但更吃带宽与相册写入
        ListTile(
          title: Text(T.downloadConcurrency),
          subtitle: Text(
            T.downloadConcurrencyValue(settings.downloadConcurrency),
            style: const TextStyle(fontSize: 11),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Slider(
            value: settings.downloadConcurrency.toDouble(),
            min: minDownloadConcurrency.toDouble(),
            max: maxDownloadConcurrency.toDouble(),
            divisions: maxDownloadConcurrency - minDownloadConcurrency,
            label: '${settings.downloadConcurrency}',
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setDownloadConcurrency(v.round()),
          ),
        ),
        SectionHeader(title: T.sectionPath),
        ListTile(
          title: Text(T.downloadPath),
          subtitle: Text(
            settings.downloadPath.isNotEmpty
                ? settings.downloadPath
                : '${T.defaultPathPrefix}$_defaultPath',
            style: const TextStyle(fontSize: 11),
          ),
          trailing: const Icon(Icons.folder_open),
          onTap: _pickPath,
        ),
        if (settings.downloadPath.isNotEmpty)
          ListTile(
            title: Text(T.resetDefaultPath),
            trailing: const Icon(Icons.restore),
            onTap: () =>
                ref.read(settingsProvider.notifier).setDownloadPath(''),
          ),
        ListTile(
          title: Text(T.downloadTemplateTitle),
          subtitle: Text(
            settings.downloadFilenameTemplate.isNotEmpty
                ? settings.downloadFilenameTemplate
                : T.downloadTemplateSub,
            style: const TextStyle(fontSize: 11),
          ),
          trailing: const Icon(Icons.tune_outlined),
          onTap: () => _editFilenameTemplate(settings.downloadFilenameTemplate),
        ),
        ListTile(
          title: Text(T.downloadSidecarTitle),
          subtitle: Text(
            T.downloadSidecarSub,
            style: const TextStyle(fontSize: 11),
          ),
          trailing: SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'none',
                label: Text(
                  T.downloadSidecarNone,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              const ButtonSegment(
                value: 'txt',
                label: Text('.txt', style: TextStyle(fontSize: 11)),
              ),
              const ButtonSegment(
                value: 'json',
                label: Text('.json', style: TextStyle(fontSize: 11)),
              ),
            ],
            selected: {settings.downloadTagSidecar},
            onSelectionChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setDownloadTagSidecar(v.first),
          ),
        ),
        SectionHeader(title: T.sectionNotifications),
        SwitchListTile(
          title: Text(T.wifiOnlyDownloads),
          subtitle: Text(
            T.wifiOnlyDownloadsSub,
            style: const TextStyle(fontSize: 11),
          ),
          value: settings.wifiOnlyDownloads,
          onChanged: (enabled) =>
              ref.read(settingsProvider.notifier).setWifiOnlyDownloads(enabled),
        ),
        SwitchListTile(
          title: Text(T.downloadNotifications),
          subtitle: Text(
            T.downloadNotificationsSub,
            style: const TextStyle(fontSize: 11),
          ),
          value: settings.downloadNotifications,
          onChanged: (enabled) async {
            if (enabled) {
              // 只有用户主动开启时才申请系统权限，默认永远不弹权限框。
              final granted = await ref
                  .read(downloadNotificationBackendProvider)
                  .ensureReady(requestPermission: true);
              if (!granted) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(T.notificationPermissionDenied)),
                );
                return;
              }
            }
            await ref
                .read(settingsProvider.notifier)
                .setDownloadNotifications(enabled);
          },
        ),
        SwitchListTile(
          title: Text(T.downloadForegroundService),
          subtitle: Text(
            T.downloadForegroundServiceSub,
            style: const TextStyle(fontSize: 11),
          ),
          value: settings.downloadForegroundService,
          onChanged: (enabled) => ref
              .read(settingsProvider.notifier)
              .setDownloadForegroundService(enabled),
        ),
      ]),
    );
  }
}
