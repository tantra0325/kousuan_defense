import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/game/attack_fx.dart';

/// v0.18.0：植物专属攻击特效
/// 核心要求：每种攻击**形状不同**、**要明显**（粒子数/像素覆盖足够）。
void main() {
  /// v0.18.2：特效寿命会按全局强度系数缩短，取样时刻要按寿命比例取，
  /// 否则推进太久特效已过期，什么都画不出来。
  /// 取寿命的 55%（接近消亡、最淡的时刻）——这是在「最弱的瞬间」验收可见性。
  double sampleTime(PlantAttackFx fx) => fx.life * 0.55;

  /// 把特效画到离屏画布，返回非透明像素比例（衡量「明显程度」）
  Future<double> inkRatio(PlantAttackFx fx) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
        const Rect.fromLTWH(0, 0, 600, 400), Paint()..color = Colors.white);
    // 推进到寿命的 55%（与长度无关，稳定可比）
    fx.update(sampleTime(fx));
    fx.render(canvas);
    final img = await recorder
        .endRecording()
        .toImage(600, 400);
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    var ink = 0;
    for (int i = 0; i < 600 * 400; i++) {
      final o = i * 4;
      final b = data!.getUint8(o);
      final g = data.getUint8(o + 1);
      final r = data.getUint8(o + 2);
      // 与白底差异超过阈值即算「有颜色」
      if ((255 - r) + (255 - g) + (255 - b) > 30) ink++;
    }
    return ink / (600 * 400);
  }

  PlantAttackFx make(FxStyle s,
          {double width = 1.0, double ring = 56, double life = 0.42}) =>
      PlantAttackFx(
        style: s,
        from: Vector2(100, 200),
        to: Vector2(500, 200),
        color: const Color(0xFFFF6B3D),
        secondary: const Color(0xFFFFD54F),
        thickness: width,
        ringRadius: ring,
        life: life,
      );

  test('6 种特效都能画出可见像素（不会「看不见」）', () async {
    // v0.18.2：所有 v0.18.0 新增特效统一压到 40%，覆盖度整体下降；
    // 门槛按「缩到 40% 后仍能看出形状」定，弹道光柱最细，单独再放宽。
    final minRatio = <FxStyle, double>{
      FxStyle.column: 0.0015,
      FxStyle.burst: 0.0005, // 爆环半径也缩了 40%，靠圆环本身占不了多少面积
    };
    for (final s in FxStyle.values) {
      final ratio = await inkRatio(make(s));
      expect(ratio, greaterThan(minRatio[s] ?? 0.002),
          reason: '$s 特效覆盖像素过少，孩子看不出来（${ratio.toStringAsFixed(4)}）');
    }
  });

  test('各特效形状互不相同（同一时刻的像素分布不一样）', () async {
    final ratios = <FxStyle, double>{};
    for (final s in FxStyle.values) {
      ratios[s] = await inkRatio(make(s));
    }
    final values = ratios.values.map((v) => v.toStringAsFixed(3)).toSet();
    expect(values.length, greaterThanOrEqualTo(4),
        reason: '形状/密度过于雷同：$ratios');
  });

  test('横向特效比纵向特效更宽（方向真的不同）', () async {
    // 用包围盒宽高比区分：slash/gust 横向铺开，pin 集中在一点
    Future<(double w, double h)> bbox(PlantAttackFx fx) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      fx.update(sampleTime(fx));
      fx.render(canvas);
      final img = await recorder.endRecording().toImage(600, 400);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      int minX = 600, maxX = 0, minY = 400, maxY = 0;
      for (int y = 0; y < 400; y++) {
        for (int x = 0; x < 600; x++) {
          final o = (y * 600 + x) * 4;
          if (data!.getUint8(o + 3) > 0) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      return ((maxX - minX).toDouble(), (maxY - minY).toDouble());
    }

    final slash = await bbox(make(FxStyle.slash));
    final pin = await bbox(make(FxStyle.pin));
    expect(slash.$1 / slash.$2, greaterThan(4.0), reason: '光刃应横向铺满整行');
    expect(pin.$1 / pin.$2, lessThan(4.0), reason: '黄油块应集中在目标处');
  });

  test('生命结束后自动标记过期（回收交给战场）', () {
    final fx = make(FxStyle.burst, life: 0.3);
    expect(fx.fxExpired, isFalse);
    fx.update(fx.life * 0.6);
    expect(fx.fxExpired, isFalse);
    fx.update(fx.life * 0.6);
    expect(fx.fxExpired, isTrue);
  });

  test('全局强度系数应用在寿命与半径上（40%）', () {
    final fx = make(FxStyle.burst, life: 0.5, ring: 100);
    expect(fx.life, closeTo(0.5 * kAttackFxStrength, 1e-9));
    expect(fx.ringRadius, closeTo(100 * kAttackFxStrength, 1e-9));
    expect(kAttackFxStrength, 0.4, reason: '需求：v0.18.0 新增特效压到初始版 40%');
  });
}
