// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 品牌图标：「星棱取景瞳（Celestial Nova Aperture）」。
///
/// 使用 256 逻辑坐标的正方形画布，以「精密画廊取景框 + 晶透菱形棱镜 + 八切面超新星」
/// 统一表达 Booru（高清插画精选取景）与 Nova（星辰璀璨绽放）的双重品牌意象：
///  - 完整底板（[withBackground] 为 true）：深邃子夜星曜蓝黑对角渐变，叠加右上极光青与
///    左下玫瑰星云环境光、细腻星轨刻度弧与玻璃内高光边。
///  - 精密四角取景框（Viewfinder Brackets）：四个流光渐变圆角取景角标，象征精选画幅与
///    高清检视；在 [flight] 动画中自外向内如快门般精准合焦锁定。
///  - 晶透棱镜菱形画框（Crystal Prism Lens）：45° 旋转的圆角宝石菱镜，具备立体投影、
///    蓝紫电光渐变本体、内部高光折射与斜向扫光（[shimmer]），在浅/深底上均具极高对比度。
///  - 中心八切面超新星与星环轨迹：炽白暖金星核 + 冷青/薰衣草/柔粉水晶明暗切面，配以
///    环绕星光弧线与伴星闪耀，小至 48dp 桌面图标、大至 1024px 启动画布均锐利醒目。
///
/// 同一份绘制源既是 Android 全套图标与原生启动图的生成源（见 `test/icon_golden_test.dart`
/// 与 `tool/deploy_brand_assets.sh`），也是 `BrandSplash` 启动动画的实时矢量绘制源。
class BrandIcon extends StatelessWidget {
  const BrandIcon({
    super.key,
    this.withBackground = true,
    this.flight = 1.0,
    this.onDark = false,
    this.shimmer = 0.0,
  });

  /// 自适应图标前景或启动页置 false：不画深色圆角方底，仅绘居中前景徽标。
  final bool withBackground;

  /// 组装进度：0 = 尚未展开；1 = 完全落位（静态图标恒为 1）。
  final double flight;

  /// 深色启动页场景：增强外光晕与取景角标亮度，在暗夜底上更显星辉通透。
  final bool onDark;

  /// 棱镜表面斜向扫光进度：0 或 1 不显示，(0, 1) 时自左上向右下掠过。
  final double shimmer;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 256,
      child: CustomPaint(
        painter: _CelestialAperturePainter(
          withBackground: withBackground,
          flight: flight,
          onDark: onDark,
          shimmer: shimmer,
        ),
      ),
    );
  }
}

class _CelestialAperturePainter extends CustomPainter {
  const _CelestialAperturePainter({
    required this.withBackground,
    required this.flight,
    required this.onDark,
    required this.shimmer,
  });

  final bool withBackground;
  final double flight;
  final bool onDark;
  final double shimmer;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = Offset(s * 0.5, s * 0.5);
    final t = flight.clamp(0.0, 1.0);

    _paintBackground(canvas, size);

    if (t <= 0.001) return;

    // 错峰阶段曲线：
    // 1) 外圈星轨与取景角标：0.00 -> 0.54 快门合焦锁定
    final frameT = Curves.easeOutQuart.transform((t / 0.54).clamp(0.0, 1.0));
    // 2) 中央棱镜菱形画框：0.10 -> 0.66 轻弹展开并微旋落正
    final prismT = Curves.easeOutCubic.transform(
      ((t - 0.10) / 0.56).clamp(0.0, 1.0),
    );
    final prismPop = Curves.easeOutBack.transform(
      ((t - 0.10) / 0.58).clamp(0.0, 1.0),
    );
    // 3) 环绕彗星弧带：0.22 -> 0.80 优雅扫出
    final arcT = Curves.easeOutCubic.transform(
      ((t - 0.22) / 0.58).clamp(0.0, 1.0),
    );
    // 4) 中心八切面超新星：0.30 -> 0.88 绽放旋正
    final starT = Curves.easeOutCubic.transform(
      ((t - 0.30) / 0.58).clamp(0.0, 1.0),
    );
    final starPop = Curves.easeOutBack.transform(
      ((t - 0.30) / 0.60).clamp(0.0, 1.0),
    );
    // 5) 伴星与星尘点：0.56 -> 1.00 依次点亮
    final spark1T = Curves.easeOutBack.transform(
      ((t - 0.56) / 0.34).clamp(0.0, 1.0),
    );
    final spark2T = Curves.easeOutBack.transform(
      ((t - 0.66) / 0.34).clamp(0.0, 1.0),
    );

