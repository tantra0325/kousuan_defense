import 'dart:convert';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/economy.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/math/question_generator.dart';
import 'package:kousuan_defense/math/wrong_book.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Question _parseOne(String json) =>
    QuestionGenerator.parseBankForImport(json)!.questions.first;

/// v0.17.4：三个修复
/// ① 空场答题无奖励；② 题库题答错进错题本；③ 防乱答冷静锁定
void main() {
  testWidgets('① 不放植物：答对不给金币、连击奖励不掉僵尸血；放植物后正常',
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

    // 空场开局（首次进入默认有 5 株豌豆，freshStart 清空）
    game.startLevel(1, freshStart: true);
    await _settle(tester, frames: 10);
    expect(game.plants, isEmpty, reason: '前置：确认场上没有植物');

    // 场上没有植物：造 1 只僵尸，记录其血量与金币
    game.debugSpawnZombieForTest(2, 8);
    await _settle(tester, frames: 5);
    final z = game.zombies.first;
    final hpBefore = z.hp;
    final coinsBefore = econ.coins.value;

    // 连答 3 题对（第 3 题触发连击奖励 aoeDamage）
    for (int i = 0; i < 3; i++) {
      game.answerFromUiForTest();
      await _settle(tester, frames: 3);
    }
    expect(z.hp, hpBefore, reason: '空场答题：连击奖励不应扣僵尸血');
    expect(econ.coins.value, coinsBefore, reason: '空场答题：不应获得金币');

    // 放一株豌豆后：答对正常给金币
    game.debugAddPlantForTest(PlantKind.pea, 2, 2);
    final coinsBefore2 = econ.coins.value;
    game.answerFromUiForTest();
    await _settle(tester, frames: 3);
    expect(econ.coins.value, greaterThan(coinsBefore2),
        reason: '有植物时答对正常得金币');
  });

  test('② 题库文字题答错进错题本，重练还原题面与选项，存档往返不丢', () {
    SharedPreferences.setMockInitialValues({});
    final s = SaveStore.instance..reset();

    final textQ = _parseOne(
        '{"subject":"english","questions":[{"stem":"apple 的意思是？",'
        '"options":["苹果","香蕉","狗"],"answer":0,'
        '"explanation":["apple = 苹果"]}]}');
    WrongBook.add(textQ);
    expect(WrongBook.count, 1);
    final entry = s.wrongBook.first;
    expect(entry.isText, isTrue);
    expect(entry.key, textQ.key);

    // 重复答错只更新次数
    WrongBook.add(textQ);
    expect(WrongBook.count, 1);
    expect(entry.wrongCount, 2);

    // 重练还原：题面、选项、正确索引一致
    final restored = WrongBook.questionsOf({textQ.key}).first;
    expect(restored.customText, textQ.customText);
    expect(restored.customOptions, textQ.customOptions);
    expect(restored.answer, textQ.answer);
    expect(restored.key, textQ.key);

    // 存档序列化往返不丢字段
    final json = wrongBookEntryFromJsonMap(entry.toJson());
    expect(json.key, textQ.key);
    expect(json.options, textQ.customOptions);
    expect(json.text, textQ.customText);
  });

  test('②b 多选题答错也能入错题本并正确还原', () {
    final s = SaveStore.instance;
    s.wrongBook.clear();
    final multi = _parseOne(
        '{"subject":"english","questions":[{"stem":"哪些是水果？",'
        '"options":["apple","carrot","banana"],"type":"multi_choice",'
        '"answers":[0,2]}]}');
    WrongBook.add(multi);
    final entry = s.wrongBook.first;
    expect(entry.isText, isTrue);
    expect(entry.key, multi.key);
    final restored = WrongBook.questionsOf({multi.key}).first;
    expect(restored.isMultiChoice, isTrue);
    expect(restored.multiAnswers, multi.multiAnswers);
    s.wrongBook.clear();
  });

  testWidgets('③ 连续快速答错 3 次 → 冷却锁定；慢速答错不触发',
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

    game.startLevel(1, freshStart: true);
    await _settle(tester, frames: 10);

    // 慢速答错 3 次（间隔远超 1.5 秒判据）→ 不锁定
    for (int i = 0; i < 3; i++) {
      game.debugAnswerWrongSlowForTest();
    }
    expect(game.answerLockSecondsLeft.value, 0, reason: '慢速答错不触发冷静');

    // 快速连错 3 次（模拟乱点）→ 锁定 5 秒。
    // 先答对一题清零连错计数（答对会重置防乱答统计）
    game.answerFromUiForTest();
    await _settle(tester, frames: 2);
    for (int i = 0; i < 3; i++) {
      game.debugAnswerWrongFastForTest();
      await _settle(tester, frames: 1);
    }
    expect(game.answerLockSecondsLeft.value, greaterThan(0),
        reason: '连续快速答错应触发冷静锁定');

    // 锁定期间作答被忽略
    final answered = game.state.value.answeredCount;
    game.chooseOption(-1);
    await _settle(tester, frames: 2);
    expect(game.state.value.answeredCount, answered, reason: '锁定期间作答无效');

    // 等待冷却走完自动解锁
    await _settle(tester, frames: 400);
    expect(game.answerLockSecondsLeft.value, 0, reason: '冷静时间到自动解锁');
  });
}

/// 薄封装：WrongBookEntry.fromJson（避免测试内歧义 import）
WrongBookEntry wrongBookEntryFromJsonMap(Map<String, dynamic> d) =>
    WrongBookEntry.fromJson(d);

// 抑制未使用 import 警告（dart:convert 在 toJson 校验时语义上相关）
// ignore: unused_element
final String _ = jsonEncode('');
