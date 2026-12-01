// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

class Danbooru extends Booru {
  const Danbooru();

  @override
  BooruType get type => BooruType.danbooru;

  @override
  String get id => 'danbooru';

  @override
  String get name => 'Danbooru';

  @override
  // 出厂默认域名来自 site_presets
  String get baseUrl => kDanbooruBaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        pools: true,
        auth: true,
      );

  @override
  Map<String, String> get defaultHeaders => {
        'User-Agent': 'BooruNova/1.0',
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => '$baseUrl/login';
}
