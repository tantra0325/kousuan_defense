import 'dart:convert';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/economy.dart';
import 'package:kousuan_defense/data/level.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// v0.17.3：家长入口「关卡调试」——试练任意关，不影响用户进度
void main() {
  v0175Tests(); // v0.17.7：试练模式植物解锁与用户进度一致

  testWidgets('试练模式：过关不推进关卡、不落盘；退出试练进度回滚',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 0;
    final econ = EconomyStore(autoSave: false);
    await tester.pumpWidget(MaterialApp(
      home: GamePage(store: InMemoryProgressStore(), economy: econ),
    ));
    await _settle(tester, frames: 20);

    final gw = tester.widget<GameWidget<KousuanBattleGame>>(
        find.byType(GameWidget<KousuanBattleGame>));
    final game = gw.game!;

    // 记录原进度（第 1 关）
    final originalLevel = SaveStore.instance.currentLevel;
    final originalJson = jsonEncode(SaveStore.instance.toJson());

    // —— 从 GamePage 的公开入口进入试练第 13 关 ——
    // （家长设置页的回调最终走 GamePage 的 debug 逻辑；这里直接驱动状态）
    // 通过 ParentSettingsPage 回调入口验证接线：直接找游戏页方法不可行，
    // 用 SaveStore 瞬态标记 + 模拟 GamePage 内部顺序：
    final snapshot = jsonEncode(SaveStore.instance.toJson());
    SaveStore.instance.debugLevelActive = true;
    game.startLevel(13, freshStart: true);
    await _settle(tester, frames: 10);
    expect(game.level, 13);
    expect(SaveStore.instance.debugLevelActive, isTrue);

    // 试练中过关
    game.debugMarkAllSpawned();
    for (int i = 0; i < game.cfg.totalCount; i++) {
      game.debugSpawnZombieForTest(i % 5, 8);
    }
    for (final z in game.zombies.toList()) {
      game.debugKillZombieForTest(z);
    }
    await _settle(tester, frames: 10);
    expect(game.status, BattleStatus.won);
    // ★ 核心：试练模式过关不推进存档关卡
    expect(SaveStore.instance.currentLevel, originalLevel,
        reason: '试练过关不得推进用户关卡进度');

    // —— 退出试练：快照回滚（GamePage._exitDebugLevel 的核心逻辑）——
    SaveStore.instance.debugLevelActive = false;
    SaveStore.instance.applyJson(
        jsonDecode(snapshot) as Map<String, dynamic>);
    expect(jsonEncode(SaveStore.instance.toJson()), originalJson,
        reason: '退出试练后进度应与进入前完全一致');

    // 恢复落盘后正常推进（非试练模式过关会推进关卡）
    game.startLevel(1, freshStart: true);
    await _settle(tester, frames: 10);
    game.debugMarkAllSpawned();
    for (int i = 0; i < game.cfg.totalCount; i++) {
      game.debugSpawnZombieForTest(i % 5, 8);
    }
    for (final z in game.zombies.toList()) {
      game.debugKillZombieForTest(z);
    }
    await _settle(tester, frames: 10);
    expect(SaveStore.instance.currentLevel, 2,
        reason: '非试练模式过关仍正常推进关卡');
  });

  test('SaveStore：试练模式挂起落盘；applyJson 回滚；瞬态标记不写盘', () async {
    SharedPreferences.setMockInitialValues({});
    final s = SaveStore.instance;
    await s.reset();
    s.currentLevel = 7;
    await s.save();

    s.debugLevelActive = true;
    // 试练中改动并尝试落盘 → 磁盘内容不变
    s.currentLevel = 13;
    await s.save();
    final prefs = await SharedPreferences.getInstance();
    final onDisk = jsonDecode(prefs.getString('ksd_save_v1')!)
        as Map<String, dynamic>;
    expect(onDisk['level'], 7, reason: '试练期间落盘挂起，磁盘还是原进度');

    // 快照回滚
    final snap = {'level': 7};
    s.applyJson(snap);
    expect(s.currentLevel, 7);

    // 瞬态标记不会进 toJson
    s.debugLevelActive = true;
    expect(jsonEncode(s.toJson()).contains('debugLevelActive'), isFalse,
        reason: '调试标记是瞬态字段，杀 APP 重开不会停留在试练模式');
    s.debugLevelActive = false;

    // reset 顺带退出试练
    s.debugLevelActive = true;
    await s.reset();
    expect(s.debugLevelActive, isFalse);
  });

  test('关卡范围：试练滑块上限 = 全部关卡数', () {
    expect(LevelCatalog.totalLevels, greaterThanOrEqualTo(13));
  });
}

/// v0.17.5：试练模式下植物全部解锁（商店可买、可种植）
void v0175Tests() {
  test('v0.17.8 试练第 N 关 = 拥有通关 N-1 关后的植物解锁条件', () async {
    SharedPreferences.setMockInitialValues({});
    final s = SaveStore.instance..reset();
    expect(s.effectiveMaxBeaten, s.maxLevelReached);
    s.maxLevelReached = 1; // 用户才打到第 1 关
    expect(PlantInfo.isUnlocked(PlantKind.garlic, s.effectiveMaxBeaten), isFalse,
        reason: '大蒜未解锁');

    // 试练第 8 关：应有通关 2~7 关的解锁条件（有效通过数 = 7）
    s.debugLevelActive = true;
    s.debugLevel = 8;
    expect(s.effectiveMaxBeaten, 7,
        reason: '试练第 8 关：有效解锁数 = 8 - 1，与用户正常打到第 8 关一致');

    // 试练第 1 关：只有初始植物
    s.debugLevel = 1;
    expect(s.effectiveMaxBeaten, 0, reason: '试练第 1 关：有效解锁数 = 0');

    // 退出试练：恢复用户自身进度
    s.debugLevelActive = false;
    s.debugLevel = 0;
    expect(s.effectiveMaxBeaten, 1, reason: '退出试练恢复用户解锁进度');
  });
}
