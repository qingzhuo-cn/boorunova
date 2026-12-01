// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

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
  List<BooruServer> currentServers,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SourcePackSheet(currentServers: currentServers),
  );
}

class SourcePackSheet extends ConsumerStatefulWidget {
  const SourcePackSheet({
    super.key,
    required this.currentServers,
  });

  final List<BooruServer> currentServers;

  @override
  ConsumerState<SourcePackSheet> createState() => _SourcePackSheetState();
}

class _SourcePackSheetState extends ConsumerState<SourcePackSheet> {
  final TextEditingController _inputController = TextEditingController();
  bool _busy = false;
  String? _errorText;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _importRaw(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = T.sourcePackInvalidInput);
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });

    try {
      String payload = trimmed;
      final remoteUri = SourcePackCodec.tryParseRemoteSubscriptionUrl(trimmed);
      if (remoteUri != null) {
        final dio = DioFactory.createProbe();
        try {
          final resp = await dio.getUri<String>(
            remoteUri,
            options: Options(responseType: ResponseType.plain),
          );
          payload = resp.data ?? '';
        } finally {
          dio.close(force: true);
        }
      }

      final pack = SourcePackCodec.decode(payload);
      final quotas = ref.read(entitlementQuotasProvider);
      final result = await ref.read(userServerRepoProvider).importSourcePack(
            pack,
            maxRegularServers: quotas.maxRegularSites,
            maxStreamingServers: quotas.maxStreamingSites,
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
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorText = T.sourcePackInvalidInput);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteClipboardAndImport() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text ?? '';
    _inputController.text = text;
    await _importRaw(text);
  }

  Future<void> _pickJsonFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json', 'txt'],
    );
    final path = picked?.files.singleOrNull?.path;
    if (path == null) return;
    final content = await File(path).readAsString();
    _inputController.text = content;
    await _importRaw(content);
  }

  void _copyShareCode() {
    final code = SourcePackCodec.encodeShareCode(widget.currentServers);
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.sourcePackShareCodeCopied)),
    );
  }

  void _copyJson() {
    final json = SourcePackCodec.encodeJson(widget.currentServers);
    Clipboard.setData(ClipboardData(text: json));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.sourcePackJsonCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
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
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      _busy ? null : () => _importRaw(_inputController.text),
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_done_outlined, size: 18),
                  label: Text(T.sourcePackImportAction),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pasteClipboardAndImport,
                  icon: const Icon(Icons.content_paste_go_outlined, size: 18),
                  label: Text(T.sourcePackPasteAndImport),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickJsonFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: Text(T.sourcePackImportFile),
                ),
              ],
            ),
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
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _copyShareCode,
                    icon: const Icon(Icons.qr_code_2_outlined, size: 18),
                    label: Text(T.sourcePackCopyShareCode),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyJson,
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
