import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flame/game.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/game/zombie.dart';
import 'package:kousuan_defense/l10n/lang_store.dart';
import 'package:kousuan_defense/l10n/strings.dart';
import 'package:kousuan_defense/math/question_generator.dart';
import 'package:kousuan_defense/ui/codex_page.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.20.0：简体中文 / English 双语界面
/// 守住三条不变量：
///  ① 默认语言是中文 —— 现有所有中文断言测试不改就过；
///  ② 切到英文后关键界面文案（植物名 / 僵尸名 / 学科名 / 按钮）变了；
///  ③ 语言选择持久化到 shared_preferences，重开能恢复。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    L10n.I.setLang(AppLang.zh);
  });

  tearDown(() => L10n.I.setLang(AppLang.zh));

  test('默认语言是中文，t() 返回中文原文', () {
    expect(L10n.I.isZh, isTrue);
    expect(L10n.I.t('暂停', 'Pause'), '暂停');
    expect(L10n.I.t('结束游戏', 'End game'), '结束游戏');
  });

  test('切到英文后 t() 返回英文，再切回中文恢复', () {
    L10n.I.setLang(AppLang.en);
    expect(L10n.I.isEn, isTrue);
    expect(L10n.I.t('暂停', 'Pause'), 'Pause');
    expect(L10n.I.t('结束游戏', 'End game'), 'End game');
    L10n.I.setLang(AppLang.zh);
    expect(L10n.I.t('暂停', 'Pause'), '暂停');
  });

  test('植物名双语：豌豆射手 / Peashooter', () {
    expect(PlantInfo.nameOf(PlantKind.pea), '豌豆射手');
    expect(PlantInfo.nameOf(PlantKind.sun), '向日葵');
    L10n.I.setLang(AppLang.en);
    expect(PlantInfo.nameOf(PlantKind.pea), 'Peashooter');
    expect(PlantInfo.nameOf(PlantKind.sun), 'Sunflower');
    expect(PlantInfo.nameOf(PlantKind.spore), 'Spore Mushroom');
  });

  test('植物特性 traitOf 双语且保留数值', () {
    expect(PlantInfo.traitOf(PlantKind.snow), contains('减速 2 秒'));
    L10n.I.setLang(AppLang.en);
    expect(PlantInfo.traitOf(PlantKind.snow), contains('Slows zombies 2s'));
    expect(PlantInfo.traitOf(PlantKind.snow), contains('2'));
  });

  test('僵尸名双语：巨人僵尸 / Giant Zombie', () {
    expect(CodexZombie.nameOf(ZombieKind.giant), '巨人僵尸');
    expect(CodexZombie.nameOf(ZombieKind.normal), '普通僵尸');
    L10n.I.setLang(AppLang.en);
    expect(CodexZombie.nameOf(ZombieKind.giant), 'Giant Zombie');
    expect(CodexZombie.nameOf(ZombieKind.normal), 'Zombie');
    expect(CodexZombie.traitOf(ZombieKind.giant), contains('BOSS'));
  });

  test('学科名双语：口算 / Arithmetic', () {
    expect(Subject.math.localizedLabel, '口算');
    expect(Subject.english.localizedLabel, '英语');
    L10n.I.setLang(AppLang.en);
    expect(Subject.math.localizedLabel, 'Arithmetic');
    expect(Subject.english.localizedLabel, 'English');
    expect(Subject.chinese.localizedLabel, 'Chinese');
  });

  test('LangStore 持久化往返：未选返回 null，存 en 读出 en', () async {
    expect(await LangStore.load(), isNull, reason: '首次未选应返回 null');
    await LangStore.save(AppLang.en);
    L10n.I.setLang(AppLang.zh);
    expect(await LangStore.load(), AppLang.en, reason: '重开应恢复英文');
    await LangStore.save(AppLang.zh);
    expect(await LangStore.load(), AppLang.zh);
  });

  test('中文 Map 常量保留（测试断言与逻辑不受语言切换影响）', () {
    L10n.I.setLang(AppLang.en);
    // 中文 name Map 是 const，不随语言变
    expect(PlantInfo.name[PlantKind.pea], '豌豆射手');
    expect(PlantInfo.name[PlantKind.spore], '孢子蘑菇');
  });

  testWidgets('英文模式下真实渲染结算页：英文按钮出现、无异常', (tester) async {
    SharedPreferences.setMockInitialValues({});
    L10n.I.setLang(AppLang.en);
    await tester.pumpWidget(MaterialApp(
      home: GamePage(store: InMemoryProgressStore()),
    ));
    await tester.pump(const Duration(milliseconds: 32));

    final game = tester
        .widget<GameWidget<KousuanBattleGame>>(
            find.byType(GameWidget<KousuanBattleGame>))
        .game!;
    game.debugForceLoseForTest();
    await tester.pump(const Duration(milliseconds: 64));

    // 结算页按钮是英文，中文不再出现
    expect(find.textContaining('Try again'), findsOneWidget,
        reason: '英文模式应显示 Try again');
    expect(find.textContaining('End game'), findsOneWidget,
        reason: '英文模式应显示 End game');
    expect(find.textContaining('再试一次'), findsNothing,
        reason: '英文模式不应残留中文按钮');
    expect(tester.takeException(), isNull, reason: '英文模式渲染不应抛异常');
  });
}
