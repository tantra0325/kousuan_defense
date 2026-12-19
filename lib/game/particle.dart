import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'particles.dart';

export 'particles.dart' show ExpiringFx; // 阶段 4B：供战场统一回收用

/// ===================================================================
/// 阶段 4A：粒子预算池（需求指定文件 lib/game/particle.dart）
/// ===================================================================
///
/// 全场同时存在的粒子总数硬上限 60 个：超出时复用（回收）最旧的一组，
/// 保证低端机也能稳 60fps。所有粒子生成一律走 [ParticlePool.spawn]。
class ParticlePool extends PositionComponent {
  ParticlePool() : super(priority: 85);

  /// 全场粒子上限（需求指定 60）
  static const int maxParticles = 60;

  int _liveParticles = 0;

  /// 按生成顺序排列的存活特效组（最旧在前，供超限回收）
  final List<ParticleBurst> _order = [];

  /// 当前存活粒子数（测试用）
  int get liveParticles => _liveParticles;

  int get activeBursts => _order.length;

  /// 生成一组粒子；若会使总量超过上限，先回收最旧的组
  void spawn(ParticleBurst burst) {
    final count = burst.particleCount;
    // 超限 → 复用最旧的：直接摘除组件并释放预算
    while (_liveParticles + count > maxParticles && _order.isNotEmpty) {
      final oldest = _order.removeAt(0);
      _liveParticles -= oldest.particleCount;
      // 与 battle_game._detach 同款：先从 children 摘引用再移除
      // ignore: invalid_use_of_internal_member
      oldest.parent?.children.remove(oldest);
      oldest.removeFromParent();
    }
    add(burst);
    _order.add(burst);
    _liveParticles += count;
  }

  @override
  void update(double dt) {
    // 自然到期淡出的组：释放预算并统一回收
    //（阶段 4B：改用 fxExpired 标记，headless 下 isMounted 不可靠）
    for (final b in List.of(_order)) {
      if (b.fxExpired || !b.isMounted) {
        _order.remove(b);
        _liveParticles -= b.particleCount;
        // 与 battle_game._detach 同款：先从 children 摘引用再移除
        // ignore: invalid_use_of_internal_member
        b.parent?.children.remove(b);
        b.removeFromParent();
      }
    }
    _liveParticles = _liveParticles.clamp(0, maxParticles);
  }

  /// 清场时由战场调用：登记表清空、预算归零
  void reset() {
    _order.clear();
    _liveParticles = 0;
  }
}

/// 连击奖励：全屏短时白色闪光，0.3 秒淡出
class ComboFlash extends PositionComponent with ExpiringFx {
  ComboFlash({required Vector2 screenSize})
      : _duration = 0.3,
        super(
          position: Vector2.zero(),
          size: screenSize.clone(),
          priority: 95,
        );

  final double _duration;
  double _t = 0;

  @override
  void update(double dt) {
    _t += dt;
    if (_t >= _duration) fxExpired = true; // 阶段 4B：只标记，回收交给战场统一做
  }

  @override
  void render(Canvas canvas) {
    final opacity = (1 - _t / _duration) * 0.45;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.x, size.y),
      Paint()..color = Colors.white.withOpacity(opacity),
    );
  }
}
