import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'particles.dart' show ExpiringFx;

/// ===================================================================
/// v0.18.3：向日葵「收小金币」特效
/// ===================================================================
///
/// 答对时，场上每株向日葵会在花盘上方冒出一小串金色硬币：
/// 先弹起 → 一边上浮一边左右轻摆 → 旋转（用椭圆宽度模拟）→ 淡出。
///
/// 设计要点：
///  · 尺寸小（半径 8~11px），是「钱币」而不是「烟花」，不抢战场画面；
///  · 数量少（默认 3 枚/株），向日葵多时也只是几串小金币；
///  · 与 v0.18.2 的 40% 强度基准一致，不做额外放大。
/// v0.18.5：金币整体尺寸（半径、光晕、描边、方孔、高光同比）的缩放系数。
/// 需求「金币缩小 50%」→ 0.5。想再调只改这一个数。
const double kCoinSizeScale = 0.5;

class CoinPopFx extends PositionComponent with ExpiringFx {
  CoinPopFx({
    required Vector2 at,
    int count = 3,
    this.life = 0.72,
    math.Random? random,
  })  : _rnd = random ?? math.Random(),
        super(
          position: Vector2.zero(),
          // 局部坐标即世界坐标，给一个足够大的尺寸避免被裁剪
          size: Vector2(at.x + 300, at.y + 300),
          priority: 90,
        ) {
    // v0.18.3：起跳点分散开（原来 3 枚从同一点冒，挤成一坨看不清）
    for (int i = 0; i < count; i++) {
      final slot = i - (count - 1) / 2; // -1 / 0 / +1 ...
      _coins.add(_Coin(
        origin: at.clone() +
            Vector2(slot * 20.0 + (_rnd.nextDouble() - 0.5) * 8, -_rnd.nextDouble() * 10),
        delay: i * 0.09,
        swing: slot * 12 + (_rnd.nextDouble() - 0.5) * 22,
        rise: 54 + _rnd.nextDouble() * 32,
        radius: (12 + _rnd.nextDouble() * 4) * kCoinSizeScale,
        phase: _rnd.nextDouble() * math.pi * 2,
      ));
    }
  }

  final double life;
  final math.Random _rnd;
  final List<_Coin> _coins = [];
  double _t = 0;

  @override
  void update(double dt) {
    _t += dt;
    if (_t >= life) fxExpired = true;
  }

  @override
  void render(Canvas canvas) {
    for (final c in _coins) {
      final raw = (_t - c.delay) / (life - c.delay);
      if (raw <= 0) continue;
      final p = raw.clamp(0.0, 1.0);

      // 上浮：先快后慢（ease-out），左右轻微摆动
      final ease = 1 - (1 - p) * (1 - p);
      final x = c.origin.x + c.swing * p + math.sin(p * 7 + c.phase) * 5;
      final y = c.origin.y - c.rise * ease;

      // 前 15% 弹出放大，最后 30% 淡出
      final popIn = (p / 0.15).clamp(0.0, 1.0);
      final alpha = (p < 0.7 ? 1.0 : (1 - (p - 0.7) / 0.3)).clamp(0.0, 1.0);
      if (alpha <= 0) continue;

      // 旋转：宽度按 cos 变化，看起来像硬币在翻面
      final spin = 0.3 + 0.7 * math.cos(_t * 11 + c.phase).abs();
      final r = c.radius * popIn;
      final center = Offset(x, y);

      // 光晕（很淡，避免像发光球）
      canvas.drawCircle(
        center,
        r * 1.9,
        Paint()..color = const Color(0xFFFFD54F).withOpacity(0.18 * alpha),
      );

      // 币身
      final body = Rect.fromCenter(
        center: center,
        width: r * 2 * spin,
        height: r * 2,
      );
      canvas.drawOval(body, Paint()..color = const Color(0xFFF7C33C).withOpacity(alpha));
      // 外圈（加深轮廓，压在草地上也看得清）
      canvas.drawOval(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          // v0.18.5：描边最小宽度也随尺寸缩放（缩小到 50% 后不再显得粗笨）
          ..strokeWidth = math.max(1.2 * kCoinSizeScale, r * 0.28)
          ..color = const Color(0xFFB8791A).withOpacity(alpha),
      );
      // 中间方孔（古钱币的辨识符号）
      if (spin > 0.55) {
        final h = r * 0.52 * spin;
        canvas.drawRect(
          Rect.fromCenter(center: center, width: h, height: h),
          Paint()..color = const Color(0xFFB8791A).withOpacity(0.85 * alpha),
        );
      }
      // 高光
      canvas.drawCircle(
        center.translate(-r * 0.3, -r * 0.34),
        r * 0.24 * spin + 0.6 * kCoinSizeScale,
        Paint()..color = Colors.white.withOpacity(0.85 * alpha),
      );
    }
  }
}

class _Coin {
  _Coin({
    required this.origin,
    required this.delay,
    required this.swing,
    required this.rise,
    required this.radius,
    required this.phase,
  });

  final Vector2 origin;
  final double delay;
  final double swing;
  final double rise;
  final double radius;
  final double phase;
}
