// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:boorunova/presentation/widgets/common/brand_icon.dart';
import 'package:flutter/material.dart';

/// 启动过渡：「星棱取景瞳（Celestial Nova Aperture）」开屏动画。
///
/// 编排节奏（总时长 1420ms，流畅轻盈且不拖慢冷启动进入体验）：
///  1. 背景与原生 Android Splash 严格同色承接（浅色冰川珍珠白 / 深色子夜星曜黑），
///     杜绝原生过渡到 Flutter 时的闪白/闪黑；
///  2. 0–880ms：星云双色极光铺开 → 四角精密取景框快门式合焦 → 晶透菱形棱镜旋转展开
///     → 3D 星轨彗尾掠过 → 中心八切面超新星点亮旋正 → 伴星与星尘粒子绽放；
///  3. 460–1140ms：双重棱镜冲击波光环向外轻漾，晶透棱镜掠过一道斜向流光，
///     品牌字标「BooruNova」伴字距收束与轻盈上浮显现；
///  4. 1120–1420ms：短暂定格呼吸后整体轻抬缩放（1.0 → 1.05）丝滑淡出，把画面交还给首页。
///
/// 纯视觉过渡层：使用 IgnorePointer 不拦截触摸、不阻塞初始化；
/// 因位于 MaterialApp 之外，内部显式提供 Directionality 与 DefaultTextStyle。
class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key, this.onFinished, this.dark = false});

  /// 与 android/app/src/main/res/values/colors.xml 保持严格一致，确保交接零闪烁。
  static const Color lightBackground = Color(0xFFF3F6FC);
  static const Color darkBackground = Color(0xFF070B1A);

  /// 动画播完后的收尾回调（用于从树上移除本层）。
  final VoidCallback? onFinished;

  /// 是否深色背景：由 BooruNova 依据当前主题决定（位于 MaterialApp 之外不能读 Theme）。
  final bool dark;

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1420),
  );

  /// 0→1 图标组装进度：前 62%（约 880ms）走完，随后停驻在完全落位态。
  late final Animation<double> _flight = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 62),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 38),
  ]).animate(_controller);

  /// 棱镜表面斜向玻璃流光：50% → 82%。
  late final Animation<double> _shimmer = Tween<double>(begin: 0.0, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.50, 0.82, curve: Curves.easeInOutCubic),
        ),
      );

  /// 星辉冲击波涟漪与微粒漂浮：34% → 80%。
  late final Animation<double> _ripple = Tween<double>(begin: 0.0, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.34, 0.80, curve: Curves.easeOutCubic),
        ),
      );

  /// 背景双色星云极光与星轨光圈：0% → 46%。
  late final Animation<double> _aura = Tween<double>(begin: 0.0, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.0, 0.46, curve: Curves.easeOut),
        ),
      );

  /// 品牌字标显现与字距收束：34% → 68%。
  late final Animation<double> _wordmark = Tween<double>(begin: 0.0, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.34, 0.68, curve: Curves.easeOutCubic),
        ),
      );

  /// 退场通透放大：79% → 100%（1.0 → 1.05）。
  late final Animation<double> _exitScale = Tween<double>(begin: 1.0, end: 1.05)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.79, 1.0, curve: Curves.easeInCubic),
        ),
      );

  /// 整层透明度：起手即满，最后 21%（约 300ms）丝滑淡出。
  late final Animation<double> _fade = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 79),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeInCubic)),
      weight: 21,
    ),
  ]).animate(_controller);

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onFinished?.call();
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final bgColor = dark
        ? BrandSplash.darkBackground
        : BrandSplash.lightBackground;

    return IgnorePointer(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(decoration: TextDecoration.none),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              if (_fade.value <= 0.01) return const SizedBox.shrink();
              final wordT = _wordmark.value;
              return Opacity(
                opacity: _fade.value,
                child: SizedBox.expand(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: bgColor),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _CelestialBackdropPainter(
                              dark: dark,
                              aura: _aura.value,
                              ripple: _ripple.value,
                              progress: _controller.value,
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: _exitScale.value,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 200,
                                height: 200,
                                child: FittedBox(
                                  child: BrandIcon(
                                    withBackground: false,
                                    flight: _flight.value,
                                    onDark: dark,
                                    shimmer: _shimmer.value,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Transform.translate(
                                offset: Offset(0, 14 * (1 - wordT)),
                                child: Opacity(
                                  opacity: wordT,
                                  child: _BrandWordmark(
                                    dark: dark,
                                    reveal: wordT,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BrandWordmark extends StatelessWidget {
  const _BrandWordmark({required this.dark, required this.reveal});

  final bool dark;
  final double reveal;

  @override
  Widget build(BuildContext context) {
    final primaryText = dark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final tracking = 0.7 + (1.0 - reveal) * 2.2;
    final novaGradient = LinearGradient(
      colors: dark
          ? const <Color>[
              Color(0xFF38BDF8),
              Color(0xFF818CF8),
              Color(0xFFF472B6),
            ]
          : const <Color>[
              Color(0xFF0284C7),
              Color(0xFF4F46E5),
              Color(0xFFDB2777),
            ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'Booru',
              style: TextStyle(
                color: primaryText,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: tracking,
                height: 1.15,
              ),
            ),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => novaGradient.createShader(
                Offset.zero & bounds.size,
              ),
              child: Text(
                'Nova',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: tracking + 0.2,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // 动态光感收束细条
        Container(
          width: 44 * reveal.clamp(0.2, 1.0),
          height: 2.5,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            gradient: LinearGradient(
              colors: dark
                  ? const <Color>[
                      Color(0x0022D3EE),
                      Color(0xCC38BDF8),
                      Color(0xCCF472B6),
                      Color(0x00F472B6),
                    ]
                  : const <Color>[
                      Color(0x000284C7),
                      Color(0xB30284C7),
                      Color(0xB3DB2777),
                      Color(0x00DB2777),
                    ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CelestialBackdropPainter extends CustomPainter {
  const _CelestialBackdropPainter({
    required this.dark,
    required this.aura,
    required this.ripple,
    required this.progress,
  });

  final bool dark;
  final double aura;
  final double ripple;
  final double progress;

  static const List<(double, double, double, double)> _sparks = [
    (-0.24, -0.18, 2.2, 0.0),
    (0.26, -0.15, 2.6, 0.2),
    (-0.29, 0.12, 1.8, 0.35),
    (0.22, 0.19, 2.1, 0.15),
    (0.06, -0.26, 1.7, 0.28),
    (-0.10, 0.25, 1.9, 0.42),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5 - 26);
    final shortSide = math.min(size.width, size.height);

    // 1. 双色极光星云背景光晕（冰青 + 玫瑰星云）
    if (aura > 0.01) {
      final r1 = shortSide * 0.62;
      final c1 = center + Offset(shortSide * 0.16, -shortSide * 0.14);
      final c1Base = dark ? const Color(0xFF22D3EE) : const Color(0xFF38BDF8);
      canvas.drawCircle(
        c1,
        r1,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              c1Base.withOpacity((dark ? 0.18 : 0.14) * aura),
              c1Base.withOpacity(0.0),
            ],
          ).createShader(Rect.fromCircle(center: c1, radius: r1)),
      );

      final r2 = shortSide * 0.56;
      final c2 = center + Offset(-shortSide * 0.16, shortSide * 0.14);
      final c2Base = dark ? const Color(0xFFF472B6) : const Color(0xFF818CF8);
      canvas.drawCircle(
        c2,
        r2,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              c2Base.withOpacity((dark ? 0.16 : 0.12) * aura),
              c2Base.withOpacity(0.0),
            ],
          ).createShader(Rect.fromCircle(center: c2, radius: r2)),
      );

      // 旋转微光星轨虚环
      final orbitR = 112.0 + 10.0 * (1.0 - aura);
      final ringRect = Rect.fromCircle(center: center, radius: orbitR);
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = (dark ? const Color(0xFF67E8F9) : const Color(0xFF4F46E5))
            .withOpacity((dark ? 0.22 : 0.14) * aura);
      final rot = progress * math.pi * 0.45;
      canvas.drawArc(ringRect, rot, math.pi * 0.55, false, arcPaint);
      canvas.drawArc(
        ringRect,
        rot + math.pi,
        math.pi * 0.55,
        false,
        arcPaint
          ..color = (dark ? const Color(0xFFF472B6) : const Color(0xFF0284C7))
              .withOpacity((dark ? 0.20 : 0.12) * aura),
      );
    }

    // 2. 新星点亮时的双重棱镜冲击波光环
    if (ripple > 0.01 && ripple < 0.99) {
      final fade = (1.0 - ripple) * (1.0 - ripple);
      final ringRadius = 66.0 + 122.0 * ripple;
      final ringColor = dark
          ? const Color(0xFF67E8F9)
          : const Color(0xFF4F46E5);

      canvas.drawCircle(
        center,
        ringRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * (1.0 - ripple * 0.65)
          ..color = ringColor.withOpacity((dark ? 0.44 : 0.28) * fade),
      );

      if (ripple > 0.14) {
        final r2Progress = ((ripple - 0.14) / 0.86).clamp(0.0, 1.0);
        final fade2 = (1.0 - r2Progress) * (1.0 - r2Progress);
        canvas.drawCircle(
          center,
          56.0 + 96.0 * r2Progress,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = const Color(0xFFF472B6)
                .withOpacity((dark ? 0.34 : 0.22) * fade2),
        );
      }

      // 轻盈飘散的星尘微粒
      for (final (dx, dy, radius, phase) in _sparks) {
        final local = ((ripple - phase * 0.35) / 0.65).clamp(0.0, 1.0);
        if (local <= 0.01 || local >= 0.99) continue;
        final alpha = math.sin(local * math.pi) * (dark ? 0.72 : 0.45);
        final pos = center +
            Offset(
              dx * shortSide * (0.72 + 0.35 * local),
              dy * shortSide * (0.72 + 0.35 * local) - 8 * local,
            );
        canvas.drawCircle(
          pos,
          radius,
          Paint()
            ..color = (dark ? const Color(0xFFBAE6FD) : const Color(0xFF4F46E5))
                .withOpacity(alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CelestialBackdropPainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.aura != aura ||
      oldDelegate.ripple != ripple ||
      oldDelegate.progress != progress;
}