    // 1. 柔和氛围辉光
    _paintAmbientAura(canvas, center, s, frameT * (0.65 + 0.35 * starT));

    // 2. 精密外圈细轨道与四角取景角标（Viewfinder Brackets）
    if (frameT > 0.01) {
      _paintViewfinderBrackets(canvas, center, s, frameT);
    }

    // 3. 环绕彗星弧带（后半段绕行棱镜后方）
    if (arcT > 0.01) {
      _paintHaloOrbit(canvas, center, s, arcT, frontHalf: false);
    }

    // 4. 中央晶透菱形棱镜（含内部星辉、高光折射与流光扫掠）
    if (prismT > 0.01) {
      _paintPrismDiamond(canvas, center, s, prismT, prismPop);
    }

    // 5. 环绕彗星弧带（前半段璀璨掠过）
    if (arcT > 0.01) {
      _paintHaloOrbit(canvas, center, s, arcT, frontHalf: true);
    }

    // 6. 中心八切面超新星
    if (starT > 0.01) {
      _paintSupernovaStar(canvas, center, s, starT, starPop);
    }

    // 7. 伴星点缀（右上极光冰青、左下玫瑰暖金）
    if (spark1T > 0.01) {
      _paintCompanionStar(
        canvas,
        center + Offset(s * 0.235, -s * 0.228),
        s * 0.052 * spark1T.clamp(0.0, 1.15),
        spark1T.clamp(0.0, 1.0),
        coreTint: const Color(0xFFECFEFF),
        edgeColor: const Color(0xFF22D3EE),
        haloColor: const Color(0xFF67E8F9),
      );
    }
    if (spark2T > 0.01) {
      _paintCompanionStar(
        canvas,
        center + Offset(-s * 0.228, s * 0.215),
        s * 0.044 * spark2T.clamp(0.0, 1.15),
        spark2T.clamp(0.0, 1.0),
        coreTint: const Color(0xFFFFF7ED),
        edgeColor: const Color(0xFFF472B6),
        haloColor: const Color(0xFFFBCFE8),
      );

      final dotAlpha = spark2T.clamp(0.0, 1.0) * 0.92;
      canvas.drawCircle(
        center + Offset(s * 0.258, s * 0.145),
        s * 0.012 * dotAlpha,
        Paint()..color = const Color(0xFFFDE68A).withOpacity(dotAlpha),
      );
      canvas.drawCircle(
        center + Offset(-s * 0.248, -s * 0.165),
        s * 0.0105 * dotAlpha,
        Paint()..color = const Color(0xFF67E8F9).withOpacity(dotAlpha * 0.90),
      );
    }
  }

  void _paintBackground(Canvas canvas, Size size) {
    if (!withBackground) return;
    final s = size.width;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.225));

    // 子夜黑曜蓝 → 深邃钴蓝靛对角渐变
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF070B1A),
            Color(0xFF0E1736),
            Color(0xFF1A1B4B),
          ],
          stops: <double>[0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 右上极光冰青星云光晕
    canvas.drawCircle(
      Offset(s * 0.84, s * 0.16),
      s * 0.58,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[
            Color(0x4622D3EE),
            Color(0x183B82F6),
            Color(0x003B82F6),
          ],
          stops: <double>[0.0, 0.50, 1.0],
        ).createShader(
          Rect.fromCircle(center: Offset(s * 0.84, s * 0.16), radius: s * 0.58),
        ),
    );

    // 左下玫瑰星云暖光晕
    canvas.drawCircle(
      Offset(s * 0.16, s * 0.86),
      s * 0.54,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[
            Color(0x38F472B6),
            Color(0x148B5CF6),
            Color(0x008B5CF6),
          ],
          stops: <double>[0.0, 0.52, 1.0],
        ).createShader(
          Rect.fromCircle(center: Offset(s * 0.16, s * 0.86), radius: s * 0.54),
        ),
    );

    // 极细腻精密同心星轨底纹
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.004
      ..color = Colors.white.withOpacity(0.06);
    canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.415, ringPaint);
    canvas.restore();

    // 玻璃内高光轮廓边
    final insetRect = rect.deflate(s * 0.006);
    final insetRRect = RRect.fromRectAndRadius(
      insetRect,
      Radius.circular(s * 0.220),
    );
    canvas.drawRRect(
      insetRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.011
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0x4567E8F9),
            Color(0x18FFFFFF),
            Color(0x30F472B6),
          ],
          stops: <double>[0.0, 0.50, 1.0],
        ).createShader(insetRect),
    );
  }

  void _paintAmbientAura(Canvas canvas, Offset center, double s, double alpha) {
    if (alpha <= 0.01) return;
    final radius = s * 0.46;
    final peak = withBackground ? 0.30 : (onDark ? 0.34 : 0.18);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFF38BDF8).withOpacity(peak * alpha),
            const Color(0xFF6366F1).withOpacity(peak * 0.45 * alpha),
            const Color(0x006366F1),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  /// 四角精密画廊取景角标：快门合焦式向内收束，传达高清插画取景与构图美学。
  void _paintViewfinderBrackets(
    Canvas canvas,
    Offset center,
    double s,
    double t,
  ) {
    final expand = (1.0 - t) * s * 0.085;
    final half = s * 0.342 + expand;
    final arm = s * 0.125;
    final cornerR = s * 0.068;
    final strokeW = s * 0.030;
    final bounds = Rect.fromCenter(
      center: center,
      width: half * 2,
      height: half * 2,
    );

    final lightMode = !withBackground && !onDark;
    final gradientColors = lightMode
        ? <Color>[
            const Color(0xFF0284C7).withOpacity(t),
            const Color(0xFF4F46E5).withOpacity(t),
            const Color(0xFFDB2777).withOpacity(t),
          ]
        : <Color>[
            const Color(0xFF38BDF8).withOpacity(t),
            const Color(0xFF818CF8).withOpacity(t),
            const Color(0xFFF472B6).withOpacity(t),
          ];

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: gradientColors,
        stops: const <double>[0.0, 0.52, 1.0],
      ).createShader(bounds);

    // 微弱外发光（深底或带底图标时开启）
    final glowPaint = (withBackground || onDark)
        ? (Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW * 1.35
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF38BDF8).withOpacity(0.22 * t)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.018))
        : null;

    Path buildCorner(double sx, double sy) {
      final cx = center.dx + sx * half;
      final cy = center.dy + sy * half;
      return Path()
        ..moveTo(cx - sx * arm, cy)
        ..lineTo(cx - sx * cornerR, cy)
        ..quadraticBezierTo(cx, cy, cx, cy - sy * cornerR)
        ..lineTo(cx, cy - sy * arm);
    }

    for (final (sx, sy) in const [
      (-1.0, -1.0),
      (1.0, -1.0),
      (1.0, 1.0),
      (-1.0, 1.0),
    ]) {
      final path = buildCorner(sx, sy);
      if (glowPaint != null) canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, paint);
    }
  }

  /// 中央 45° 旋转晶透菱形棱镜：形成极强中心凝聚力与宝石质感。
  void _paintPrismDiamond(
    Canvas canvas,
    Offset center,
    double s,
    double t,
    double pop,
  ) {
    final scale = 0.62 + 0.38 * pop;
    final side = s * 0.455 * scale;
    final rect = Rect.fromCenter(center: Offset.zero, width: side, height: side);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(side * 0.24));

    canvas.save();
    canvas.translate(center.dx, center.dy);
    // 45° 菱镜姿态，出场时伴随轻微旋正
    canvas.rotate(math.pi * 0.25 + 0.22 * (1.0 - t));

    // 立体投影
    canvas.drawRRect(
      rrect.shift(Offset(s * 0.014, s * 0.018)),
      Paint()
        ..color = (withBackground || onDark
                ? const Color(0xFF03050F)
                : const Color(0xFF1E1B4B))
            .withOpacity((withBackground || onDark ? 0.52 : 0.26) * t)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.032),
    );

    // 宝石棱镜主渐变本体（电光天青 → 皇家钴蓝 → 魅惑兰紫 → 玫瑰品红）
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFF0EA5E9).withOpacity(t),
            const Color(0xFF4338CA).withOpacity(t),
            const Color(0xFF7C3AED).withOpacity(t),
            const Color(0xFFDB2777).withOpacity(t),
          ],
          stops: const <double>[0.0, 0.36, 0.72, 1.0],
        ).createShader(rect),
    );

    // 菱镜内部光学切面与扫光
    canvas.save();
    canvas.clipRRect(rrect);

    // 内层深邃蓝黑晶核，衬托中心纯白超新星达到极致对比度
    canvas.drawCircle(
      Offset.zero,
      side * 0.46,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFF1E1B4B).withOpacity(0.55 * t),
            const Color(0xFF0F172A).withOpacity(0.28 * t),
            const Color(0x000F172A),
          ],
          stops: const <double>[0.0, 0.62, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: side * 0.46)),
    );

    // 左上角冰晶折射高光三角面
    final facetPath = Path()
      ..moveTo(rect.left, rect.top)
      ..lineTo(rect.right, rect.top)
      ..lineTo(rect.left, rect.bottom)
      ..close();
    canvas.drawPath(
      facetPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.center,
          colors: <Color>[
            Colors.white.withOpacity(0.26 * t),
            const Color(0xFFBAE6FD).withOpacity(0.08 * t),
            const Color(0x00BAE6FD),
          ],
        ).createShader(rect),
    );

    // 启动动画落位后的斜向玻璃流光（静态图标 shimmer = 0 不绘制）
    final sh = shimmer.clamp(0.0, 1.0);
    if (sh > 0.001 && sh < 0.999) {
      final bandOpacity = math.sin(sh * math.pi) * 0.50;
      final travel = (sh * 2.5 - 1.25) * side;
      canvas.save();
      canvas.rotate(-math.pi * 0.25);
      final bandRect = Rect.fromCenter(
        center: Offset(travel, 0),
        width: side * 0.30,
        height: side * 2.1,
      );
      canvas.drawRect(
        bandRect,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[
              const Color(0x00FFFFFF),
              Colors.white.withOpacity(bandOpacity),
              const Color(0x00FFFFFF),
            ],
            stops: const <double>[0.0, 0.5, 1.0],
          ).createShader(bandRect),
      );
      canvas.restore();
    }

    canvas.restore(); // 结束裁剪

    // 棱镜晶透描边高光
    final strokeRect = rect.deflate(s * 0.006);
    final strokeRRect = RRect.fromRectAndRadius(
      strokeRect,
      Radius.circular(side * 0.232),
    );
    canvas.drawRRect(
      strokeRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.014
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Colors.white.withOpacity(0.92 * t),
            const Color(0xFF67E8F9).withOpacity(0.55 * t),
            const Color(0xFFFBCFE8).withOpacity(0.70 * t),
          ],
          stops: const <double>[0.0, 0.48, 1.0],
        ).createShader(strokeRect),
    );

    canvas.restore();
  }

  /// 3D 环绕极光星轨：绕行棱镜前后，强化动感与纵深。
  void _paintHaloOrbit(
    Canvas canvas,
    Offset center,
    double s,
    double t, {
    required bool frontHalf,
  }) {
    final rx = s * 0.382;
    final ry = s * 0.132;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.49); // -28°

    if (!frontHalf) {
      const start = math.pi * 0.99;
      const totalSpan = math.pi * 1.03;
      final span = totalSpan * t;
      if (span > 0.04) {
        final path = _ellipticalBand(
          rx: rx,
          ry: ry,
          startAngle: start,
          sweepAngle: span,
          startWidth: s * 0.006,
          endWidth: s * 0.013,
          steps: 32,
        );
        canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: <Color>[
                const Color(0xFF38BDF8).withOpacity(0.32 * t),
                const Color(0xFF818CF8).withOpacity(0.45 * t),
                const Color(0xFFF472B6).withOpacity(0.30 * t),
              ],
            ).createShader(
              Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
            ),
        );
      }
    } else {
      const start = math.pi * 1.00;
      const totalSpan = -math.pi * 0.96;
      final span = totalSpan * t;
      if (span.abs() > 0.04) {
        final path = _ellipticalBand(
          rx: rx,
          ry: ry,
          startAngle: start,
          sweepAngle: span,
          startWidth: s * 0.005,
          endWidth: s * 0.022,
          steps: 42,
        );
        final bounds = Rect.fromCenter(
          center: Offset.zero,
          width: rx * 2.1,
          height: ry * 2.4,
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFF22D3EE).withOpacity(0.30 * t)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.014),
        );
        canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: <Color>[
                const Color(0x00818CF8),
                const Color(0xFF38BDF8).withOpacity(0.88 * t),
                const Color(0xFFFFFFFF).withOpacity(0.98 * t),
                const Color(0xFFFDE68A).withOpacity(0.96 * t),
              ],
              stops: const <double>[0.0, 0.34, 0.76, 1.0],
            ).createShader(bounds),
        );

        // 彗星前端高光星点
        final headAngle = start + span;
        final headPos = Offset(rx * math.cos(headAngle), ry * math.sin(headAngle));
        final headR = s * 0.026 * t;
        canvas.drawCircle(
          headPos,
          headR,
          Paint()
            ..shader = RadialGradient(
              colors: <Color>[
                Colors.white.withOpacity(t),
                const Color(0xFF67E8F9).withOpacity(0.72 * t),
                const Color(0x0067E8F9),
              ],
              stops: const <double>[0.0, 0.44, 1.0],
            ).createShader(Rect.fromCircle(center: headPos, radius: headR)),
        );
      }
    }

    canvas.restore();
  }

  Path _ellipticalBand({
    required double rx,
    required double ry,
    required double startAngle,
    required double sweepAngle,
    required double startWidth,
    required double endWidth,
    required int steps,
  }) {
    final outer = <Offset>[];
    final inner = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final a = startAngle + sweepAngle * u;
      final cosA = math.cos(a);
      final sinA = math.sin(a);
      final px = rx * cosA;
      final py = ry * sinA;
      var nx = cosA / rx;
      var ny = sinA / ry;
      final len = math.sqrt(nx * nx + ny * ny);
      if (len > 1e-6) {
        nx /= len;
        ny /= len;
      }
      final envelope = math.sin(math.pow(u, 0.85) * math.pi * 0.92);
      final w = startWidth + (endWidth - startWidth) * envelope.clamp(0.0, 1.0);
      outer.add(Offset(px + nx * w * 0.5, py + ny * w * 0.5));
      inner.add(Offset(px - nx * w * 0.5, py - ny * w * 0.5));
    }
    final path = Path()..moveTo(outer.first.dx, outer.first.dy);
    for (var i = 1; i < outer.length; i++) {
      path.lineTo(outer[i].dx, outer[i].dy);
    }
    for (var i = inner.length - 1; i >= 0; i--) {
      path.lineTo(inner[i].dx, inner[i].dy);
    }
    return path..close();
  }

  /// 中心八切面超新星：白金星核 + 冰青/柔紫水晶明暗切面，极具珠宝雕塑感。
  void _paintSupernovaStar(
    Canvas canvas,
    Offset center,
    double s,
    double t,
    double pop,
  ) {
    final r = s * 0.215 * (0.16 + 0.84 * pop);
    final spin = -0.60 * (1.0 - t);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(spin);

    // 外层星辉晕（同色 0 alpha 收尾，避免灰边）
    final haloR = r * 1.48;
    canvas.drawCircle(
      Offset.zero,
      haloR,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withOpacity(0.56 * t),
            const Color(0xFF67E8F9).withOpacity(0.26 * t),
            const Color(0xFFF472B6).withOpacity(0.10 * t),
            const Color(0x00F472B6),
          ],
          stops: const <double>[0.0, 0.36, 0.68, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: haloR)),
    );

    final starPath = _sparkle(Offset.zero, r, waist: 0.22);
    canvas.drawPath(
      starPath.shift(Offset(0, s * 0.012)),
      Paint()
        ..color = const Color(0xFF0B102E).withOpacity(0.38 * t)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.016),
    );

    // 主体纯白珍珠渐变
    canvas.drawPath(
      starPath,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withOpacity(t),
            const Color(0xFFF8FAFC).withOpacity(t),
            const Color(0xFFE0F2FE).withOpacity(t),
          ],
          stops: const <double>[0.0, 0.56, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );

    // 四象限水晶切面
    final w = r * 0.22;
    void drawFacet(Offset a, Offset ctrl, Offset b, Color color) {
      final p = Path()
        ..moveTo(0, 0)
        ..lineTo(a.dx, a.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy)
        ..close();
      canvas.drawPath(p, Paint()..color = color);
    }

    drawFacet(Offset(0, -r), Offset(w, -w), Offset(r, 0),
        const Color(0xFF67E8F9).withOpacity(0.22 * t));
    drawFacet(Offset(r, 0), Offset(w, w), Offset(0, r),
        const Color(0xFF6366F1).withOpacity(0.28 * t));
    drawFacet(Offset(0, r), Offset(-w, w), Offset(-r, 0),
        const Color(0xFFF472B6).withOpacity(0.22 * t));
    drawFacet(Offset(-r, 0), Offset(-w, -w), Offset(0, -r),
        Colors.white.withOpacity(0.55 * t));

    // 香槟金炽白星核
    final coreR = r * 0.36;
    canvas.drawCircle(
      Offset.zero,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withOpacity(t),
            const Color(0xFFFEF08A).withOpacity(0.62 * t),
            const Color(0x00FEF08A),
          ],
          stops: const <double>[0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: coreR)),
    );

    canvas.restore();
  }

  void _paintCompanionStar(
    Canvas canvas,
    Offset center,
    double r,
    double alpha, {
    required Color coreTint,
    required Color edgeColor,
    required Color haloColor,
  }) {
    if (r <= 0.1 || alpha <= 0.01) return;

    final haloR = r * 2.1;
    canvas.drawCircle(
      center,
      haloR,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            haloColor.withOpacity(0.45 * alpha),
            haloColor.withOpacity(0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: haloR)),
    );

    final path = _sparkle(center, r, waist: 0.25);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withOpacity(alpha),
            coreTint.withOpacity(alpha),
            edgeColor.withOpacity(alpha),
          ],
          stops: const <double>[0.0, 0.46, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  Path _sparkle(Offset c, double r, {double waist = 0.24}) {
    final w = r * waist;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + w, c.dy - w, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + w, c.dy + w, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - w, c.dy + w, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - w, c.dy - w, c.dx, c.dy - r)
      ..close();
  }

  @override
  bool shouldRepaint(covariant _CelestialAperturePainter oldDelegate) =>
      oldDelegate.withBackground != withBackground ||
      oldDelegate.flight != flight ||
      oldDelegate.onDark != onDark ||
      oldDelegate.shimmer != shimmer;
}
