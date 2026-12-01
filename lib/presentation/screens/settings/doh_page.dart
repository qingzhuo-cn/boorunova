// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/doh_section.dart';
import 'package:boorunova/presentation/widgets/common/network_connectivity_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DohSettingsPage extends StatelessWidget {
  const DohSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(T.dohTitle)),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: const [
            NetworkConnectivityNoticeCard(showPrecheckButton: false),
            DohSection(),
            Divider(),
            _NetworkTransportSection(),
          ],
        ),
      );
}

class _NetworkTransportSection extends ConsumerStatefulWidget {
  const _NetworkTransportSection();

  @override
  ConsumerState<_NetworkTransportSection> createState() =>
      _NetworkTransportSectionState();
}

class _NetworkTransportSectionState
    extends ConsumerState<_NetworkTransportSection> {
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  String _selectedMode = 'none';
  bool _initialized = false;

  @override
  void dispose() {
    if (_initialized) {
      _hostCtrl.dispose();
      _portCtrl.dispose();
    }
    super.dispose();
  }

  void _ensureInit(AppSettings s) {
    if (_initialized) return;
    _initialized = true;
    _selectedMode = s.proxyMode;
    _hostCtrl = TextEditingController(text: s.proxyHost);
    _portCtrl = TextEditingController(text: '${s.proxyPort}');
  }

  Future<void> _applyProxy() async {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 7890;
    await ref.read(settingsProvider.notifier).setProxy(
          mode: _selectedMode,
          host: host,
          port: port,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.proxySavedToast)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    _ensureInit(settings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(T.cronetTitle),
          subtitle: Text(T.cronetSub),
          value: settings.cronetEnabled,
          onChanged: (v) =>
              ref.read(settingsProvider.notifier).setCronetEnabled(v),
        ),
        const Divider(),
        SectionHeader(title: T.proxySectionTitle),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (value, label) in [
                ('none', T.proxyDirect),
                ('http', T.proxyHttp),
                ('socks5', T.proxySocks5),
              ])
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12.5)),
                  selected: _selectedMode == value,
                  onSelected: (_) async {
                    setState(() => _selectedMode = value);
                    if (value == 'none') {
                      await _applyProxy();
                    }
                  },
                ),
            ],
          ),
        ),
        if (_selectedMode != 'none')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _hostCtrl,
                    decoration: InputDecoration(
                      labelText: T.proxyHostLabel,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: T.proxyPortLabel,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _applyProxy,
                  child: Text(T.save),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
