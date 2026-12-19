import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'particles.dart' show ExpiringFx;

/// ===================================================================
/// v0.18.0：植物专属攻击特效
/// ===================================================================
///
/// 问题：之前所有植物的战斗反馈都是「同一种小圆点迸溅 + 伤害数字」，
/// 孩子看不出是谁在打、打到了哪里，也说不出各植物的区别。
///
/// 这里为每种攻击方式做**形状不同、颜色不同、方向不同**的大尺寸特效，
/// 全部由 [PlantAttackFx] 一个组件按 [FxStyle] 参数化绘制：
///  · [FxStyle.slash]     整行横扫（辣椒 / 仙人掌穿透）→ 横向光刃
///  · [FxStyle.column]    本行纵向冲击（豌豆类）→ 从植物到目标的弹道拖尾
///  · [FxStyle.burst]     范围爆开（葡萄 / 孢子）→ 扩散圆环 + 放射线
///  · [FxStyle.gust]      吹风（三叶草）→ 横向气流条纹
///  · [FxStyle.pin]       定身（玉米黄油）→ 头顶下砸的黄油块 + 星星
///  · [FxStyle.pierce]    追踪命中（蓟）→ 瞄准十字 + 冲击环
///
/// 生命周期结束只置 [fxExpired]，回收交给战场统一处理（同粒子池约定）。
enum FxStyle { slash, column, burst, gust, pin, pierce }

/// v0.18.2：v0.18.0 新增特效的**全局强度系数**（相对最初版本 100%）。
/// 用户反馈「整体太强」，把这里从 1.0 调到 0.4 即可整体压到 40%，
/// 效果：线宽 / 半径 / 光点尺寸 / 各种透明度 / 持续时间同比缩短，
/// 但形状、颜色、方向保持不变（仍然一眼能分辨谁在打）。
const double kAttackFxStrength = 0.4;

class PlantAttackFx extends PositionComponent with ExpiringFx {
  PlantAttackFx({
    required this.style,
    required Vector2 from,
    required Vector2 to,
    required this.color,
    this.secondary,
    double life = 0.42,
    this.thickness = 1.0,
    double ringRadius = 56,
    this.strength = 1.0,
  })  : life = life * kAttackFxStrength,
        ringRadius = ringRadius * kAttackFxStrength,
        _from = from.clone(),
        _to = to.clone(),
        super(
          position: Vector2.zero(),
          // 铺满整块战场：局部坐标直接用世界坐标，避免锚点换算
          size: Vector2(
            math.max(from.x, to.x) + 200,
            math.max(from.y, to.y) + 200,
          ),
          priority: 88,
        );

  final FxStyle style;
  final Color color;
  final Color? secondary;

  /// v0.18.2：持续时间与尺寸统一乘 [kAttackFxStrength]（40%）。
  final double life;
  /// v0.18.0：线宽倍率（不是 PositionComponent.size.width，故重命名为 thickness）
  final double thickness;
  /// v0.18.2：半径也按强度系数缩放（爆环 / 准星不再铺满半个屏）
  final double ringRadius;

  /// v0.18.3：单个特效的强度倍数（在全局 [kAttackFxStrength] 之上再乘）。
  /// 目前只给辣椒用：火焰比其他特效更醒目（1.3 = 加深 30%）。
  final double strength;
  final Vector2 _from;
  final Vector2 _to;
  double _t = 0;

  @override
  void update(double dt) {
    _t += dt;
    if (_t >= life) fxExpired = true; // 只标记，回收交给战场
  }

  double get _k => (1 - _t / life).clamp(0.0, 1.0);

  /// 0→1 的推进进度（用于扩散类特效）
  double get _p => (_t / life).clamp(0.0, 1.0);

  @override
  void render(Canvas canvas) {
    // v0.18.2：k = 淡出进度 × 全局强度系数 → 一处调参即可整体压强度，
    // 各 _renderXxx 里的尺寸/透明度都乘 k，不必逐个改数字。
    final k = (_k * kAttackFxStrength * strength).clamp(0.0, 1.0);
    if (k <= 0) return;
    switch (style) {
      case FxStyle.slash:
        _renderSlash(canvas, k);
      case FxStyle.column:
        _renderBeam(canvas, k);
      case FxStyle.burst:
        _renderBurst(canvas, k);
      case FxStyle.gust:
        _renderGust(canvas, k);
      case FxStyle.pin:
        _renderPin(canvas, k);
      case FxStyle.pierce:
        _renderPierce(canvas, k);
    }
  }

