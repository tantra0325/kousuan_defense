import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'zombie.dart'; // DamageSource / Zombie 类型

/// ===================================================================
/// 扩展包 E：三种特殊投射物
/// ===================================================================
///
/// 与普通 [Bullet] 的区别：不走直线 / 不按行结算 ——
///  · 回旋镖：飞到屏幕右端后折返，同一只僵尸去程回程各吃 1 次
///  · 追踪弹：自动锁定目标（可跨行），目标死了自动换最近的
///  · 石块：抛物线砸向固定落点（投石车僵尸专用）
///
/// 移动都在自身 update 里做；命中判定与伤害结算由主控每帧调用
/// （与 [Bullet] 同一套「只标记、安全时机改树」的约束）。

/// 🍌 香蕉回旋镖：去程向右飞到屏幕右端 → 折返飞回植物处消失。
/// 去程 / 回程各自记录已命中的僵尸（同一只最多吃 2 次）。
class BoomerangProjectile extends PositionComponent {
  BoomerangProjectile({
    required Vector2 from,
    required this.row,
    required this.damage,
    required this.speed,
    required this.returnX, // 折返回到植物处消失
    required this.limitX, // 屏幕右端
  }) : super(
          position: from.clone(),
          size: Vector2.all(26),
          anchor: Anchor.center,
          priority: 60,
        ) {
    _spinPhase = 0;
  }

  final int row;
  final double damage;
  final double speed;
  final double returnX;
  final double limitX;

  /// 飞行阶段：+1 去程、-1 回程
  int direction = 1;

  /// 已飞回出发点 → 由主控回收
  bool expired = false;

  /// 去程 / 回程已命中的僵尸（各最多 1 次）
  final Set<Zombie> hitOut = {};
  final Set<Zombie> hitBack = {};

  /// 当前阶段是否已打过这只僵尸
  bool alreadyHit(Zombie z) =>
      direction > 0 ? hitOut.contains(z) : hitBack.contains(z);

  void markHit(Zombie z) => (direction > 0 ? hitOut : hitBack).add(z);

  double _spinPhase = 0;

  @override
  void update(double dt) {
    _spinPhase += dt * 14; // 旋转（视觉）
    position.x += speed * direction * dt;
    if (direction > 0 && position.x >= limitX) {
      direction = -1; // 到右端折返
    } else if (direction < 0 && position.x <= returnX) {
      expired = true; // 飞回植物处：消失（回程没目标就不伤害）
    }
  }

  @override
  void render(Canvas canvas) {
    canvas.save();
    canvas.translate(size.x / 2, size.y / 2);
    canvas.rotate(_spinPhase);
    // 弯月形香蕉
    final banana = Path()
      ..moveTo(-11, 0)
      ..quadraticBezierTo(0, 10, 11, -2)
      ..quadraticBezierTo(0, 4, -11, 0);
    canvas.drawPath(banana, Paint()..color = const Color(0xFFFFD24A));
    canvas.drawPath(
      banana,
      Paint()
        ..color = const Color(0xFFD8A412)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.restore();
  }
}

/// 🎯 导向蓟追踪弹：必定命中 —— 目标死亡自动切换最近目标；全场无目标则消散。
class ThistleBullet extends PositionComponent {
  ThistleBullet({
    required Vector2 from,
    required this.damage,
    this.target,
    required this.findNearestTarget, // 目标死亡 / 为空时找最近的新目标
  }) : super(
          position: from.clone(),
          size: Vector2.all(18),
          anchor: Anchor.center,
          priority: 60,
        );

  final double damage;
  Zombie? target;
  final Zombie? Function(ThistleBullet bullet) findNearestTarget;

  bool expired = false;
  static const double speed = 460; // px/s
  static const double hitRadius = 22;

  @override
  void update(double dt) {
    if (expired) return; // 已到达 / 已消散：等主控结算并回收，不再移动
    // 目标没了（被打死 / 被吹飞）→ 换最近的目标；全场没目标 → 消散
    if (target == null || target!.isDead) {
      target = findNearestTarget(this);
      if (target == null) {
        expired = true;
        return;
      }
    }
    final t = target!;
    final to = Vector2(t.position.x, t.position.y - t.size.y * 0.1) - position;
    final dist = to.length;
    if (dist <= hitRadius) {
      // 必中：命中回调由主控在判定阶段统一做（见 battle_game）
      expired = true;
      hitReached = true;
      return;
    }
    position.add(to.normalized() * (speed * dt));
  }

  /// 本帧是否到达命中点（主控据此结算伤害）
  bool hitReached = false;

  @override
  void render(Canvas canvas) {
    final c = Offset(size.x / 2, size.y / 2);
    // 紫色蓟弹 + 瞄准光环
    canvas.drawCircle(c, size.x * 0.7,
        Paint()..color = const Color(0xFFB667C9).withOpacity(0.25));
    canvas.drawCircle(
        c, size.x * 0.4, Paint()..color = const Color(0xFFB667C9));
    canvas.drawCircle(
      c,
      size.x * 0.4,
      Paint()
        ..color = Colors.white.withOpacity(0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }
}

/// 🚗 投石车石块：抛物线飞向固定落点，落地对植物造成伤害。
/// 飞行全程在落点画椭圆阴影，让玩家看得见「要砸哪里」。
class CatapultRock extends PositionComponent {
  CatapultRock({
    required Vector2 from,
    required this.target,
    required this.flightSeconds,
    required this.onLand, // 落地回调（主控结算植物伤害）
  }) : super(
          position: from.clone(),
          size: Vector2.all(22),
          anchor: Anchor.center,
          priority: 55,
        ) {
    _start = from.clone();
    _t = 0;
  }

  final Vector2 target; // 落点（植物位置，投出时锁定）
  final double flightSeconds;
  final void Function(CatapultRock rock) onLand;

  late final Vector2 _start;
  double _t = 0;
  bool landed = false;
  double get progress => (_t / flightSeconds).clamp(0.0, 1.0);

  /// 当前地面投影（阴影位置 = 抛物线在地面上的落点插值）
  Vector2 get groundPos => _start + (target - _start) * progress;

  @override
  void update(double dt) {
    _t += dt;
    final p = progress;
    // 水平线性推进，竖直叠加抛物线弧度
    final gx = _start.x + (target.x - _start.x) * p;
    final gy = _start.y + (target.y - _start.y) * p;
    final arc = math.sin(p * math.pi) * 130; // 弧顶高度
    position.setValues(gx, gy - arc);
    if (_t >= flightSeconds) {
      landed = true; // 落地：由主控结算并回收
      onLand(this);
    }
  }

  @override
  void render(Canvas canvas) {
    final c = Offset(size.x / 2, size.y / 2);
    // 落点阴影（画在本体下面）
    final ground = groundPos - position; // 相对偏移
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.x / 2 + ground.x, size.y / 2 + ground.y + 6),
        width: 26 * (0.5 + progress * 0.5),
        height: 10 * (0.5 + progress * 0.5),
      ),
      Paint()..color = Colors.black.withOpacity(0.22),
    );
    // 石块本体
    canvas.drawCircle(
        c, size.x * 0.42, Paint()..color = const Color(0xFF8C8C8C));
    canvas.drawCircle(
      c.translate(-3, -3),
      size.x * 0.16,
      Paint()..color = const Color(0xFFB5B5B5),
    );
  }
}
