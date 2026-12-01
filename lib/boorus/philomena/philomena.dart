// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

/// Philomena 引擎（Derpibooru / Furbooru / Manebooru / Ponerpics 等同族站点）。
class Philomena extends Booru {
  const Philomena();

  @override
  BooruType get type => BooruType.philomena;

  @override
  String get id => 'philomena';

  @override
  String get name => 'Philomena';

  @override
  String get baseUrl => kPhilomenaBaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        auth: true,
        ratingFilter: true,
      );

  @override
  Map<String, String> get defaultHeaders => const {
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
