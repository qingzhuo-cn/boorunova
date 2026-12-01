// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

class E621 extends Booru {
  const E621();

  @override
  BooruType get type => BooruType.e621;

  @override
  String get id => 'e621';

  @override
  String get name => 'e621';

  @override
  // 出厂默认域名来自 site_presets
  String get baseUrl => kE621BaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        pools: true,
        auth: true,
      );

  @override
  Map<String, String> get defaultHeaders => {
        'User-Agent': 'BooruNova/1.0 (by boorunova on e621)',
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
