// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';

/// Szurubooru 引擎（常见于自建私有 / 团队 Booru 实例）。
class Szurubooru extends Booru {
  const Szurubooru();

  @override
  BooruType get type => BooruType.szurubooru;

  @override
  String get id => 'szurubooru';

  @override
  String get name => 'Szurubooru';

  @override
  String get baseUrl => '';

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        pools: true,
        auth: true,
        ratingFilter: true,
      );

  @override
  Map<String, String> get defaultHeaders => const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
