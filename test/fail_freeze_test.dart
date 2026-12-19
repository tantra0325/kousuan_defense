import 'dart:math';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:kousuan_defense/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.14.2 回归：挑战失败后必须「停止计时 + 僵尸停步」，
/// 结算页给出「再试一次 / 结束游戏」两个选择。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('失败后：关内倒计时冻结、僵尸不再移动、不再出怪', () async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
    SaveStore.instance.levelTimeLimitMinutes = 5; // 限时 5 分钟

    final game = KousuanBattleGame(random: Random(7), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();

    // 跑一段时间，让僵尸入场
    game.debugAdvance(300, dt: 1 / 30);
    expect(game.zombies, isNotEmpty, reason: '应有僵尸在场');

    // 强制判负（模拟超时 / 心漏光）
    game.debugForceLoseForTest();
    expect(game.status, BattleStatus.lost);

    final secondsAtEnd = game.state.value.levelSecondsLeft;
    expect(secondsAtEnd, greaterThanOrEqualTo(0), reason: '失败时应冻结在某个秒数');

    final before = {for (final z in game.zombies) z: z.position.x};
    final spawnCount = game.zombies.length;

    // 再推进 5 秒：计时、僵尸、出怪都必须冻结
    game.debugAdvance(150, dt: 1 / 30);

    expect(game.state.value.levelSecondsLeft, secondsAtEnd,
        reason: '失败后倒计时必须停住');
    expect(game.zombies.length, spawnCount, reason: '失败后不应再出怪');
    for (final entry in before.entries) {
      if (!game.zombies.contains(entry.key)) continue;
      expect(entry.key.position.x, closeTo(entry.value, 0.001),
          reason: '失败后僵尸不应继续行走');
    }

    // 重来后计时和解冻都复位（state 里的值要等下一帧更新才推给 UI）
    game.restart(freshField: true);
    expect(game.status, BattleStatus.playing);
    expect(game.levelSecondsLeft, 300, reason: '重来后倒计时归零重算');
    game.debugAdvance(2);
    expect(game.state.value.levelSecondsLeft, greaterThan(secondsAtEnd),
        reason: '重来后倒计时重新开始');
    await SaveStore.instance.saveNow();
  });

  test('失败瞬间不清场：植物原样留在战场上（等玩家选重来或结束）', () async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();

    // 用默认布局开局（第 1 关不 freshStart 会自动种一排豌豆）
    final game = KousuanBattleGame(random: Random(11), level: 1);
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.debugAdvance(60, dt: 1 / 30);

    final plantsBefore = game.plants.length;
    expect(plantsBefore, greaterThan(0), reason: '开局应有默认植物');

    game.debugForceLoseForTest();
    game.debugAdvance(90, dt: 1 / 30);
    expect(game.plants.length, plantsBefore,
        reason: '失败后不能擅自清空植物（玩家截图里植物突然消失）');

    // 只有点「重来」才会清场（freshField）
    game.restart(freshField: true);
    game.debugAdvance(2);
    expect(game.plants.length, lessThan(plantsBefore),
        reason: '重来（新开一局）才清空植物');
    await SaveStore.instance.saveNow();
  });

  testWidgets('失败结算页有「再试一次」和「结束游戏」两个按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
    tester.view.physicalSize = const Size(1096, 524);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: GamePage(store: InMemoryProgressStore()),
    ));
    await tester.pump(const Duration(milliseconds: 32));

    final game = tester
        .widget<GameWidget<KousuanBattleGame>>(
            find.byType(GameWidget<KousuanBattleGame>))
        .game!;
    game.debugForceLoseForTest();
    await tester.pump(const Duration(milliseconds: 64));

    expect(find.textContaining('再试一次'), findsOneWidget);
    expect(find.textContaining('结束游戏'), findsOneWidget, reason: '失败页必须能选择结束游戏');

    // 点「结束游戏」不崩溃（根页面 → 交给系统）
    await tester.tap(find.textContaining('结束游戏'));
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.takeException(), isNull);
    await SaveStore.instance.saveNow();
  });
}