  /// 光刃：沿整行铺开的一条横向渐隐光带 + 两端尖头
  void _renderSlash(Canvas canvas, double k) {
    final y = _to.y;
    final r = Rect.fromLTRB(_from.x, y - 22 * thickness, _to.x, y + 22 * thickness);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          color.withOpacity(0.0),
          color.withOpacity(0.85 * k),
          (secondary ?? color).withOpacity(0.95 * k),
          color.withOpacity(0.0),
        ],
        stops: const [0.0, 0.25, 0.72, 1.0],
      ).createShader(r);
    final h = 22.0 * thickness *  (0.55 + 0.45 * k);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(_from.x, y - h, _to.x, y + h),
        Radius.circular(h),
      ),
      paint,
    );
    // 白色亮芯：让光刃"发光"
    canvas.drawLine(
      Offset(_from.x, y),
      Offset(_to.x, y),
      Paint()
        ..strokeWidth = 5 * thickness *  k
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withOpacity(0.75 * k),
    );
    // 前端火花
    for (int i = 0; i < 4; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      canvas.drawCircle(
        Offset(_to.x, y) + Offset(math.cos(a), math.sin(a)) * (30 + 26 * _p),
        6 * k,
        Paint()..color = color.withOpacity(0.85 * k),
      );
    }
  }

  /// 弹道拖尾：从植物到命中点的一条细光带 + 轻量命中闪光。
  /// v0.18.1：整体弱化——原来是四层粗光柱（30/22/12/5 宽），
  /// 每次答对都刷一条，屏幕太吵；现在改成细线 + 低透明度，
  /// 保留「打了这一行」的方向感，但不再盖过战场和题目。
  void _renderBeam(Canvas canvas, double k) {
    final dir = _to - _from;
    final len = dir.length;
    if (len < 1) return;
    final unit = dir / len;
    // 尾迹只保留一小段（原来一直铺到植物身上，很抢眼）
    final tail = _from + unit * (len * (1 - _p) * 0.4);
    final path = Path()
      ..moveTo(tail.x, tail.y)
      ..lineTo(_to.x, _to.y);
    final hi = secondary ?? Colors.white;
    // 1) 深色外沿：只作轮廓，不抢色
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 15 * thickness * k
        ..color = const Color(0xFF23331A).withOpacity(0.18 * k),
    );
    // 2) 主体色（降饱和、半透明）
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 9 * thickness * k
        ..color = color.withOpacity(0.62 * k),
    );
    // 3) 白色细芯：一点点高光即可
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.4 * thickness * k
        ..color = hi.withOpacity(0.7 * k),
    );
    // 枪口小闪光（原来是一个大光球）
    canvas.drawCircle(
      Offset(_from.x, _from.y),
      (10 * thickness) * k,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withOpacity(0.7 * k),
          color.withOpacity(0.35 * k),
          color.withOpacity(0.0),
        ]).createShader(Rect.fromCircle(
            center: Offset(_from.x, _from.y),
            radius: (10 * thickness).clamp(1.0, 200.0))),
    );
    // 命中点：小十字闪光，不再画放射长线和白球
    final cc = Offset(_to.x, _to.y);
    final arm = 12 + 10 * _p;
    final hitPaint = Paint()
      ..strokeWidth = 3.4 * k
      ..strokeCap = StrokeCap.round
      ..color = hi.withOpacity((1 - _p) * 0.8 * k);
    canvas.drawLine(cc + Offset(-arm, 0), cc + Offset(arm, 0), hitPaint);
    canvas.drawLine(cc + Offset(0, -arm), cc + Offset(0, arm), hitPaint);
  }

  /// 范围爆开：扩散圆环 ×2（错开相位）+ 放射光点
  void _renderBurst(Canvas canvas, double k) {
    // v0.18.0：实心爆芯（只画圆环太淡，远处几乎看不见）
    final core = ringRadius * (0.55 - 0.25 * _p) * thickness;
    canvas.drawCircle(
      Offset(_to.x, _to.y),
      core.clamp(0.0, 400.0),
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withOpacity(0.85 * k),
          color.withOpacity(0.55 * k),
          color.withOpacity(0.0),
        ]).createShader(Rect.fromCircle(
            center: Offset(_to.x, _to.y), radius: core.clamp(1.0, 400.0))),
    );
    for (int i = 0; i < 2; i++) {
      final p = ((_p + i * 0.35) % 1.0);
      final rr = ringRadius * (0.25 + p * 0.95) * thickness;
      canvas.drawCircle(
        Offset(_to.x, _to.y),
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (20 * (1 - p)).clamp(2.0, 20.0)
          ..color = (i == 0 ? color : (secondary ?? color))
              .withOpacity((1 - p) * 0.95 * k),
      );
    }
    for (int i = 0; i < 8; i++) {
      final a = i * math.pi / 4 + _p * 0.6;
      final d = ringRadius * (0.35 + _p * 0.8) * thickness;
      canvas.drawCircle(
        Offset(_to.x + math.cos(a) * d, _to.y + math.sin(a) * d),
        11 * k,
        Paint()..color = color,
      );
      // 放射小尖刺，让爆开更有"炸"的感觉
      canvas.drawLine(
        Offset(_to.x + math.cos(a) * d, _to.y + math.sin(a) * d),
        Offset(_to.x + math.cos(a) * (d + 20), _to.y + math.sin(a) * (d + 20)),
        Paint()
          ..strokeWidth = 5 * k
          ..strokeCap = StrokeCap.round
          ..color = (secondary ?? color).withOpacity(0.9 * k),
      );
    }
  }

  /// 气流：3~4 条横向流线向右推进并逐条错开
  void _renderGust(Canvas canvas, double k) {
    final y = _to.y;
    final left = _from.x;
    final right = _to.x;
    // v0.18.0：6 条粗流线 + 竖向偏移更大（原来 4 条细线在草地上几乎看不出）
    for (int i = 0; i < 6; i++) {
      final off = (i - 2.5) * 26 * thickness;
      final phase = ((_p + i * 0.13) % 1.0);
      final x0 = left + (right - left) * phase * 0.35;
      final x1 = x0 + (right - left) * 0.66;
      // 深色底 → 亮芯：草地上也清晰
      canvas.drawLine(
        Offset(x0, y + off),
        Offset(x1, y + off),
        Paint()
          ..strokeWidth = (26 - i * 2.0) * k
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF20301A).withOpacity(0.42 * k),
      );
      final paint = Paint()
        ..strokeWidth = (20 - i * 1.8) * k
        ..strokeCap = StrokeCap.round;
      paint.shader = LinearGradient(colors: [
        Colors.white.withOpacity(0.0),
        Colors.white.withOpacity(0.98 * k),
        color.withOpacity(0.98 * k),
        Colors.white.withOpacity(0.0),
      ]).createShader(Rect.fromLTRB(x0, y + off - 14, x1, y + off + 14));
      canvas.drawLine(Offset(x0, y + off), Offset(x1, y + off), paint);
      // 流线前端的小旋涡，强调"风在推"
      canvas.drawCircle(
        Offset(x1, y + off),
        (9 - i * 0.6) * k,
        Paint()..color = Colors.white.withOpacity(0.9 * k),
      );
    }
  }

  /// 定身：目标头顶落下黄色黄油块 + 头顶旋转星星
  void _renderPin(Canvas canvas, double k) {
    final cx = _to.x;
    final dropY = _to.y - 62 + 62 * (1 - _p * 2).clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(cx, dropY), width: 62 * thickness, height: 44 * thickness),
        const Radius.circular(8),
      ),
      Paint()..color = color,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(cx, dropY), width: 62 * thickness, height: 44 * thickness),
        const Radius.circular(8),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = const Color(0xFFFFF176).withOpacity(k),
    );
    // v0.18.0：落点冲击环（黄油砸到的"咚"感）
    canvas.drawCircle(
      Offset(cx, _to.y + 10),
      (26 + 62 * _p) * thickness,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (16 * (1 - _p)).clamp(2.0, 16.0)
        ..color = const Color(0xFFFFB300).withOpacity((1 - _p) * 0.9 * k),
    );
    // 头顶绕圈星星（被晕住的感觉）
    final headY = _to.y - 66;
    for (int i = 0; i < 4; i++) {
      final a = _t * 7 + i * math.pi * 2 / 4;
      canvas.drawCircle(
        Offset(cx + math.cos(a) * 40, headY + math.sin(a) * 14),
        10 * k,
        Paint()..color = const Color(0xFFFFD54F).withOpacity(0.95 * k),
      );
    }
  }

  /// 追踪命中：先是一圈瞄准十字，然后是冲击环
  void _renderPierce(Canvas canvas, double k) {
    final c = Offset(_to.x, _to.y);
    final p = _p;
    // v0.18.0：命中射线（从发射点一口气追到目标，视觉上「锁定 → 命中」）
    final beam = Paint()
      ..strokeWidth = 16 * thickness * (1 - p * 0.6)
      ..strokeCap = StrokeCap.round
      ..color = color.withOpacity(0.55 * k);
    canvas.drawLine(Offset(_from.x, _from.y), c, beam);
    final beamCore = Paint()
      ..strokeWidth = 6 * thickness * k
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withOpacity(0.85 * k);
    canvas.drawLine(Offset(_from.x, _from.y), c, beamCore);
    // 十字准星
    final arm = 52 * (1 - p) + 18;
    final cross = Paint()
      ..strokeWidth = 8 * k
      ..strokeCap = StrokeCap.round
      ..color = (secondary ?? color).withOpacity(0.95 * k);
    canvas.drawLine(c + Offset(-arm, 0), c + Offset(arm, 0), cross);
    canvas.drawLine(c + Offset(0, -arm), c + Offset(0, arm), cross);
    canvas.drawCircle(
      c,
      arm,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * k
        ..color = color.withOpacity(0.9 * k),
    );
    // 中心实心闪光
    canvas.drawCircle(
      c,
      (18 * (1 - p) + 6) * thickness,
      Paint()..color = Colors.white.withOpacity(0.95 * k),
    );
    // 冲击环
    final rr = 20 + ringRadius * 1.8 * p;
    canvas.drawCircle(
      c,
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (14 * (1 - p)).clamp(1.0, 14.0)
        ..color = color.withOpacity((1 - p) * 0.95 * k),
    );
  }
}
