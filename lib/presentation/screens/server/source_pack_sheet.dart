// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showSourcePackSheet(
  BuildContext context,
  List<BooruServer> currentServers, {
  String? initialRawInput,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SourcePackSheet(
      currentServers: currentServers,
      initialRawInput: initialRawInput,
    ),
  );
}

class SourcePackSheet extends ConsumerStatefulWidget {
  const SourcePackSheet({
    super.key,
    required this.currentServers,
    this.initialRawInput,
  });

  final List<BooruServer> currentServers;
  final String? initialRawInput;

  @override
  ConsumerState<SourcePackSheet> createState() => _SourcePackSheetState();
}

class _SourcePackSheetState extends ConsumerState<SourcePackSheet> {
  final TextEditingController _inputController = TextEditingController();
  bool _busy = false;
  String? _statusText;
  String? _errorText;

  List<SourcePackEntry> _previewEntries = const <SourcePackEntry>[];
  final Set<int> _selectedPreviewIndices = <int>{};
  late final Set<String> _selectedExportIds;

  @override
  void initState() {
    super.initState();
    _selectedExportIds = widget.currentServers
        .where(
          (s) =>
              !SourcePackCodec.isPrivateOrLanUrl(s.baseUrl) &&
              s.type != BooruType.hydrus,
        )
        .map((s) => s.id)
        .toSet();

    final initial = widget.initialRawInput?.trim();
    if (initial != null && initial.isNotEmpty) {
      _inputController.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _parseRaw(initial);
      });
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  List<BooruServer> get _exportServers => widget.currentServers
      .where((s) => _selectedExportIds.contains(s.id))
      .toList(growable: false);

  void _setPreviewEntries(List<SourcePackEntry> entries) {
    setState(() {
      _previewEntries = entries;
      _selectedPreviewIndices
        ..clear()
        ..addAll(List<int>.generate(entries.length, (i) => i));
      _errorText = entries.isEmpty ? T.sourcePackInvalidInput : null;
    });
  }

