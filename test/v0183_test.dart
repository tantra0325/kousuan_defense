import 'dart:math';
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/game/attack_fx.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/coin_fx.dart';
import 'package:kousuan_defense/game/feedback.dart' as game_fx;
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.18.3：
/// ① 辣椒火焰特效在整体 40% 的基础上再加深 30%
/// ② 向日葵答对时冒出小金币特效
void main() {
  Future<double> ink(PlantAttackFx fx) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, 720, 200), Paint()..color = Colors.white);
    fx.update(fx.life * 0.25);
    fx.render(c);
    final img = await rec.endRecording().toImage(720, 200);
    final d = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    int n = 0;
    for (int i = 0; i < 720 * 200; i++) {
      final o = i * 4;
      if ((255 - d!.getUint8(o + 2)) + (255 - d.getUint8(o + 1)) + (255 - d.getUint8(o)) > 24) {
        n++;
      }
    }
    return n / (720 * 200);
  }

  PlantAttackFx pepper(double strength) => PlantAttackFx(
        style: FxStyle.slash,
        from: Vector2(80, 100),
        to: Vector2(680, 100),
        color: const Color(0xFFFF6B3D),
        secondary: const Color(0xFFFFD54F),
        thickness: 1.35,
        life: 0.5,
        strength: strength,
      );

  test('① 辣椒加深 30%：同参数下覆盖与不透明度都更高', () async {
    final base = await ink(pepper(1.0));
    final deep = await ink(pepper(1.3));
    expect(deep, greaterThan(base * 1.1),
        reason: '1.3 倍强度应明显更浓（base=$base, deep=$deep）');
    expect(deep / base, lessThan(2.0), reason: '只加深 30%，不应变成两倍');
  });

  test('② 向日葵答对时冒出金币特效（每株一组）', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    final game = KousuanBattleGame(random: Random(71));
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();

    // 用独立 overlay 截获反馈组件（onLoad 里已 attach 战场自己的层）
    final overlay = PositionComponent();
    game_fx.Feedback.attach(
      pool: game.particlePool,
      overlay: overlay,
      screenSize: () => Vector2(1280, 720),
    );

    // 场上没有向日葵时：答对不产金币特效
    game.debugAnswerWrongSlowForTest(); // 先清掉可能的连击状态
    game.answerFromUiForTest();
    expect(overlay.children.whereType<CoinPopFx>().length, 0,
        reason: '没有向日葵时不该有收金币特效');

    // 摆两株向日葵，再答对
    game.debugAddPlantForTest(PlantKind.sun, 1, 1);
    game.debugAddPlantForTest(PlantKind.sun, 3, 2);
    // 换一个新的 overlay 重新挂接，等价于「从零开始统计」
    final overlay2 = PositionComponent();
    game_fx.Feedback.attach(
      pool: game.particlePool,
      overlay: overlay2,
      screenSize: () => Vector2(1280, 720),
    );
    game.answerFromUiForTest();
    final fx = overlay2.children.whereType<CoinPopFx>().toList();
    expect(fx.length, 2, reason: '每株向日葵各自冒一组金币');
    expect(fx.first.priority, greaterThan(0));
  });

  test('② 金币特效：可见、会到期回收、尺寸已按 50% 缩放', () async {
    expect(kCoinSizeScale, 0.5, reason: '需求：向日葵金币缩小 50%');
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, 400, 240), Paint()..color = Colors.white);
    final fx = CoinPopFx(at: Vector2(200, 170), count: 3, life: 0.72);
    fx.update(0.3);
    fx.render(c);
    expect(fx.fxExpired, isFalse);
    final img = await rec.endRecording().toImage(400, 240);
    final d = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    int gold = 0;
    for (int i = 0; i < 400 * 240; i++) {
      final o = i * 4;
      final r = d!.getUint8(o);
      final g = d.getUint8(o + 1);
      final b = d.getUint8(o + 2);
      // 金色：红高、绿中、蓝低
      if (r > 180 && g > 120 && g < 220 && b < 110) gold++;
    }
    // v0.18.5：金币缩小 50%，金色像素数同比减少，门槛相应下调
    expect(gold, greaterThan(60), reason: '应画出金色像素（实际 $gold）');

    fx.update(0.5);
    expect(fx.fxExpired, isTrue, reason: '到期后置位，交给战场统一回收');
  });
}
