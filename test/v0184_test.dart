import 'dart:math';

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.18.4：玉米投手定身目标修正
/// 面板写着「答对定身同行最近僵尸」，实际却选中了最靠右（离植物最远）的那只。
void main() {
  test('玉米定身同行「最近」的僵尸，不是最远的', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();

    final game = KousuanBattleGame(random: Random(91));
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.startLevel(1, freshStart: true);
    game.debugClearAllPlants();

    // 第 1 行第 1 列放玉米；同行两只僵尸：远的在第 6 列、近的在第 2 列
    game.debugAddPlantForTest(PlantKind.corn, 1, 1);
    game.debugSpawnZombieForTest(1, 6); // 远
    game.debugSpawnZombieForTest(1, 2); // 近

    final far = game.zombies.firstWhere((z) => z.position.x > 900);
    final near = game.zombies.firstWhere((z) => z.position.x < 900);
    expect(near.position.x, lessThan(far.position.x));

    game.answerFromUiForTest();
    game.debugAdvance(1); // 一帧结算

    expect(near.isStunned, isTrue, reason: '最近的僵尸应被定身');
    expect(far.isStunned, isFalse, reason: '最远的僵尸不该被选中');
  });

  test('同行没有僵尸时不投黄油、不报错', () async {
    SharedPreferences.setMockInitialValues({});
    SaveStore.instance.reset();
    final game = KousuanBattleGame(random: Random(92));
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.startLevel(1, freshStart: true);
    game.debugClearAllPlants();
    game.debugAddPlantForTest(PlantKind.corn, 1, 1);
    // 只放别行的僵尸
    game.debugSpawnZombieForTest(3, 4);
    game.answerFromUiForTest();
    game.debugAdvance(1);
    expect(game.zombies.every((z) => !z.isStunned), isTrue);
  });
}
