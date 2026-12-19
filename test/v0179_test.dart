import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/economy.dart';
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

Future<(KousuanBattleGame, EconomyStore)> _boot(WidgetTester tester) async {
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
  game.startLevel(1, freshStart: true);
  await _settle(tester, frames: 10);
  return (game, econ);
}

/// v0.17.9：
/// ① 辣椒只烧本行（面板「每答对 3 题烧整行」）；
/// ② 空场答题无任何收益（金币 / 连击都不涨）；
/// ③ 巨人横幅不再遮挡题干（位于顶栏下方）。
void main() {
  testWidgets('① 辣椒引爆只伤本行僵尸', (tester) async {
    final (game, _) = await _boot(tester);
    game.debugClearAllPlants();
    game.debugAddPlantForTest(PlantKind.pepper, 2, 2);
    game.debugSpawnZombieForTest(1, 8);
    game.debugSpawnZombieForTest(2, 8);
    game.debugSpawnZombieForTest(3, 8);
    await _settle(tester, frames: 3);
    final zRow1 = game.zombies[0];
    final zRow2 = game.zombies[1];
    final zRow3 = game.zombies[2];
    expect(zRow1.hp, 6);
    expect(zRow2.hp, 6);
    expect(zRow3.hp, 6);

    // 答对 3 题：第 3 题辣椒引爆（Lv1 = 3 点整行伤害）
    for (int i = 0; i < 3; i++) {
      game.answerFromUiForTest();
      await _settle(tester, frames: 2);
    }
    game.debugAdvance(3); // 子弹打不到第 8 列，排除干扰
    expect(zRow1.hp, 6, reason: '第 1 行不受影响');
    expect(zRow2.hp, 3, reason: '本行（第 2 行）6 - 3');
    expect(zRow3.hp, 6, reason: '第 3 行不受影响');
  });

  testWidgets('② 空场答题：金币与连击都不涨', (tester) async {
    final (game, econ) = await _boot(tester);
    game.debugClearAllPlants();
    game.debugSpawnZombieForTest(2, 8);
    await _settle(tester, frames: 3);
    final z = game.zombies.first;
    final coins0 = econ.coins.value;

    for (int i = 0; i < 6; i++) {
      game.answerFromUiForTest();
      await _settle(tester, frames: 2);
    }
    game.debugAdvance(3);
    expect(econ.coins.value, coins0, reason: '空场不发金币');
    expect(game.state.value.combo, 0, reason: '空场连击不增长');
    expect(z.hp, 6, reason: '空场答题不掉僵尸血');
  });

  testWidgets('③ 巨人横幅位于顶栏下方，不遮挡题干', (tester) async {
    final (game, _) = await _boot(tester);
    game.bossBanner.value = '👑 巨人僵尸来了！';
    await _settle(tester, frames: 3);
    final text = find.text('👑 巨人僵尸来了！');
    expect(text, findsOneWidget);
    final positioned = tester.widget<Positioned>(
      find.ancestor(of: text, matching: find.byType(Positioned)).first,
    );
    expect(positioned.top, isNotNull);
    expect(positioned.top! >= 58, isTrue,
        reason: '顶栏最高 58，横幅必须在其下方（原来是 top: 6 压住题干）');
  });
}
