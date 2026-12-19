import 'dart:math' as math;

import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:flame/components.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/data/level.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/zombie.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.18.6：难度与节奏三项优化
/// ① 同关出怪数量逐步增加（间隔 1.6 次幂收紧 + 后期每次 2~3 只）
/// ② 巨人 BOSS：每关都有，每 5 分钟 1 只；10~15 关 2 只、16~20 关 3 只；
///    定时模式结束前 1 分钟再加一波
/// ③ 家长设置的时长 = 第 1 关基础时长，后续每关 +4%
void main() {
  test('③ 关卡时长递增：基础值 × 1.04^(level-1)', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    final game = KousuanBattleGame(random: Random(101), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    SaveStore.instance.levelTimeLimitMinutes = 5; // 基础 300 秒

    expect(game.levelTimeLimitSeconds, 300, reason: '第 1 关 = 基础值');
    expect(game.startLevel, isNotNull);

    game.level = 2;
    expect(game.levelTimeLimitSeconds, (300 * 1.04).round(), reason: '+4%');
    game.level = 11;
    expect(game.levelTimeLimitSeconds, (300 * math.pow(1.04, 10)).round(),
        reason: '第 11 关 = 基础 × 1.04^10');
    game.level = 20;
    expect(game.levelTimeLimitSeconds, closeTo(300 * math.pow(1.04, 19), 1),
        reason: '第 20 关约 10.5 分钟');

    // 不限时保持 0
    SaveStore.instance.levelTimeLimitMinutes = 0;
    expect(game.levelTimeLimitSeconds, 0);
  });

  test('① 出怪节奏：间隔随进度收紧得更快（1.6 次幂）', () {
    final cfg = LevelConfig(3);
    // 单调递减不变
    expect(cfg.intervalAt(0), greaterThan(cfg.intervalAt(1)));
    // 后半段收紧幅度明显大于前半段（1.6 次幂特性）
    final firstHalfDrop = cfg.intervalAt(0) - cfg.intervalAt(0.5);
    final secondHalfDrop = cfg.intervalAt(0.5) - cfg.intervalAt(1);
    expect(secondHalfDrop, greaterThan(firstHalfDrop * 1.5),
        reason: '后期密得更快才有压迫感');
  });

  test('① 批量出怪档位：50% 前 1 只、50~80% 2 只、80% 后 3 只', () {
    final cfg = LevelConfig(5);
    expect(cfg.burstCountAt(0.1), 1);
    expect(cfg.burstCountAt(0.49), 1);
    expect(cfg.burstCountAt(0.5), 2);
    expect(cfg.burstCountAt(0.79), 2);
    expect(cfg.burstCountAt(0.8), 3);
    expect(cfg.burstCountAt(1.0), 3);
  });

  test('① 后期同帧出怪数量确实增加（不限时模式，推进到尾段）', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 0;
    final game = KousuanBattleGame(random: Random(102), level: 2);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    // 真实出怪口自然工作，统计单次出怪的最大批量
    //（无植物时僵尸漏 3 只会判负冻结，恰好发生在尾段附近——只断言中段批量）
    var maxBurst = 0;
    var lastSpawned = game.debugSpawnedCount;
    for (int i = 0;
        i < 200000 &&
            game.debugSpawnedCount < game.cfg.totalCount &&
            game.status == BattleStatus.playing;
        i++) {
      game.debugAdvance(1, dt: 0.01);
      final delta = game.debugSpawnedCount - lastSpawned;
      if (delta > maxBurst) maxBurst = delta;
      lastSpawned = game.debugSpawnedCount;
    }
    expect(maxBurst, greaterThanOrEqualTo(2),
        reason: '中后段应出现一次出 2 只的批量出怪');
  });

  test('② 定时模式：结束前 1 分钟加一波巨人', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 5;
    final game = KousuanBattleGame(random: Random(103), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    final limit = game.levelTimeLimitSeconds; // 300
    expect(game.debugBossSchedule, [150.0], reason: '第 1 关 1 只，中点登场');

    // 直接快进到结束前 61 秒（此时计划表那只可能还没到 150 秒）。
    // 无植物会漏怪判负 → 每帧把红心回填满，专心验证时间调度
    while (game.debugLevelElapsed < limit - 61 &&
        game.status == BattleStatus.playing) {
      game.debugAdvance(1, dt: 0.1);
      if (game.state.value.hearts < 3) {
        game.state.value = game.state.value.copyWith(hearts: 3);
      }
    }
    game.debugAdvance(20, dt: 0.5); // 越过 T-60 线
    if (game.state.value.hearts < 3) {
      game.state.value = game.state.value.copyWith(hearts: 3);
    }
    final giants = game.zombies.where((z) => z.kind == ZombieKind.giant);
    expect(giants, isNotEmpty, reason: '结束前 1 分钟必须加一波巨人');
    expect(game.debugBossWavesSent, greaterThanOrEqualTo(1));
  });

  test('② 定时模式：巨人按计划表分批登场（第 12 关 2 只）', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 5;
    final game = KousuanBattleGame(random: Random(104), level: 12);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    // v0.18.6：第 12 关时长 = 300 × 1.04^11 ≈ 462 秒，两只在 1/3、2/3 处
    final d12 = game.levelTimeLimitSeconds.toDouble();
    expect(game.debugBossSchedule,
        [d12 / 3, d12 * 2 / 3], reason: '档位 2 只均匀分布');
    // 快进到第二只登场之后，两只都应已登场（同样回填红心防漏怪判负）
    while (game.debugLevelElapsed < d12 * 2 / 3 + 10 &&
        game.status == BattleStatus.playing) {
      game.debugAdvance(1, dt: 0.5);
      if (game.state.value.hearts < 3) {
        game.state.value = game.state.value.copyWith(hearts: 3);
      }
    }
    // 计划表 2 只都已触发登场（第一只可能已走到屏幕外被回收，
    // 所以场上的活巨人不一定还是 2 只，以「已登场波数」为准）
    expect(game.debugBossWavesSent, greaterThanOrEqualTo(2),
        reason: '第 12 关档位 2 只，第二只登场点（约 308 秒）前应全部触发');
    expect(game.zombies.any((z) => z.kind == ZombieKind.giant), isTrue,
        reason: '场上有巨人');
  });
}

