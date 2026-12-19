import 'dart:math' as math;

import 'dart:ui' show Image;

import 'package:flame/components.dart';
import 'package:flutter/material.dart' hide Image;

import 'art_assets.dart';

/// 扩展包 A：子弹效果（不同植物的发射效果要明显不同）
///  · normal  绿豌豆        —— 圆形绿弹
///  · frozen  冰豆          —— 淡蓝 + 冰霜光环
///  · pierce  仙人掌细刺    —— 细长黄色，同行全部穿透
///  · poison  毒蘑菇孢子    —— 紫绿毒球 + 气泡
enum BulletEffect { normal, frozen, pierce, poison }

/// ===================================================================
/// 战场模块：子弹
/// ===================================================================
///
/// ★ 方向约定：僵尸从右侧进场、向左推进，植物在左侧，
///   所以子弹必须「向右」飞（+x）才能打中僵尸。
///   （早期版本朝左飞，子弹从僵尸背后溜走，永远打不到。）
///
/// 命中判定不依赖 Flame 的碰撞系统，而是由主控 [KousuanBattleGame]
/// 每帧用「行号 + 本帧位移线段」做纯数学判定。
///
/// 重要约束：子弹飞出后只「打标记」，由主控在安全时机统一摘除；
/// 组件不能在自己的 update 里 removeFromParent（会打断 Flame 的遍历）。
class Bullet extends PositionComponent {
  Bullet({
    required Vector2 from,
    required this.row,
    required this.damage, // 阶段 2 起为 double（等级 ×1.5 会出现 1.5）
    required this.speed,
    required this.onExpire,
    this.direction = 1, // +1：向右（朝僵尸），-1：向左
    this.limitX = double.infinity,
    this.radius = 11,
    this.color = const Color(0xFF8BE05F),
    // 阶段 2：寒冰射手子弹带减速标记（命中后僵尸慢 2 秒）
    this.isFrozen = false,
    // 扩展包 A：外观/命中效果（穿透、中毒…）
    this.effect = BulletEffect.normal,
  }) : super(
          position: from.clone(),
          size: Vector2.all(radius * 2),
          anchor: Anchor.center,
          priority: 60,
        );

  // ── 阶段 5：对象池改造 ─────────────────────────────────────────
  // 子弹发射频繁（每答对一题每株一发），构造/销毁开销集中在 GC 上。
  // 字段从 final 改为可写，提供 [reconfigure] 让池里的旧子弹"变"成新子弹。

  /// 飞出屏幕的回调：主控据此从逻辑列表移除并安排回收
  final void Function(Bullet bullet) onExpire;

  final double radius;

  int row = 0;
  double damage = 1;
  double speed = 0;

  /// 飞行方向：+1 向右（本作的正确方向）
  double direction = 1;

  /// 飞出这个 x 坐标即回收（一般传战场右边界）
  double limitX = double.infinity;

  Color color = const Color(0xFF8BE05F);

  /// 阶段 2：寒冰射手子弹带减速
  bool isFrozen = false;

  /// 扩展包 A：外观/命中效果（穿透、中毒…）
  BulletEffect effect = BulletEffect.normal;

  /// 穿透弹已经打过的僵尸（同一只只结算一次）
  final Set<Object> pierced = {};

  /// 是否穿透：命中后不消亡，继续向前飞
  bool get isPiercing => effect == BulletEffect.pierce;

  /// 从池里取出旧子弹后调用：重置全部飞行参数，等同于重新构造
  void reconfigure({
    required Vector2 from,
    required int row,
    required double damage,
    required double speed,
    required double limitX,
    required Color color,
    required bool isFrozen,
    BulletEffect effect = BulletEffect.normal,
  }) {
    this.row = row;
    this.damage = damage;
    this.speed = speed;
    this.limitX = limitX;
    this.color = color;
    this.isFrozen = isFrozen;
    this.effect = effect;
    pierced.clear();
    direction = 1;
    position.setFrom(from);
    size.setValues(radius * 2, radius * 2);
    consumed = false;
    _spawnDelay = 0; // 复用后仍要跳过首帧，避免"瞬移"
    _lastX = from.x;
  }

  /// 已命中 / 已飞出：立即失效，避免同一颗子弹重复结算
  bool consumed = false;

  /// 上一帧的 x 坐标：命中判定用它和当前坐标构成「本帧扫过的线段」，
  /// 避免高速子弹整帧跨过僵尸导致漏判。
  double get lastX => _lastX;
  late double _lastX = position.x;

  double _spawnDelay = 0;

  @override
  void update(double dt) {
    if (consumed) return;
    // Flame 的帧顺序是「先 update、后挂载」，新组件第一次 update 时还没
    // 进入场景。这里跳过第一次更新，让子弹总是从枪口位置出发，
    // 否则会在出现前的空档里"瞬移"一段距离。
    if (_spawnDelay <= 0) {
      _spawnDelay = 1;
      _lastX = position.x;
      return;
    }
    _lastX = position.x;
    position.x += speed * direction * dt;

    // 飞出边界：只打标记，由主控统一摘除
    final out = direction > 0 ? position.x > limitX + 30 : position.x < -30;
    if (out) {
      consumed = true;
      onExpire(this);
    }
  }

  /// v0.19.0：按弹型取原版贴图；缺失返回 null 走 Canvas 回退。
  Image? _artFor(BulletEffect e, bool frozen) {
    switch (e) {
      case BulletEffect.frozen:
        return ArtAssets.get(ArtAssets.bulletSnow);
      case BulletEffect.pierce:
        return ArtAssets.get(ArtAssets.bulletCactus);
      case BulletEffect.normal:
        return ArtAssets.get(ArtAssets.bulletPea);
      case BulletEffect.poison:
        // [占位标注] 仓库无紫色孢子贴图；用最近可用的绿色豌豆图占位。
        // 保持毒蘑菇的可辨识度靠原有 Canvas 路径更合适，故此处返回 null，
        // 让 poison 继续走下方原手绘分支（紫球 + 气泡）。
        return null;
    }
  }

