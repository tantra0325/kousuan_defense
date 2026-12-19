import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'battle_grid.dart';

/// ===================================================================
/// 粒子特效模块
/// ===================================================================
///
/// 阶段 1 提供两种最基础的反馈：命中迸溅、死亡消散。
/// 所有粒子共用一个组件池（`ParticleBurst`），生命周期结束自动移除，
/// 不会无限增长（满足「无内存泄漏」要求）。
/// 阶段 4B：所有「到期能自毁」的特效都混入它。
/// 特效在自己的 update 里只把 [fxExpired] 置位，绝不直接 removeFromParent——
/// headless（游戏未挂树）时 Flame 的移除会退化为同步 children.remove，
/// 在 updateTree 遍历中会抛 Concurrent modification。回收统一由外部完成。
mixin ExpiringFx {
  bool fxExpired = false;
}

/// v0.18.2：v0.18.0 新增的「命中粒子 / 命中火花」也用这个系数弱化（40%）。
/// 超出 1.0 时不做放大，避免误调，故上限截断。
const double kHitFxScale = 0.4;

class ParticleBurst extends PositionComponent with ExpiringFx {
  ParticleBurst({
    required Vector2 origin,
    required Color color,
    int count = 12,
    double spread = 240,
    double life = 0.55,
    List<double> sizeRange = const [3.0, 7.0],
    bool hitStyle = false,
    bool star = false,
    // 阶段 4A：true = 小方块消散（僵尸死亡用），false = 圆点
    this.square = false,
    math.Random? random,
  })  : life = hitStyle ? life * kHitFxScale : life,
        sizeRange = hitStyle
            ? [
                sizeRange[0] * kHitFxScale,
                sizeRange[1] * kHitFxScale,
              ]
            : sizeRange,
        _rnd = random ?? math.Random(),
        super(position: origin.clone(), priority: 80) {
    // v0.18.2：命中类粒子整体弱化到 40%（数量、速度、大小、持续时间同比缩小）
    if (hitStyle) {
      count = (count * kHitFxScale).ceil();
      spread = spread * kHitFxScale;
    }
    for (int i = 0; i < count; i++) {
      final angle = _rnd.nextDouble() * math.pi * 2;
      final speed = spread * (0.35 + _rnd.nextDouble() * 0.65);
      _particles.add(_Particle(
        velocity: Vector2(
            math.cos(angle) * speed, math.sin(angle) * speed * 0.8 + 60),
        radius:
            sizeRange[0] + _rnd.nextDouble() * (sizeRange[1] - sizeRange[0]),
        color: color,
        star: star,
        rot: _rnd.nextDouble() * math.pi,
      ));
    }
  }

  final double life;
  final List<double> sizeRange;
  final bool square;
  final math.Random _rnd;

  /// 当前这组特效包含的粒子个数（阶段 4A 粒子上限统计用）
  int get particleCount => _particles.length;
  final List<_Particle> _particles = [];
  double _t = 0;

  @override
  void update(double dt) {
    _t += dt;
    for (final p in _particles) {
      p.velocity.y += 620 * dt; // 重力
      p.velocity *= 0.97; // 空气阻力
      p.pos += Offset(p.velocity.x * dt, p.velocity.y * dt);
      p.rot += dt * 6;
    }
    if (_t >= life) fxExpired = true; // 阶段 4B：只标记，回收交给外部统一做
  }

  @override
  void render(Canvas canvas) {
    final opacity = (1 - _t / life).clamp(0.0, 1.0);
    for (final p in _particles) {
      final paint = Paint()..color = p.color.withOpacity(opacity);
      if (p.star) {
        _drawStar(canvas, p.pos, p.radius, p.rot, paint);
      } else if (square) {
        // 阶段 4A：小方块向四周散开后淡出
        final half = p.radius * (0.6 + opacity * 0.4);
        canvas.save();
        canvas.translate(p.pos.dx, p.pos.dy);
        canvas.rotate(p.rot);
        canvas.drawRect(
            Rect.fromCenter(
                center: Offset.zero, width: half * 2, height: half * 2),
            paint);
        canvas.restore();
      } else {
        canvas.drawCircle(p.pos, p.radius * (0.6 + opacity * 0.4), paint);
      }
    }
  }

  static void _drawStar(
      Canvas canvas, Offset c, double r, double rot, Paint paint) {
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final rr = i.isEven ? r : r * 0.45;
      final a = rot + i * math.pi / 5;
      final pt = Offset(c.dx + math.cos(a) * rr, c.dy + math.sin(a) * rr);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
  }
}

class _Particle {
  _Particle({
    required this.velocity,
    required this.radius,
    required this.color,
    required this.star,
    required this.rot,
  });

  Vector2 velocity;
  final double radius;
  final Color color;
  final bool star;
  double rot;
  Offset pos = Offset.zero;
}

/// 战斗场景的全屏震动（答对时轻微抖一下）
class ScreenShake {
  double _power = 0;

  void shake([double power = 5]) => _power = math.max(_power, power);

  Offset get offset {
    if (_power <= 0.05) return Offset.zero;
    final r = math.Random();
    return Offset(
      (r.nextDouble() - 0.5) * _power,
      (r.nextDouble() - 0.5) * _power,
    );
  }

  void update(double dt) {
    if (_power > 0) _power = math.max(0, _power - dt * 22);
  }
}

/// 便捷构造：命中 / 死亡 / 答对星星
class Effects {
  static ParticleBurst hit(Vector2 at, Color color) => ParticleBurst(
        origin: at,
        color: color,
        count: 7,
        spread: 170,
        life: 0.36,
        sizeRange: const [2.0, 4.5],
        hitStyle: true, // v0.18.2：按 40% 强度
      );

  static ParticleBurst death(Vector2 at) => ParticleBurst(
        origin: at,
        color: const Color(0xFF9BB58F),
        count: 16,
        spread: 260,
        life: 0.7,
        sizeRange: const [3.0, 7.5],
      );

  static ParticleBurst correctStars(Vector2 at) => ParticleBurst(
        origin: at,
        color: GamePalette.coinGold,
        count: 10,
        spread: 200,
        life: 0.8,
        sizeRange: const [4.0, 9.0],
        star: true,
      );
}
