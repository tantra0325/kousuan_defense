import 'dart:math';

import 'package:flame/game.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.14.3 需求澄清：每关 5 分钟 = 固定打满 5 分钟才结束（撑满即过关），
/// 僵尸与题目不限量；中途心漏光才失败。0 = 不限时，保留「清光过关」老规则。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 5; // 定时模式
  });

  test('定时模式：撑满 5 分钟即过关，且之前不清光也不判负', () async {
    final game = KousuanBattleGame(random: Random(21), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    // 布一条强防线（Lv3 豌豆 ×2/行），让心能撑满 5 分钟
    for (int r = 0; r < 5; r++) {
      game.debugAddPlantForTest(PlantKind.pea, r, 1, level: 3);
      game.debugAddPlantForTest(PlantKind.pea, r, 2, level: 3);
    }

    // 漏 1 只僵尸（扣心不判负）
    game.debugSpawnZombieForTest(0, 0); // 贴线出生
    // 推进 5 分钟期间每秒答 2 题驱动植物开火（植物只在答对时射击）
    for (int i = 0;
        i < 9000 && game.status == BattleStatus.playing;
        i++) {
      game.debugAdvance(1, dt: 1 / 30);
      if (i % 15 == 0) game.answerFromUiForTest();
    }
    expect(game.status, BattleStatus.won, reason: '撑满 5 分钟即过关');
    expect(game.economy.currentLevel, 2);
    await SaveStore.instance.saveNow();
  });

  test('定时模式：出怪不限量，5 分钟内持续刷新', () async {
    final game = KousuanBattleGame(random: Random(22), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    for (int r = 0; r < 5; r++) {
      game.debugAddPlantForTest(PlantKind.pea, r, 1, level: 3);
      game.debugAddPlantForTest(PlantKind.pea, r, 2, level: 3);
    }

    final total1 = game.cfg.totalCount; // 静态配置值（定时模式仅作参考）
    var spawned = 0;
    for (int i = 0; i < 1200; i++) {
      final before = game.zombies.length + spawned;
      game.debugAdvance(1, dt: 0.25);
      if (i % 2 == 0) game.answerFromUiForTest();
      spawned = before;
      if (game.status != BattleStatus.playing) break;
    }
    // 撑满 5 分钟（不漏心）→ 过关；出怪期间持续刷新（不限量）
    expect(game.status, BattleStatus.won, reason: '撑满时限即过关');
    expect(game.zombies.length + spawned, greaterThan(total1),
        reason: '刷过的怪远超静态总量，出怪不限量');
    expect(total1, lessThan(50), reason: '静态总量很小，定时模式必须突破它');
    await SaveStore.instance.saveNow();
  });

  test('定时模式：心漏光仍立即判失败', () async {
    final game = KousuanBattleGame(random: Random(23), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.debugClearAllPlants();
    for (int i = 0; i < KousuanBattleGame.maxHearts; i++) {
      game.debugSpawnZombieForTest(i, 0);
    }
    game.debugAdvance(400, dt: 1 / 30);
    expect(game.status, BattleStatus.lost, reason: '心漏光提前失败');
    await SaveStore.instance.saveNow();
  });

  test('不限时模式：保持老规则（清光全部僵尸过关）', () async {
    SaveStore.instance.levelTimeLimitMinutes = 0;
    final game = KousuanBattleGame(random: Random(24), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.debugMarkAllSpawned();
    for (int i = 0; i < game.cfg.totalCount; i++) {
      game.debugSpawnZombieForTest(i % 5, 8);
    }
    for (final z in game.zombies.toList()) {
      game.debugKillZombieForTest(z);
    }
    game.debugAdvance(4, dt: 1 / 60);
    expect(game.status, BattleStatus.won, reason: '不限时清光过关');
    await SaveStore.instance.saveNow();
  });
}