  Future<void> _parseRaw(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _errorText = T.sourcePackInvalidInput;
        _previewEntries = const <SourcePackEntry>[];
      });
      return;
    }

    setState(() {
      _busy = true;
      _errorText = null;
      _statusText = null;
      _previewEntries = const <SourcePackEntry>[];
    });

    try {
      // 1. 尝试直接解析结构化包（BN1$/BN0$ 口令、Source Spec v1 JSON、Boorusama/Flexbooru JSON）
      try {
        final pack = SourcePackCodec.decode(trimmed);
        if (!mounted) return;
        _setPreviewEntries(pack.entries);
        return;
      } catch (_) {}

      // 2. 单行远程 URL：先尝试按远程 JSON 订阅拉取，失败或非 JSON 则回退为单站嗅探
      final remoteUri = SourcePackCodec.tryParseRemoteSubscriptionUrl(trimmed);
      if (remoteUri != null) {
        final dio = DioFactory.createProbe();
        try {
          final resp = await dio.getUri<String>(
            remoteUri,
            options: Options(responseType: ResponseType.plain),
          );
          final body = resp.data ?? '';
          try {
            final pack = SourcePackCodec.decode(body);
            if (!mounted) return;
            _setPreviewEntries(pack.entries);
            return;
          } catch (_) {
            // 非 JSON 图源包（例如用户直接贴了一个画廊根地址）：交给下一步协议嗅探
          }
        } catch (_) {
          // 拉取失败同样回退给候选 URL 嗅探与路径骨架预判
        } finally {
          dio.close(force: true);
        }
      }

      // 3. 万能文本 / 浏览器书签 HTML 候选提取 + 并发协议嗅探 + 离线路径骨架保底
      await _probeCandidatesFromText(trimmed);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorText = T.sourcePackInvalidInput);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = null;
        });
      }
    }
  }

  Future<void> _parseBytes(Uint8List bytes) async {
    setState(() {
      _busy = true;
      _errorText = null;
      _statusText = null;
      _previewEntries = const <SourcePackEntry>[];
    });

    try {
      final pack = SourcePackCodec.tryDecodeBytes(bytes);
      if (pack != null && pack.entries.isNotEmpty) {
        if (!mounted) return;
        _setPreviewEntries(pack.entries);
        return;
      }
      final text = SourcePackCodec.extractTextFromBytes(bytes);
      if (text.trim().isEmpty) {
        if (!mounted) return;
        setState(() => _errorText = T.sourcePackInvalidInput);
        return;
      }
      await _probeCandidatesFromText(text);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorText = T.sourcePackInvalidInput);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = null;
        });
      }
    }
  }

  Future<void> _probeCandidatesFromText(String text) async {
    final candidates = SourcePackCodec.extractCandidateUrls(text);
    if (candidates.isEmpty) {
      if (!mounted) return;
      setState(() => _errorText = T.sourcePackInvalidInput);
      return;
    }

    if (mounted) {
      setState(() => _statusText = T.sourcePackProbingUrls(candidates.length));
    }

    final registry = ref.read(booruRegistryProvider);
    final results = List<SourcePackEntry?>.filled(candidates.length, null);
    const maxConcurrency = 6;

    for (var start = 0; start < candidates.length; start += maxConcurrency) {
      final end = (start + maxConcurrency) > candidates.length
          ? candidates.length
          : start + maxConcurrency;
      await Future.wait<void>([
        for (var i = start; i < end; i++)
          () async {
            final c = candidates[i];
            SiteProbeOutcome? outcome;
            try {
              outcome = await registry.probeDetailed(c.rootBaseUrl);
            } catch (_) {}
            if (outcome != null) {
              results[i] = SourcePackEntry(
                name: c.displayName,
                baseUrl: outcome.normalizedBaseUrl,
                type: outcome.type,
                requiresApiKey: outcome.requiresApiKey,
              );
            } else if (c.heuristicType != null) {
              results[i] = SourcePackEntry(
                name: c.displayName,
                baseUrl: c.rootBaseUrl,
                type: c.heuristicType!,
                isHeuristic: true,
              );
            }
          }(),
      ]);
    }

    final entries = <SourcePackEntry>[];
    final seen = <String>{};
    for (final e in results) {
      if (e == null) continue;
      if (seen.add(e.baseUrl.toLowerCase())) {
        entries.add(e);
      }
    }
    if (!mounted) return;
    _setPreviewEntries(entries);
  }

  Future<void> _confirmImportSelected() async {
    final chosen = <SourcePackEntry>[
      for (var i = 0; i < _previewEntries.length; i++)
        if (_selectedPreviewIndices.contains(i)) _previewEntries[i],
    ];
    if (chosen.isEmpty) return;

    setState(() => _busy = true);
    try {
      final enforce = EntitlementRegistry.instance.enforceCommercialGates;
      final quotas = ref.read(entitlementQuotasProvider);
      final result = await ref.read(userServerRepoProvider).importSourcePack(
            SourcePack(entries: chosen),
            maxRegularServers: enforce ? quotas.maxRegularSites : null,
            maxStreamingServers: enforce ? quotas.maxStreamingSites : null,
          );
      ref.invalidate(userServerRepoProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            T.sourcePackImportResult(
              result.addedCount,
              result.skippedCount,
              result.quotaCappedCount,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteClipboardAndParse() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text ?? '';
    _inputController.text = text;
    await _parseRaw(text);
  }

  Future<void> _pickFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json', 'txt', 'html', 'htm', 'zip'],
    );
    final path = picked?.files.singleOrNull?.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    if (!mounted) return;
    await _parseBytes(bytes);
  }

  void _copyShareCode() {
    final selected = _exportServers;
    if (selected.isEmpty) return;
    final code = SourcePackCodec.encodeShareCode(selected);
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.sourcePackShareCodeCopied)),
    );
  }

  void _copyShareCodeWithGuide() {
    final selected = _exportServers;
    if (selected.isEmpty) return;
    final message = SourcePackCodec.encodeShareMessageWithGuide(
      selected,
      guideHeader: T.sourcePackGuideHeader,
    );
    Clipboard.setData(ClipboardData(text: message));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.sourcePackShareCodeCopied)),
    );
  }

  void _copyJson() {
    final selected = _exportServers;
    if (selected.isEmpty) return;
    final json = SourcePackCodec.encodeJson(selected);
    Clipboard.setData(ClipboardData(text: json));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.sourcePackJsonCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final allPreviewSelected = _previewEntries.isNotEmpty &&
        _selectedPreviewIndices.length == _previewEntries.length;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hub_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    T.sourcePackTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _inputController,
              minLines: 3,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: T.sourcePackInputLabel,
                hintText: T.sourcePackInputHint,
                hintMaxLines: 3,
                border: const OutlineInputBorder(),
                errorText: _errorText,
              ),
            ),
            if (_statusText != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusText!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      _busy ? null : () => _parseRaw(_inputController.text),
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search_outlined, size: 18),
                  label: Text(T.sourcePackImportAction),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pasteClipboardAndParse,
                  icon: const Icon(Icons.content_paste_go_outlined, size: 18),
                  label: Text(T.sourcePackPasteAndImport),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: Text(T.sourcePackImportFile),
                ),
              ],
            ),
            if (_previewEntries.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      T.sourcePackPreviewTitle(_previewEntries.length),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (allPreviewSelected) {
                          _selectedPreviewIndices.clear();
                        } else {
                          _selectedPreviewIndices
                            ..clear()
                            ..addAll(
                              List<int>.generate(
                                _previewEntries.length,
                                (i) => i,
                              ),
                            );
                        }
                      });
                    },
                    child: Text(
                      allPreviewSelected
                          ? T.sourcePackDeselectAll
                          : T.sourcePackSelectAll,
                    ),
                  ),
                ],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _previewEntries.length,
                  itemBuilder: (context, index) {
                    final entry = _previewEntries[index];
                    final checked = _selectedPreviewIndices.contains(index);
                    final badges = <String>[
                      entry.type.value,
                      if (entry.requiresApiKey)
                        T.sourcePackDapiKeyRequiredBadge,
                      if (entry.isHeuristic) T.sourcePackOfflineGuessedBadge,
                    ];
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: checked,
                      onChanged: (v) {
                        setState(() {
                          if (v ?? false) {
                            _selectedPreviewIndices.add(index);
                          } else {
                            _selectedPreviewIndices.remove(index);
                          }
                        });
                      },
                      title: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${entry.baseUrl} · ${badges.join(' · ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_busy || _selectedPreviewIndices.isEmpty)
                      ? null
                      : _confirmImportSelected,
                  icon: const Icon(Icons.download_done_outlined, size: 18),
                  label: Text(
                    T.sourcePackSelectedImport(_selectedPreviewIndices.length),
                  ),
                ),
              ),
            ],
            if (widget.currentServers.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              Text(
                T.sourcePackExportSection,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                T.sourcePackExportPickerTitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in widget.currentServers)
                    FilterChip(
                      label: Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: _selectedExportIds.contains(s.id),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedExportIds.add(s.id);
                          } else {
                            _selectedExportIds.remove(s.id);
                          }
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed:
                        _selectedExportIds.isEmpty ? null : _copyShareCode,
                    icon: const Icon(Icons.qr_code_2_outlined, size: 18),
                    label: Text(T.sourcePackCopyShareCode),
                  ),
                  OutlinedButton.icon(
                    onPressed: _selectedExportIds.isEmpty
                        ? null
                        : _copyShareCodeWithGuide,
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: Text(T.sourcePackCopyWithGuide),
                  ),
                  OutlinedButton.icon(
                    onPressed: _selectedExportIds.isEmpty ? null : _copyJson,
                    icon: const Icon(Icons.data_object_outlined, size: 18),
                    label: Text(T.sourcePackCopyJson),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
