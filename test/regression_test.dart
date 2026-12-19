
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/economy.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  // 回归：关卡切换动画曾用 ValueKey(level) 包住 GameWidget，
  // key 变化导致 GameWidget 重建 → Flame 在 dispose 里 pauseEngine()，
  // 新引擎永不 resume，表现是「进新关后画面静止、只能切后台恢复」。
  testWidgets('回归：过关后点「下一关」，引擎必须继续跑、僵尸必须出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
    // v0.14.3：该用例验证「清光僵尸过关」的老规则 → 切到不限时模式
    SaveStore.instance.levelTimeLimitMinutes = 0;
    final econ = EconomyStore(autoSave: false);
    await tester.pumpWidget(MaterialApp(
      home: GamePage(store: InMemoryProgressStore(), economy: econ),
    ));
    await _settle(tester, frames: 20);

    // 找 GameWidget 里的 game 实例
    final gw = tester.widget<GameWidget<KousuanBattleGame>>(
        find.byType(GameWidget<KousuanBattleGame>));
    final game = gw.game!;

    // 让本关过关
    game.debugMarkAllSpawned();
    for (int i = 0; i < game.cfg.totalCount; i++) {
      game.debugSpawnZombieForTest(i % 5, 8);
    }
    for (final z in game.zombies.toList()) {
      game.debugKillZombieForTest(z);
    }
    await _settle(tester, frames: 10);
    expect(game.status, BattleStatus.won);

    // 点「下一关」
    final next = find.textContaining('下一关');
    expect(next, findsOneWidget, reason: '结算页应显示下一关按钮');
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 16));
    await _settle(tester, frames: 240);

    expect(game.paused, isFalse, reason: '进入新关后引擎必须恢复');
    expect(game.zombies, isNotEmpty, reason: '新关必须开始出怪');
  });
}
