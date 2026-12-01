// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/custom_json/custom_json_repository.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 自定义 JSON 站点规则编辑器 + 实时联调试跑面板。
Future<CustomSiteSpec?> showCustomSiteEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  required CustomSiteSpec initialSpec,
  required String baseUrl,
  String? apiKey,
  String? login,
}) {
  return showModalBottomSheet<CustomSiteSpec>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CustomSiteEditorSheet(
      initialSpec: initialSpec,
      baseUrl: baseUrl,
      apiKey: apiKey,
      login: login,
    ),
  );
}

class _CustomSiteEditorSheet extends ConsumerStatefulWidget {
  const _CustomSiteEditorSheet({
    required this.initialSpec,
    required this.baseUrl,
    this.apiKey,
    this.login,
  });

  final CustomSiteSpec initialSpec;
  final String baseUrl;
  final String? apiKey;
  final String? login;

  @override
  ConsumerState<_CustomSiteEditorSheet> createState() =>
      _CustomSiteEditorSheetState();
}

class _CustomSiteEditorSheetState
    extends ConsumerState<_CustomSiteEditorSheet> {
  late CustomSiteSpec _spec;
  late TextEditingController _searchPathCtrl;
  late TextEditingController _itemsPathCtrl;
  late TextEditingController _idFieldCtrl;
  late TextEditingController _thumbFieldCtrl;
  late TextEditingController _sampleFieldCtrl;
  late TextEditingController _origFieldCtrl;
  late TextEditingController _tagsFieldCtrl;
  late TextEditingController _widthFieldCtrl;
  late TextEditingController _heightFieldCtrl;
  late TextEditingController _ratingFieldCtrl;
  late TextEditingController _scoreFieldCtrl;
  late TextEditingController _sourceFieldCtrl;
  late TextEditingController _postUrlFieldCtrl;
  late TextEditingController _isVideoFieldCtrl;
  late TextEditingController _titleFieldCtrl;
  late TextEditingController _authHeaderNameCtrl;
  late TextEditingController _authHeaderPrefixCtrl;
  late TextEditingController _headersCtrl;
  late TextEditingController _rawJsonCtrl;
  bool _rawMode = false;
  bool _testing = false;
  String? _statusMessage;
  bool _statusIsError = false;
  List<PostSummary> _previewPosts = const [];

  @override
  void initState() {
    super.initState();
    _spec = widget.initialSpec;
    _searchPathCtrl = TextEditingController(text: _spec.searchPathTemplate);
    _itemsPathCtrl = TextEditingController(text: _spec.itemsPath);
    _idFieldCtrl = TextEditingController(text: _spec.fields.id);
    _thumbFieldCtrl = TextEditingController(text: _spec.fields.thumbnailUrl);
    _sampleFieldCtrl = TextEditingController(text: _spec.fields.sampleUrl);
    _origFieldCtrl = TextEditingController(text: _spec.fields.originalUrl);
    _tagsFieldCtrl = TextEditingController(text: _spec.fields.tags);
    _widthFieldCtrl = TextEditingController(text: _spec.fields.width);
    _heightFieldCtrl = TextEditingController(text: _spec.fields.height);
    _ratingFieldCtrl = TextEditingController(text: _spec.fields.rating);
    _scoreFieldCtrl = TextEditingController(text: _spec.fields.score);
    _sourceFieldCtrl = TextEditingController(text: _spec.fields.source);
    _postUrlFieldCtrl = TextEditingController(text: _spec.fields.postUrl);
    _isVideoFieldCtrl = TextEditingController(text: _spec.fields.isVideo);
    _titleFieldCtrl = TextEditingController(text: _spec.fields.title);
    _authHeaderNameCtrl = TextEditingController(text: _spec.authHeaderName);
    _authHeaderPrefixCtrl = TextEditingController(text: _spec.authHeaderPrefix);
    _headersCtrl = TextEditingController(text: _formatHeaders(_spec.headers));
    _rawJsonCtrl = TextEditingController(text: _spec.toPrettyJson());
  }

  @override
  void dispose() {
    _searchPathCtrl.dispose();
    _itemsPathCtrl.dispose();
    _idFieldCtrl.dispose();
    _thumbFieldCtrl.dispose();
    _sampleFieldCtrl.dispose();
    _origFieldCtrl.dispose();
    _tagsFieldCtrl.dispose();
    _widthFieldCtrl.dispose();
    _heightFieldCtrl.dispose();
    _ratingFieldCtrl.dispose();
    _scoreFieldCtrl.dispose();
    _sourceFieldCtrl.dispose();
    _postUrlFieldCtrl.dispose();
    _isVideoFieldCtrl.dispose();
    _titleFieldCtrl.dispose();
    _authHeaderNameCtrl.dispose();
    _authHeaderPrefixCtrl.dispose();
    _headersCtrl.dispose();
    _rawJsonCtrl.dispose();
    super.dispose();
  }

  static String _formatHeaders(Map<String, String> headers) {
    if (headers.isEmpty) return '';
    return headers.entries.map((e) => '${e.key}: ${e.value}').join('\n');
  }

  static Map<String, String> _parseHeadersText(String raw) {
    final parsed = <String, String>{};
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final sep = trimmed.indexOf(':');
      if (sep <= 0) continue;
      final key = trimmed.substring(0, sep).trim();
      final value = trimmed.substring(sep + 1).trim();
      if (key.isNotEmpty && value.isNotEmpty) {
        parsed[key] = value;
      }
    }
    return sanitizeCustomHeaders(parsed);
  }

  static String _orFallback(TextEditingController ctrl, String fallback) {
    final v = ctrl.text.trim();
    return v.isEmpty ? fallback : v;
  }

  CustomSiteSpec? _buildCurrentSpec() {
    if (_rawMode) {
      try {
        final decoded = jsonDecode(_rawJsonCtrl.text);
        if (decoded is! Map) {
          setState(() {
            _statusMessage = T.customJsonInvalid;
            _statusIsError = true;
          });
          return null;
        }
        return CustomSiteSpec.fromJson(Map<String, dynamic>.from(decoded));
      } catch (_) {
        setState(() {
          _statusMessage = T.customJsonInvalid;
          _statusIsError = true;
        });
        return null;
      }
    }
    return _spec.copyWith(
      searchPathTemplate: _searchPathCtrl.text.trim(),
      itemsPath: _itemsPathCtrl.text.trim(),
      headers: _parseHeadersText(_headersCtrl.text),
      authHeaderName: sanitizeHeaderToken(_authHeaderNameCtrl.text),
      authHeaderPrefix:
          _authHeaderPrefixCtrl.text.replaceAll(RegExp(r'[\r\n]'), ''),
      fields: CustomFieldMap(
        id: _orFallback(_idFieldCtrl, 'id'),
        thumbnailUrl: _orFallback(_thumbFieldCtrl, _spec.fields.thumbnailUrl),
        sampleUrl: _orFallback(_sampleFieldCtrl, _spec.fields.sampleUrl),
        originalUrl: _orFallback(_origFieldCtrl, _spec.fields.originalUrl),
        width: _orFallback(_widthFieldCtrl, _spec.fields.width),
        height: _orFallback(_heightFieldCtrl, _spec.fields.height),
        tags: _orFallback(_tagsFieldCtrl, _spec.fields.tags),
        rating: _orFallback(_ratingFieldCtrl, _spec.fields.rating),
        score: _orFallback(_scoreFieldCtrl, _spec.fields.score),
        source: _orFallback(_sourceFieldCtrl, _spec.fields.source),
        postUrl: _orFallback(_postUrlFieldCtrl, _spec.fields.postUrl),
        isVideo: _orFallback(_isVideoFieldCtrl, _spec.fields.isVideo),
        md5: _spec.fields.md5,
        title: _orFallback(_titleFieldCtrl, _spec.fields.title),
      ),
    );
  }

  void _switchMode(bool toRaw) {
    if (toRaw == _rawMode) return;
    final current = _buildCurrentSpec();
    if (current == null) return;
    _spec = current;
    if (toRaw) {
      _rawJsonCtrl.text = _spec.toPrettyJson();
    } else {
      _searchPathCtrl.text = _spec.searchPathTemplate;
      _itemsPathCtrl.text = _spec.itemsPath;
      _idFieldCtrl.text = _spec.fields.id;
      _thumbFieldCtrl.text = _spec.fields.thumbnailUrl;
      _sampleFieldCtrl.text = _spec.fields.sampleUrl;
      _origFieldCtrl.text = _spec.fields.originalUrl;
      _tagsFieldCtrl.text = _spec.fields.tags;
      _widthFieldCtrl.text = _spec.fields.width;
      _heightFieldCtrl.text = _spec.fields.height;
      _ratingFieldCtrl.text = _spec.fields.rating;
      _scoreFieldCtrl.text = _spec.fields.score;
      _sourceFieldCtrl.text = _spec.fields.source;
      _postUrlFieldCtrl.text = _spec.fields.postUrl;
      _isVideoFieldCtrl.text = _spec.fields.isVideo;
      _titleFieldCtrl.text = _spec.fields.title;
      _authHeaderNameCtrl.text = _spec.authHeaderName;
      _authHeaderPrefixCtrl.text = _spec.authHeaderPrefix;
      _headersCtrl.text = _formatHeaders(_spec.headers);
    }
    setState(() {
      _rawMode = toRaw;
      _statusMessage = null;
    });
  }

  Future<void> _runLiveTest() async {
    final spec = _buildCurrentSpec();
    if (spec == null) return;
    final errors = validateCustomSiteSpec(spec);
    if (errors.isNotEmpty) {
      setState(() {
        _statusMessage = errors.join('; ');
        _statusIsError = true;
      });
      return;
    }
    final cleanBase = widget.baseUrl.trim();
    if (cleanBase.isEmpty) {
      setState(() {
        _statusMessage = T.invalidUrl;
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _testing = true;
      _statusMessage = null;
      _previewPosts = const [];
    });
    final registry = ref.read(booruRegistryProvider);
    CustomJsonRepository? repo;
    try {
      final normalizedUrl =
          cleanBase.contains('://') ? cleanBase : 'https://$cleanBase';
      repo = registry.createRepository(
        BooruType.customJson,
        baseUrl: normalizedUrl,
        serverId: 'live_test',
        login: widget.login,
        apiKey: widget.apiKey,
        customSpec: spec,
      ) as CustomJsonRepository;
      final page = await repo.searchPosts(const BooruQuery(tags: '', limit: 5));
      if (!mounted) return;
      setState(() {
        _testing = false;
        _previewPosts = page.posts;
        if (page.posts.isEmpty) {
          _statusMessage = T.customJsonTestEmpty;
          _statusIsError = true;
        } else {
          _statusMessage = T.customJsonTestPassed(page.posts.length);
          _statusIsError = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusMessage = T.friendlyError(e);
        _statusIsError = true;
      });
    } finally {
      repo?.dispose();
    }
  }

  void _saveAndClose() {
    final spec = _buildCurrentSpec();
    if (spec == null) return;
    final errors = validateCustomSiteSpec(spec);
    if (errors.isNotEmpty) {
      setState(() {
        _statusMessage = errors.join('; ');
        _statusIsError = true;
      });
      return;
    }
    Navigator.of(context).pop(spec);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      T.customJsonSectionTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(T.customJsonVisualTab,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text(T.customJsonRawTab,
                            style: const TextStyle(fontSize: 12)),
                      ),
                    ],
                    selected: {_rawMode},
                    onSelectionChanged: (s) {
                      if (s.isNotEmpty) _switchMode(s.first);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _rawMode
                    ? TextField(
                        controller: _rawJsonCtrl,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                      )
                    : ListView(
                        children: [
                          TextField(
                            controller: _searchPathCtrl,
                            decoration: InputDecoration(
                              labelText: T.customJsonSearchPath,
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<CustomPaginationMode>(
                            value: _spec.paginationMode,
                            decoration: InputDecoration(
                              labelText: T.customJsonPagination,
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                            items: [
                              for (final mode in CustomPaginationMode.values)
                                DropdownMenuItem(
                                  value: mode,
                                  child: Text(mode.value,
                                      style: const TextStyle(fontSize: 13)),
                                ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _spec = _spec.copyWith(paginationMode: v);
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _itemsPathCtrl,
                            decoration: InputDecoration(
                              labelText: T.customJsonItemsPath,
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _idFieldCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'id',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _tagsFieldCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'tags',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _thumbFieldCtrl,
                            decoration: const InputDecoration(
                              labelText: 'thumbnailUrl',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _origFieldCtrl,
                            decoration: const InputDecoration(
                              labelText: 'originalUrl',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 8),
                            title: Text(
                              T.customJsonAdvancedFields,
                              style: theme.textTheme.titleSmall,
                            ),
                            children: [
                              TextField(
                                controller: _sampleFieldCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'sampleUrl',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _widthFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'width',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _heightFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'height',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _ratingFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'rating',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _scoreFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'score',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _sourceFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'source',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _postUrlFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'postUrl',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _isVideoFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'isVideo',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _titleFieldCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'title',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _authHeaderNameCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'authHeaderName',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _authHeaderPrefixCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'authHeaderPrefix',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _headersCtrl,
                                minLines: 2,
                                maxLines: 4,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                                decoration: InputDecoration(
                                  labelText: T.customJsonCustomHeaders,
                                  hintText: T.customJsonCustomHeadersHint,
                                  isDense: true,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusIsError
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
              if (_previewPosts.isNotEmpty) ...[
                const SizedBox(height: 6),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _previewPosts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => Chip(
                      label: Text(
                        '#${_previewPosts[i].id} (${_previewPosts[i].tags.length}t)',
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing ? null : _runLiveTest,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(T.customJsonLiveTest),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(T.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saveAndClose,
                    child: Text(T.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