  @override
  void render(Canvas canvas) {
    final r = size.x / 2;
    final c = Offset(r, r);

    // v0.18.0：所有子弹先画一层深色描边 + 外发光，
    // 绿色草地上原本纯绿的豌豆几乎看不见（「攻击特效不明显」的主因之一）。
    canvas.drawCircle(
        c, r * 1.85, Paint()..color = color.withOpacity(0.22));
    canvas.drawCircle(
        c, r * 1.35, Paint()..color = color.withOpacity(0.35));

    // v0.19.0：优先用原版子弹贴图（28×28 成品图），保持锚点/命中/生成时机不变。
    // 贴图缺失时 art==null，直接落到下方原有 Canvas 手绘分支。
    final art = _artFor(effect, isFrozen);
    if (art != null) {
      // 拖尾（保留，增加弹道感；只按方向画，不碰任何判定）
      canvas.drawOval(
        Rect.fromCenter(
            center: c.translate(-direction * r * 1.35, 0),
            width: r * 3.6,
            height: r * 0.95),
        Paint()..color = color.withOpacity(0.38),
      );
      // 贴图：豌豆/寒冰是正圆；仙人掌刺是横向椭圆；按 effect 适配比例
      final double w = effect == BulletEffect.pierce ? r * 3.0 : r * 2.15;
      final double h = effect == BulletEffect.pierce ? r * 1.15 : r * 2.15;
      canvas.drawImageRect(
        art,
        Rect.fromLTWH(0, 0, art.width.toDouble(), art.height.toDouble()),
        Rect.fromCenter(center: c, width: w, height: h),
        Paint()..isAntiAlias = true,
      );
      return;
    }

    // ── 扩展包 A：四种植物四种弹型（儿童一眼能分辨谁在开火）──
    switch (effect) {
      case BulletEffect.pierce:
        // 仙人掌：细长黄色刺，带速度残影 + 尾焰
        canvas.drawOval(
          Rect.fromCenter(
              center: c.translate(-direction * r * 2.4, 0),
              width: r * 5.0,
              height: r * 1.1),
          Paint()
            ..shader = LinearGradient(
              colors: [
                color.withOpacity(0.0),
                color.withOpacity(0.55),
              ],
            ).createShader(Rect.fromCenter(
                center: c.translate(-direction * r * 2.4, 0),
                width: r * 5.0,
                height: r * 1.1)),
        );
        canvas.drawOval(
          Rect.fromCenter(
              center: c.translate(-direction * r * 0.8, 0),
              width: r * 4.0,
              height: r * 0.7),
          Paint()..color = color.withOpacity(0.35),
        );
        canvas.drawOval(
          Rect.fromCenter(center: c, width: r * 2.6, height: r * 0.85),
          Paint()..color = color,
        );
        canvas.drawOval(
          Rect.fromCenter(center: c, width: r * 2.6, height: r * 0.85),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = const Color(0xFFFFF3C4),
        );
        // 刺尖亮点
        canvas.drawCircle(c.translate(direction * r * 1.2, 0), r * 0.26,
            Paint()..color = Colors.white.withOpacity(0.95));
        return;
      case BulletEffect.poison:
        // 毒蘑菇：暗绿孢子球 + 外圈毒气
        canvas.drawCircle(c, r * 1.7, Paint()..color = color.withOpacity(0.18));
        canvas.drawCircle(c, r, Paint()..color = color);
        canvas.drawCircle(
          c.translate(-r * 0.2, -r * 0.25),
          r * 0.32,
          Paint()..color = const Color(0xFFE8F5C8).withOpacity(0.85),
        );
        // 两个小气泡
        canvas.drawCircle(c.translate(r * 0.7, -r * 0.6), r * 0.22,
            Paint()..color = color.withOpacity(0.45));
        canvas.drawCircle(c.translate(-r * 0.8, r * 0.5), r * 0.16,
            Paint()..color = color.withOpacity(0.35));
        return;
      case BulletEffect.frozen:
      case BulletEffect.normal:
        break;
    }

    if (isFrozen) {
      // 冰豆：淡蓝光晕 + 六角雪花
      canvas.drawCircle(c, r * 1.6, Paint()..color = color.withOpacity(0.3));
      final snow = Paint()
        ..color = Colors.white.withOpacity(0.9)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 3; i++) {
        final a = i * math.pi / 3;
        final d = Offset(math.cos(a), math.sin(a)) * (r * 0.95);
        canvas.drawLine(c - d, c + d, snow);
      }
    }
    // 拖尾（永远在飞行方向的反面；v0.18.0 加长加亮，看得到弹道）
    canvas.drawOval(
      Rect.fromCenter(
        center: c.translate(-direction * r * 1.6, 0),
        width: r * 4.6,
        height: r * 1.3,
      ),
      Paint()..color = color.withOpacity(0.45),
    );
    // 本体 + 深色外沿 + 白色描边（草地是绿的，纯绿子弹会看不清）
    canvas.drawCircle(c, r * 1.08, Paint()..color = const Color(0xFF3E5B2A));
    canvas.drawCircle(c, r, Paint()..color = color);
    canvas.drawCircle(
      c,
      r - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = Colors.white.withOpacity(0.85),
    );
    // 高光
    canvas.drawCircle(
      c.translate(-r * 0.25, -r * 0.3),
      r * 0.38,
      Paint()..color = Colors.white.withOpacity(0.75),
    );
  }
}
