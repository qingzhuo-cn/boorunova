// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c)2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';

///图片组件持有静态 HttpClient；由同一连接层动态读取 DoH设置。
class AppHttpOverrides extends HttpOverrides {
  AppHttpOverrides({required this.doh});

  final DohResolver doh;

  @override
  HttpClient createHttpClient(SecurityContext? context) => createAppHttpClient(
        context: context,
        doh: doh,
      );
}

///在 Hive初始化完成后、runApp前安装一次。
void installAppHttpOverrides() {
  final doh = DioFactory.sharedDohResolver ??= DohResolver();
  HttpOverrides.global = AppHttpOverrides(doh: doh);
}
