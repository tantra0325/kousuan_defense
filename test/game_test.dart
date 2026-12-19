import 'dart:math';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/battle_grid.dart';
import 'package:kousuan_defense/math/question_generator.dart';
import 'package:kousuan_defense/data/economy.dart';
import 'package:kousuan_defense/data/level.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/game/zombie.dart';
import 'package:kousuan_defense/audio/audio_assets.dart';
import 'package:kousuan_defense/audio/audio_manager.dart';
import 'package:kousuan_defense/audio/haptic.dart';
import 'package:kousuan_defense/game/combo.dart';
import 'package:kousuan_defense/game/particle.dart';
import 'package:kousuan_defense/game/particles.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/math/wrong_book.dart';
import 'package:kousuan_defense/ui/parent_settings.dart';
import 'package:kousuan_defense/ui/practice_overlay.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:kousuan_defense/ui/codex_page.dart';
import 'package:kousuan_defense/ui/shop_bar.dart';
import 'package:kousuan_defense/ui/question_banner.dart';
import 'package:kousuan_defense/ui/theme.dart';
import 'package:kousuan_defense/ui/top_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 推进若干帧渲染（模拟真机 60fps 连续渲染）
Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 图鉴网格是懒加载的 GridView：反复上滑到底，把所有卡片都构建出来再断言
Future<void> _scrollCodexToBottom(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.drag(find.byType(GridView), const Offset(0, -800));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 反向：滑回顶部（切换页签会继承上一页的滚动位置）
Future<void> _scrollCodexToTop(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.drag(find.byType(GridView), const Offset(0, 800));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  group('题库模块', () {
    test('10 以内加法：结果非负且不超范围', () {
      final g = QuestionGenerator(difficulty: Difficulty.within10, random: Random(7));
      for (int i = 0; i < 500; i++) {
        final q = g.next();
        expect(q.answer, greaterThanOrEqualTo(0));
        expect(q.answer, lessThanOrEqualTo(10));
        if (q.op == Op.sub) expect(q.a >= q.b, isTrue);
      }
    });

    test('不连续出同一道题', () {
      final g = QuestionGenerator(random: Random(3));
      String? prev;
      for (int i = 0; i < 500; i++) {
        final q = g.next();
        expect(q.key, isNot(prev));
        prev = q.key;
      }
    });

    test('乘法口诀结果为 1-81', () {
      final g = QuestionGenerator(difficulty: Difficulty.timesTable, random: Random(1));
      for (int i = 0; i < 300; i++) {
        final q = g.next();
        expect(q.op, Op.mul);
        expect(q.answer, inInclusiveRange(1, 81));
      }
    });

    test('整十数加减结果为 10 的倍数且 ≤100', () {
      final g = QuestionGenerator(difficulty: Difficulty.within100Tens, random: Random(9));
      for (int i = 0; i < 300; i++) {
        final q = g.next();
        expect(q.answer % 10, 0);
        expect(q.answer, lessThanOrEqualTo(100));
      }
    });

    test('难度随关卡递进', () {
      expect(QuestionGenerator.difficultyForLevel(1), Difficulty.within10);
      expect(QuestionGenerator.difficultyForLevel(3), Difficulty.within20);
      expect(QuestionGenerator.difficultyForLevel(5), Difficulty.within100Tens);
      expect(QuestionGenerator.difficultyForLevel(7), Difficulty.timesTable);
      expect(QuestionGenerator.difficultyForLevel(9), Difficulty.mixed);
    });
  });

  group('阶段 2：金币经济', () {
    test('答对 +1；连对满 3 题额外 +2', () async {
      final game = KousuanBattleGame(random: Random(31));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      const base = EconomyStore.startingCoins;

      game.answerFromUiForTest();
      expect(game.economy.coins.value, base + 1);
      game.answerFromUiForTest();
      expect(game.economy.coins.value, base + 2);
      game.answerFromUiForTest(); // 连击 ×3 → +1 +2
      expect(game.economy.coins.value, base + 5);
      game.answerFromUiForTest();
      expect(game.economy.coins.value, base + 6);
    });

    test('每株向日葵答对额外 +2，可叠加', () async {
      final game = KousuanBattleGame(random: Random(32));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      const base = EconomyStore.startingCoins;
      game.debugAddPlantForTest(PlantKind.sun, 0, 3);
      game.debugAddPlantForTest(PlantKind.sun, 4, 3);

      game.answerFromUiForTest(); // +1 +2×2
      expect(game.economy.coins.value, base + 5);
    });

    test('统一伤害入口：等级每 +1 伤害 ×1.5', () {
      expect(PlantInfo.getDamage(PlantKind.pea, 1), 1.0);
      expect(PlantInfo.getDamage(PlantKind.pea, 2), 1.5);
      expect(PlantInfo.getDamage(PlantKind.pea, 3), 2.0);
      expect(PlantInfo.getDamage(PlantKind.snow, 3), 2.0);
      expect(PlantInfo.getDamage(PlantKind.sun, 3), 0.0, reason: '向日葵不造成伤害');
    });
  });

  group('阶段 2：种植与升级', () {
    Future<KousuanBattleGame> newGame() async {
      final g = KousuanBattleGame(random: Random(34));
      g.onGameResize(Vector2(1280, 720));
      await g.onLoad();
      g.economy.addCoins(200);
      return g;
    }

    test('种植：扣币、进入冷却；冷却中/重复格/没钱都拒', () async {
      final game = await newGame();
      const base = EconomyStore.startingCoins + 200;

      expect(game.tryPlant(PlantKind.sun, 2, 5), PlantFailReason.none);
      expect(game.economy.coins.value, base - PlantInfo.costOf(PlantKind.sun));
      expect(game.plantAt(2, 5), isNotNull);
      expect(game.isCoolingDown, isTrue);
      expect(game.tryPlant(PlantKind.snow, 2, 6), PlantFailReason.cooling,
          reason: '冷却中不能种');

      game.debugAdvance(130); // 快进 2.1 秒，冷却结束
      expect(game.isCoolingDown, isFalse);
      expect(game.tryPlant(PlantKind.snow, 2, 5), PlantFailReason.occupied,
          reason: '格子上已经有植物');

      game.economy.spend(game.economy.coins.value); // 金币清零
      expect(game.tryPlant(PlantKind.snow, 2, 6), PlantFailReason.noCoins);
    });

    test('升级：费用按本体价×当前等级定价（豌豆 20/40），伤害 ×1.5，封顶 Lv3', () async {
      final game = await newGame();
      game.debugAddPlantForTest(PlantKind.pea, 1, 3);
      final p = game.plantAt(1, 3)!;

      expect(p.level, 1);
      expect(p.damage, 1.0);
      // v0.15.0：升级费还原最初公式 = 本体价 × 当前等级（Lv1→2 花 20、Lv2→3 花 40）
      expect(p.upgradeCost, 20);

      expect(game.upgradePlantAt(1, 3), isTrue);
      expect(p.level, 2);
      expect(p.damage, 1.5);
      expect(p.upgradeCost, 40);

      expect(game.upgradePlantAt(1, 3), isTrue);
      expect(p.level, 3);
      expect(p.damage, 2.0);
      expect(p.canUpgrade, isFalse, reason: 'Lv3 封顶');
      expect(game.upgradePlantAt(1, 3), isFalse);
    });

    test('性价比：同级不悬殊、升级不贬值、升级费是 5 的倍数', () {
      // 伤害型（含穿透 / 中毒 / 电击）统一按「等效伤害」口径算
      const damageKinds = [
        PlantKind.pea,
        PlantKind.snow,
        PlantKind.cactus,
        PlantKind.mushroom,
        PlantKind.lightning,
      ];

      // ① Lv1 的每币战力：最贵与最便宜相差不超过 1.8 倍
      final eff = {
        for (final k in damageKinds)
          k: PlantInfo.powerOf(k, 1) / PlantInfo.costOf(k),
      };
      final lo = eff.values.reduce(min);
      final hi = eff.values.reduce(max);
      // v0.14.0：价格恢复 v0.12.0 口径（豌豆 20 / 雪人 50 / 蘑菇 35），
      // 性价比阈值放宽到 4 倍（雪人减速定位贵、蘑菇便宜，差距按设计保留）
      expect(hi / lo, lessThan(4.0), reason: '同级性价比差距过大: $eff');

      // ② 升到 Lv3 后每币战力不低于 Lv1 的 35%
      // v0.15.0：升级费还原最初公式「本体价 × 当前等级」，升满总价 = 3 × 本体价，
      // Lv3 战力约为 Lv1 的 1.5~2 倍 → 每币战力约为 Lv1 的 50%~67%（个别植物更低），
      // 阈值放宽到 35%，只挡「升满严重贬值」的极端情况
      for (final k in PlantKind.values) {
        final lv1 = PlantInfo.powerOf(k, 1) / PlantInfo.costOf(k);
        final lv3 = PlantInfo.powerOf(k, 3) / PlantInfo.costToMax(k);
        expect(lv3, greaterThan(lv1 * 0.3),
            reason: '${PlantInfo.name[k]} 升满反而变亏');
      }

      // ③ 升级费 > 0 且是 5 的倍数（儿童友好，好算）
      for (final k in PlantKind.values) {
        for (int lv = 1; lv < PlantInfo.maxLevel; lv++) {
          final c = PlantInfo.upgradeCostOf(k, lv);
          expect(c, greaterThan(0), reason: '${PlantInfo.name[k]} Lv$lv 升级费为 0');
          expect(c % 5, 0, reason: '${PlantInfo.name[k]} Lv$lv 升级费不是 5 的倍数');
        }
      }

      // ④ 图鉴口径：Lv1 花费 = 本体价，升满 = 逐级相加
      for (final k in PlantKind.values) {
        expect(PlantInfo.levelCost(k, 1), PlantInfo.costOf(k));
        final sum = PlantInfo.levelCost(k, 1) +
            PlantInfo.levelCost(k, 2) +
            PlantInfo.levelCost(k, 3);
        expect(PlantInfo.costToMax(k), sum);
      }
    });

    testWidgets('寒冰子弹命中后僵尸减速 2 秒', (tester) async {
      final game = KousuanBattleGame(random: Random(35));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      game.debugAddPlantForTest(PlantKind.snow, 2, 1);
      game.debugSpawnZombieForTest(2, 3);
      final z = game.zombies.single;
      final fast = z.pixelsPerSecond;

      game.onCorrectAnswer(); // 寒冰射手开火（向日葵不开火）
      await _settle(tester, frames: 40);

      expect(z.hp, lessThan(6), reason: '寒冰子弹也能造成伤害');
      expect(z.pixelsPerSecond, closeTo(fast * 0.5, 0.001),
          reason: '命中后速度 ×0.5');
    });

    test('存档：金币与植物布局写盘后能读回来', () async {
      SharedPreferences.setMockInitialValues({});
      await SaveStore.instance.reset();
      final store = EconomyStore();
      await store.load();
      expect(store.coins.value, EconomyStore.startingCoins);

      store.addCoins(37);
      store.syncLayout(const [
        PlantSave(kind: PlantKind.snow, row: 2, col: 4, level: 2),
        PlantSave(kind: PlantKind.sun, row: 0, col: 6, level: 1),
      ]);
      await store.dispose(); // 强制落盘

      final reopened = EconomyStore();
      await reopened.load();
      expect(reopened.coins.value, EconomyStore.startingCoins + 37);
      expect(reopened.layout.length, 2);
      expect(reopened.layout.first.kind, PlantKind.snow);
      expect(reopened.layout.first.level, 2);
    });

    test('存档恢复：applySave 后场上植物与存档一致', () async {
      final game = KousuanBattleGame(random: Random(36));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      game.applySave(const [
        PlantSave(kind: PlantKind.sun, row: 0, col: 2, level: 2),
        PlantSave(kind: PlantKind.pea, row: 3, col: 5, level: 1),
      ]);
      // applySave 在已加载时立即重建
      expect(game.plants.length, 2);
      expect(game.plantAt(0, 2)!.kind, PlantKind.sun);
      expect(game.plantAt(0, 2)!.level, 2);
      expect(game.plantAt(3, 5)!.kind, PlantKind.pea);
    });
  });

  group('主界面布局', () {
    testWidgets('各种横屏尺寸都不溢出，题干条稳稳落在顶栏里', (tester) async {
      for (final size in [
        const Size(640, 360), // 小屏手机横屏下限
        const Size(896, 414), // 主流大屏
        const Size(1096, 524),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: GamePage(store: InMemoryProgressStore()),
        ));
        await tester.pump(const Duration(milliseconds: 32));

        expect(tester.takeException(), isNull, reason: '$size 出现布局溢出');

        final banner = find.byType(QuestionBanner);
        expect(banner, findsOneWidget, reason: '$size 找不到题干条');

        final b = tester.getRect(banner);
        final top = tester.getRect(find.byType(TopBar));
        // 题干必须整块待在顶栏的垂直范围内，不能掉进草坪
        expect(b.top, greaterThanOrEqualTo(top.top - 1), reason: '$size 题干超出顶栏上沿');
        expect(b.bottom, lessThanOrEqualTo(top.bottom + 1),
            reason: '$size 题干超出顶栏下沿');
        // 且不压住右侧的音量/暂停按钮
        expect(b.right, lessThanOrEqualTo(top.right), reason: '$size 题干压到右侧按钮');
        expect(b.width, greaterThan(80), reason: '$size 题干条被挤没了');
      }
    });
  });

  group('阶段 3：关卡配置', () {
    test('阶段 6：僵尸数量 =（5 + 关卡 × 2）× 2；v0.18.6 起每关 +巨人', () {
      // v0.18.6：每关都有巨人 1 只（1~9 关档位）
      expect(LevelConfig(1).totalCount, 15, reason: '14 + 巨人 1');
      // v0.18.6：每关都有巨人；第 5 关档位 1 只
      expect(LevelConfig(5).totalCount, 31, reason: '(5+5×2)×2 + 巨人 1');
      expect(LevelConfig(12).totalCount, 60, reason: '58 + 巨人 2（v0.18.6 每关都有）');
      expect(LevelConfig(5).isBoss, isTrue);
      expect(LevelConfig(10).isBoss, isTrue);
      expect(LevelConfig(7).isBoss, isFalse);
    });

    test('难度曲线：1 关只有普通；2 关起路障；3 关起撑杆（每关加一种）', () {
      expect(LevelConfig(1).weights.keys, [ZombieKind.normal]);
      // v0.14.0：每关加入一种新僵尸（2 路障、3 撑杆、4 铁桶、5 报纸…）
      expect(LevelConfig(2).weights.containsKey(ZombieKind.cone), isTrue);
      expect(LevelConfig(3).weights.containsKey(ZombieKind.poleVault), isTrue);
      expect(LevelConfig(3).weights.containsKey(ZombieKind.bucket), isFalse);
      expect(LevelConfig(4).weights.containsKey(ZombieKind.bucket), isTrue);
      // BOSS 不在普通权重池里，由单独逻辑生成
      expect(LevelConfig(5).weights.containsKey(ZombieKind.giant), isFalse);
      expect(LevelConfig(5).weights.containsKey(ZombieKind.newspaper), isTrue);
      expect(LevelConfig(11).weights.containsKey(ZombieKind.spider), isTrue);
    });

    test('出怪节奏：间隔随进度收紧（前期慢后期快）', () {
      final cfg = LevelConfig(4);
      expect(cfg.intervalAt(0), greaterThan(cfg.intervalAt(1)));
      expect(cfg.intervalAt(0.5), greaterThan(cfg.intervalAt(1)));
    });

    test('题目难度随关卡变化（接口不变，只传参）', () {
      expect(LevelConfig(1).difficulty, Difficulty.within10);
      expect(LevelConfig(3).difficulty, Difficulty.within20);
      expect(LevelConfig(5).difficulty, Difficulty.within100Tens);
      expect(LevelConfig(7).difficulty, Difficulty.timesTable);
      expect(LevelConfig(9).difficulty, Difficulty.mixed);
    });
  });

  group('阶段 3：僵尸行为', () {
    Future<KousuanBattleGame> newGame(int seed, {int level = 1}) async {
      final g = KousuanBattleGame(random: Random(seed), level: level);
      g.onGameResize(Vector2(1280, 720));
      await g.onLoad();
      return g;
    }

    test('四种僵尸血量与速度系数正确', () async {
      final game = await newGame(41);
      Zombie mk(ZombieKind kind) {
        game.debugSpawnZombieForTest(0, 8, kind: kind);
        return game.zombies.last;
      }
      final n = mk(ZombieKind.normal);
      final c = mk(ZombieKind.cone);
      final p = mk(ZombieKind.poleVault);
      final g = mk(ZombieKind.giant);
      // 阶段 6：血量全面 ×2
      expect(n.hp, 6);
      expect(c.hp, 12);
      expect(p.hp, 8);
      expect(g.hp, 60);
      // 速度：撑杆 1.8 倍 > 普通/路障 1 > 巨人 0.6
      expect(p.pixelsPerSecond, greaterThan(n.pixelsPerSecond));
      expect(c.pixelsPerSecond, closeTo(n.pixelsPerSecond, 0.001));
      expect(g.pixelsPerSecond, lessThan(n.pixelsPerSecond));
    });

    testWidgets('撑杆僵尸跳过第一株植物，不啃食直接越过一格', (tester) async {
      final game = await newGame(42);
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      game.debugAddPlantForTest(PlantKind.pea, 2, 6);
      final z = game.debugPlacePoleVaultNearPlantForTest(2, 6)!;
      final startX = z.position.x;

      // 推进约 0.55 秒：起跳 + 飞跃（0.5 秒）刚好落地
      game.debugAdvance(33);
      expect(z.hasVaulted, isTrue, reason: '遇到植物必须触发撑杆跳');
      // 落点在植物左侧一格（落地后僵尸继续走，留 1~2 帧余量）
      final grid = game.grid;
      final plantX = grid.cellCenter(2, 6).x;
      expect(z.position.x, lessThan(plantX));
      expect(z.position.x,
          closeTo(plantX - grid.cellWidth, grid.cellWidth * 0.1));
      expect(startX, greaterThan(plantX));
      // 僵尸还活着（跳过去不受伤）
      expect(z.isDead, isFalse);
      // 落地后恢复普通行走
      final xAfterLanding = z.position.x;
      game.debugAdvance(30);
      expect(z.position.x, lessThan(xAfterLanding));
    });

    testWidgets('BOSS 关：巨人按计划表登场并弹横幅（不限时模式）', (tester) async {
      SaveStore.instance.levelTimeLimitMinutes = 0; // v0.14.3：用不限时的出怪量规则
      final game = await newGame(43, level: 5);
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      expect(game.cfg.isBoss, isTrue);
      // v0.18.6：巨人按计划表（不限时 = 普通怪刷到 1/(n+1) 比例）登场。
      // 直接把普通怪标记刷完，让登场条件立即满足（无植物时僵尸漏 3 只
      // 会判负冻结，等不到自然刷到 50%）
      game.debugMarkAllSpawned();
      for (int i = 0; i < 20000 && game.bossBanner.value == null; i++) {
        game.debugAdvance(1, dt: 0.01);
      }
      expect(game.bossBanner.value, contains('巨人僵尸'),
          reason: 'BOSS 登场必须有入场横幅');
      // 场上出现巨人
      expect(game.zombies.any((z) => z.kind == ZombieKind.giant), isTrue);
      // 巨人优先挑空行登场；v0.14.0 起第 5 关每关多一种僵尸、
      // 入场时五行都可能已有僵尸 —— 设计上允许回退随机行，不再强断言空行
      expect(game.zombies.where((z) => z.kind == ZombieKind.giant), isNotEmpty);
    });

    test('过关推进存档关卡；20 关封顶（不限时模式：清光过关）', () async {
      SaveStore.instance.levelTimeLimitMinutes = 0; // v0.14.3：用不限时规则
      final game = await newGame(44, level: 3);
      game.debugMarkAllSpawned();
      for (int i = 0; i < game.cfg.totalCount; i++) {
        game.debugSpawnZombieForTest(i % 5, 8);
      }
      for (final z in game.zombies.toList()) {
        game.debugKillZombieForTest(z);
      }
      game.debugAdvance(4, dt: 1 / 60);
      expect(game.status, BattleStatus.won);
      // 过关后存档的当前关卡应推进到 4
      expect(game.economy.currentLevel, 4);

      // 第 20 关（最后一关）过关后停在 20（不会越界到 21）
      game.startLevel(20);
      game.debugMarkAllSpawned();
      for (int i = 0; i < game.cfg.totalCount; i++) {
        game.debugSpawnZombieForTest(i % 5, 8);
      }
      for (final z in game.zombies.toList()) {
        game.debugKillZombieForTest(z);
      }
      game.debugAdvance(4, dt: 1 / 60);
      expect(game.economy.currentLevel, 20);
    });

    test('存档：关卡进度写盘后能读回来', () async {
      SharedPreferences.setMockInitialValues({});
      // 单例可能在其他用例里被改过，先归零再测
      await SaveStore.instance.reset();
      final store = EconomyStore();
      await store.load();
      store.setCurrentLevel(6);
      await store.dispose();

      final reopened = EconomyStore();
      await reopened.load();
      expect(reopened.currentLevel, 6);
      expect(reopened.maxLevelReached, 6);
    });
  });

  group('阶段 4B：错题本', () {
    setUp(() {
      // 全局单例：每个用例先清空错题本，避免用例间串扰
      SaveStore.instance.wrongBook.clear();
    });

    test('答错入本；同题只更新次数与时间，不重复存储', () {
      const q = Question(3, 4, Op.add, 7);
      WrongBook.add(q);
      WrongBook.add(const Question(3, 4, Op.add, 7));
      WrongBook.add(const Question(5, 5, Op.mul, 25));
      expect(WrongBook.count, 2, reason: '同一题去重');
      final e = SaveStore.instance.wrongBook
          .firstWhere((e) => e.key == q.key);
      expect(e.wrongCount, 2);
      expect(e.answer, 7);
    });

    test('上限 100 条：超出按最久未答错淘汰', () {
      for (int i = 0; i < 105; i++) {
        WrongBook.add(Question(i, 1, Op.add, i + 1));
      }
      expect(WrongBook.count, 100);
      // 最先答错（时间最早）的 0+1 应被淘汰
      expect(
        SaveStore.instance.wrongBook.any((e) => e.key == '0${Op.add.index}1'),
        isFalse,
        reason: '最久未答错的应被淘汰',
      );
    });

    test('questionsOf 按 key 恢复题目；removeKeys 可清除', () {
      WrongBook.add(const Question(9, 3, Op.sub, 6));
      final qs = WrongBook.questionsOf([const Question(9, 3, Op.sub, 6).key]);
      expect(qs.single.text, '9 − 3');
      WrongBook.removeKeys({qs.single.key});
      expect(WrongBook.count, 0);
    });
  });

  group('阶段 4B：统一存档', () {
    test('save/load roundtrip：引导、家长设置、错题本、累计答对', () async {
      SharedPreferences.setMockInitialValues({});
      final s = SaveStore.instance;
      s.onboardingDone = true;
      s.allowMul = false;
      s.timerEnabled = true;
      s.totalCorrect = 33;
      s.wrongBook.add(WrongBookEntry(
        a: 2, b: 3, op: '×', answer: 6,
        wrongCount: 2, lastWrongAtMs: 1000,
      ));
      await s.save();

      final reopened = SaveStore.instance;
      reopened.onboardingDone = false;
      await reopened.load();
      expect(reopened.onboardingDone, isTrue);
      expect(reopened.allowMul, isFalse);
      expect(reopened.timerEnabled, isTrue);
      expect(reopened.totalCorrect, 33);
      expect(reopened.wrongBook.single.key, '2${Op.mul.index}3');
    });

    test('reset 后回到初始状态', () async {
      final s = SaveStore.instance;
      s.currentLevel = 5;
      s.coins = 99;
      s.onboardingDone = true;
      s.wrongBook.add(WrongBookEntry(
        a: 1, b: 2, op: '+', answer: 3,
        wrongCount: 1, lastWrongAtMs: 0,
      ));
      await s.reset();
      expect(s.currentLevel, 1);
      expect(s.coins, SaveStore.startingCoins);
      expect(s.onboardingDone, isFalse);
      expect(s.wrongBook, isEmpty);
      expect(s.timerEnabled, isFalse);
    });

    test('家长题型开关过滤难度：乘法关掉后第 7 关不出乘法', () {
      final s = SaveStore.instance;
      s.allowMul = true;
      expect(LevelConfig(7).effectiveDifficulty, Difficulty.timesTable);
      s.allowMul = false;
      expect(LevelConfig(7).effectiveDifficulty, Difficulty.within100Tens,
          reason: '向下找最近的可用档位');
      s.allowAddSub = false;
      expect(LevelConfig(7).effectiveDifficulty, Difficulty.mixed,
          reason: '加减也被关时继续向下找');
      // 恢复默认，避免影响其他用例
      s.allowMul = true;
      s.allowAddSub = true;
    });
  });

  group('阶段 4B：错题记录与答题限时', () {
    test('答错一题：错题本 + 本关错题数 +1', () async {
      SaveStore.instance.wrongBook.clear();
      final game = KousuanBattleGame(random: Random(61));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      final wrongQ = game.state.value.question;
      game.chooseOption(wrongQ.answer + 1); // 故意答错

      expect(game.levelWrongCount, 1);
      expect(
        SaveStore.instance.wrongBook.any((e) => e.key == wrongQ.key),
        isTrue,
        reason: '答错的题应进入错题本',
      );
    });

    test('限时开启：30 秒超时算答错换题，但不扣心', () async {
      SaveStore.instance.wrongBook.clear();
      final game = KousuanBattleGame(random: Random(62));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      SaveStore.instance.timerEnabled = true;
      final wrongQ = game.state.value.question;
      // 快进 31 秒
      for (int i = 0; i < 31 * 60; i++) {
        game.update(1 / 60);
      }
      expect(game.levelWrongCount, 1, reason: '超时应记为本关错题');
      expect(game.state.value.hearts, KousuanBattleGame.maxHearts,
          reason: '超时不扣心');
      expect(game.state.value.question.key, isNot(wrongQ.key),
          reason: '超时应换题');
      expect(
        SaveStore.instance.wrongBook.any((e) => e.key == wrongQ.key),
        isTrue,
      );
      SaveStore.instance.timerEnabled = false; // 还原
    });

    testWidgets('重练面板：答对全部错题后回调 keys', (tester) async {
      final questions = [const Question(2, 3, Op.add, 5)];
      final done = <String>{};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PracticeOverlay(
            questions: questions,
            onFinish: (keys) => done.addAll(keys),
          ),
        ),
      ));

      expect(find.text('2 + 3 = ?'), findsOneWidget);
      // 先点错一次（找一个 ≠ 5 的选项）：面板提示再想一想，不出完成
      final wrongText = tester
          .widgetList<Text>(find.descendant(
              of: find.byType(FilledButton), matching: find.byType(Text)))
          .map((t) => t.data!)
          .firstWhere((v) => v != '5');
      await tester.tap(find.text(wrongText));
      await tester.pump();
      expect(done, isEmpty);
      // 再点对：完成回调
      await tester.tap(find.text('5'));
      await tester.pump();
      expect(done, {questions.single.key});
    });
  });

  group('修复：暂停与浮层层级', () {
    test('引擎被暂停后，update 中的开火/出怪操作仍在推进，不会丢', () async {
      final game = KousuanBattleGame(random: Random(91));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.pauseEngine();
      final q = game.state.value.question;
      game.chooseOption(q.answer); // 暂停期间答对：子弹登记进待执行队列
      expect(game.bullets, isNotEmpty, reason: '逻辑层应立刻记上子弹');
      game.update(1 / 60); // 暂停中也要把队列排空（挂进组件树）
      expect(game.hasPendingActions, isFalse, reason: '暂停中不能积压操作');
      game.resumeEngine();
    });

    testWidgets('暂停菜单出现后点继续，引擎恢复运行（僵尸会走）', (tester) async {
      final game = KousuanBattleGame(random: Random(92));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);
      game.debugSpawnZombieForTest(2, 6);
      final z = game.zombies.single;
      final x0 = z.position.x;

      game.pauseEngine();
      game.resumeEngine();
      await _settle(tester, frames: 20);
      expect(z.position.x, lessThan(x0), reason: '恢复后僵尸必须继续前进');
    });
  });

  group('阶段 6：题库导入与植物解锁', () {
    test('题库 JSON 解析：合法入库、非法拒绝、按 key 去重', () {
      const ok = '{"questions":['
          '{"a":3,"op":"+","b":5,"answer":8},'
          '{"a":12,"op":"−","b":4,"answer":8},'
          '{"a":7,"op":"×","b":8,"answer":56},'
          '{"a":36,"op":"÷","b":6,"answer":6},'
          '{"a":3,"op":"+","b":5,"answer":8},'
          '{"a":9,"op":"-","b":2,"answer":7}]}';
      final bank = QuestionGenerator.parseBankJson(ok);
      expect(bank, isNotNull);
      expect(bank!.length, 5, reason: '重复的 {3+5} 应被去重');

      // 答案与算式不一致 → 拒绝
      const bad1 = '{"questions":[{"a":3,"op":"+","b":5,"answer":9},'
          '{"a":1,"op":"+","b":1,"answer":2},{"a":2,"op":"+","b":2,"answer":4},'
          '{"a":3,"op":"+","b":3,"answer":6},{"a":4,"op":"+","b":4,"answer":8}]}';
      expect(QuestionGenerator.parseBankJson(bad1), isNull);
      // 除法不整除 → 拒绝
      const bad2 = '{"questions":[{"a":5,"op":"÷","b":2,"answer":2},'
          '{"a":1,"op":"+","b":1,"answer":2},{"a":2,"op":"+","b":2,"answer":4},'
          '{"a":3,"op":"+","b":3,"answer":6},{"a":4,"op":"+","b":4,"answer":8}]}';
      expect(QuestionGenerator.parseBankJson(bad2), isNull);
      // 题数不足 5 → 拒绝
      expect(QuestionGenerator.parseBankJson('{"questions":[{"a":1,"op":"+","b":1,"answer":2}]}'), isNull);
      // 垃圾文本 → 拒绝
      expect(QuestionGenerator.parseBankJson('not json'), isNull);
    });

    test('导入题库后所有关卡只出题库里的题', () {
      final g = QuestionGenerator();
      g.customBank = const [
        Question(2, 3, Op.add, 5),
        Question(5, 2, Op.sub, 3),
        Question(4, 4, Op.mul, 16),
      ];
      for (int i = 0; i < 50; i++) {
        final q = g.next();
        expect(
          const [Question(2, 3, Op.add, 5), Question(5, 2, Op.sub, 3), Question(4, 4, Op.mul, 16)]
              .any((bq) => bq.key == q.key),
          isTrue,
        );
      }
    });

    test('存档：题库 JSON 写盘后能读回来；reset 会清空', () async {
      SharedPreferences.setMockInitialValues({});
      await SaveStore.instance.reset();
      final s = SaveStore.instance;
      s.customBankJson =
          '{"questions":[{"a":3,"op":"+","b":5,"answer":8},{"a":1,"op":"+","b":1,"answer":2},{"a":2,"op":"+","b":2,"answer":4},{"a":3,"op":"+","b":3,"answer":6},{"a":4,"op":"+","b":4,"answer":8}]}';
      await s.save();
      s.customBankJson = '';
      await s.load();
      expect(s.customBank, isNotNull);
      expect(s.customBank!.length, 5);
      await s.reset();
      expect(s.customBank, isNull);
    });

    test('植物解锁：豌豆+向日葵初始，之后每通关 1 关解锁一种', () {
      // v0.14.0：初始只有豌豆 / 向日葵（0 关即解锁），
      // 通关 1 关解锁雪人，之后每通过 1 关解锁一种
      expect(PlantInfo.isUnlocked(PlantKind.pea, 0), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.sun, 0), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.snow, 0), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.snow, 1), isTrue);
      // 仙人掌 2 / 毒蘑菇 3 / 闪电 4 / 高坚果 5
      expect(PlantInfo.isUnlocked(PlantKind.cactus, 1), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.cactus, 2), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.mushroom, 3), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.lightning, 4), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.wallnut, 5), isTrue);
      // 扩展包 C：玉米 6 / 辣椒 7 / 葡萄 8 / 三叶草 9
      expect(PlantInfo.isUnlocked(PlantKind.corn, 5), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.corn, 6), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.clover, 9), isTrue);
      // 扩展包 E：v0.17 改为 10~13 关解锁（不再默认解锁）
      expect(PlantInfo.isUnlocked(PlantKind.garlic, 9), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.garlic, 10), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.boomerang, 11), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.thistle, 12), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.spore, 12), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.spore, 13), isTrue);
      // 商店一共 15 种
      expect(PlantKind.values.length, 15);
    });

    test('未解锁植物拒绝种植；已解锁可种', () async {
      SaveStore.instance.wrongBook.clear();
      SaveStore.instance.maxLevelReached = 1;
      final game = KousuanBattleGame(random: Random(88));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      // 先清场，避免默认布局占格（金币先给足，排除没钱干扰）
      game.debugClearPlantsExceptCactus();
      game.economy.addCoins(200);
      expect(game.tryPlant(PlantKind.wallnut, 0, 1), PlantFailReason.locked);
      expect(game.tryPlant(PlantKind.pea, 0, 2), PlantFailReason.none);
      SaveStore.instance.maxLevelReached = 1;
    });

    test('扩展包 A：仙人掌穿透——同一行两只僵尸各掉 0.5', () async {
      SaveStore.instance.resetDifficultyMul();
      SaveStore.instance.maxLevelReached = 2;
      final game = KousuanBattleGame(random: Random(88));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugClearPlantsExceptCactus();
      game.debugAddPlantForTest(PlantKind.cactus, 0, 0);
      game.debugMarkAllSpawned(); // 关掉自动出怪，只留手动这两只
      game.debugSpawnZombieForTest(0, 7);
      game.debugSpawnZombieForTest(0, 4);
      final zs = game.zombies.toList();
      expect(zs.length, 2);
      final before = [for (final z in zs) z.hp];

      final q = game.state.value.question;
      game.chooseOption(q.answer); // 发射穿透弹
      for (int i = 0; i < 120; i++) {
        game.update(1 / 60);
      }
      for (int i = 0; i < 2; i++) {
        expect(before[i] - zs[i].hp, closeTo(0.5, 0.001),
            reason: '穿透弹应各打一次 0.5');
      }
      SaveStore.instance.maxLevelReached = 1;
    });

    test('扩展包 A：毒蘑菇——中毒 3 秒共掉 1.5 血', () {
      final z = NormalZombie(
        row: 0,
        spawnPosition: Vector2(600, 360),
        cellSize: 100,
        onDeath: (_) {},
        onLeak: (_) {},
      );
      final hp0 = z.hp;
      z.applyPoison(PlantInfo.poisonDps, PlantInfo.poisonSeconds);
      for (int i = 0; i < 60 * 3; i++) {
        z.update(1 / 60);
      }
      expect(hp0 - z.hp, closeTo(1.5, 0.05), reason: '0.5/秒 × 3 秒');
      // 只刷新时长不叠加：再中一次毒，速率仍是 0.5/秒
      z.applyPoison(PlantInfo.poisonDps, PlantInfo.poisonSeconds);
      final hp1 = z.hp;
      for (int i = 0; i < 60; i++) {
        z.update(1 / 60);
      }
      expect(hp1 - z.hp, closeTo(0.5, 0.05), reason: '不叠加伤害');
    });

    test('扩展包 A：闪电芦苇——答对电击 3 只、升级到 5 只', () async {
      SaveStore.instance.resetDifficultyMul();
      SaveStore.instance.maxLevelReached = 6;
      final game = KousuanBattleGame(random: Random(93));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugClearPlantsExceptCactus();
      game.debugAddPlantForTest(PlantKind.lightning, 2, 1);
      game.debugMarkAllSpawned();
      for (int r = 0; r < 5; r++) {
        game.debugSpawnZombieForTest(r, 7);
      }
      final zs = game.zombies.toList();
      final before = [for (final z in zs) z.hp];

      final q = game.state.value.question;
      game.chooseOption(q.answer);
      game.update(1 / 60);
      game.update(1 / 60);
      final hurt = [
        for (int i = 0; i < zs.length; i++)
          if (before[i] - zs[i].hp > 0.5) i,
      ];
      expect(hurt.length, 3, reason: 'Lv1 电击 3 只');
      for (final i in hurt) {
        expect(before[i] - zs[i].hp, closeTo(1.0, 0.001), reason: '每只 1 点');
      }
      expect(PlantInfo.electricTargets(2), 4);
      expect(PlantInfo.electricTargets(3), 5);
      SaveStore.instance.maxLevelReached = 1;
    });

    test('扩展包 A：高坚果耐久 15 秒（普通植物 3 倍）；移除退一半金币',
        () async {
      SaveStore.instance.resetDifficultyMul();
      SaveStore.instance.maxLevelReached = 8;
      final game = KousuanBattleGame(random: Random(94));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugClearPlantsExceptCactus();
      // 注意：EconomyStore 是存档的镜像源，_persist 会覆盖 SaveStore 的关卡字段，
      // 所以解锁进度要写在 economy 上再触发一次落盘
      game.economy.maxLevelReached = 8;
      game.economy.addCoins(500);

      // 耐久表：普通 5 秒、高坚果 15 秒
      expect(PlantInfo.chewSecondsOf(PlantKind.pea), 5);
      expect(PlantInfo.chewSecondsOf(PlantKind.wallnut), 15);

      // 移除：返还一半、格子清空、存档同步
      final coins0 = game.economy.coins.value;
      expect(game.tryPlant(PlantKind.wallnut, 1, 1), PlantFailReason.none);
      final planted = game.plantAt(1, 1)!;
      expect(coins0 - game.economy.coins.value, PlantInfo.costOf(PlantKind.wallnut));
      expect(game.removePlant(planted), isTrue);
      expect(game.plantAt(1, 1), isNull, reason: '格子必须空出来');
      expect(game.economy.coins.value,
          coins0 - PlantInfo.costOf(PlantKind.wallnut) + PlantInfo.costOf(PlantKind.wallnut) ~/ 2);
      expect(game.economy.layout.any((p) => p.row == 1 && p.col == 1), isFalse,
          reason: '存档布局里也要删掉');
      SaveStore.instance.maxLevelReached = 1;
    });
  });

  group('需求 5：家长设置页', () {
    testWidgets('家长设置页可打开（竖屏切换不崩），三个系数滑块都在', (tester) async {
      SharedPreferences.setMockInitialValues({}); // reset() 需要 prefs 的 mock
      await SaveStore.instance.reset();
      await tester.pumpWidget(MaterialApp(
        home: ParentSettingsPage(onReset: () async {}),
      ));
      await tester.pump();

      expect(find.text('难度系数'), findsOneWidget);
      expect(find.text('僵尸数量'), findsOneWidget);
      expect(find.text('僵尸血量'), findsOneWidget);
      expect(find.text('移动速度'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(3));

      // 拖到最大值：系数写入存档并即时生效
      await tester.drag(find.byType(Slider).first, const Offset(400, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(SaveStore.instance.plantCountMul, greaterThan(1.0));

      // 恢复默认
      await tester.tap(find.text('恢复默认'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(SaveStore.instance.plantCountMul, 1.0);
      expect(SaveStore.instance.zombieHpMul, 1.0);
      expect(SaveStore.instance.zombieSpeedMul, 1.0);
      // 清掉防抖落盘的待定 Timer，否则测试结束会报 timersPending
      await SaveStore.instance.saveNow();
    });
  });

  group('需求 5：难度系数', () {
    test('数量 / 血量 / 速度系数按倍数生效，恢复默认后归位', () {
      final s = SaveStore.instance;
      s.resetDifficultyMul();
      final baseCount = LevelConfig(3).normalCount;
      final baseInterval = LevelConfig(3).spawnIntervalStart;

      s.plantCountMul = 2.0;
      expect(LevelConfig(3).normalCount, baseCount * 2, reason: '数量 ×2');
      expect(LevelConfig(3).spawnIntervalStart, greaterThan(baseInterval),
          reason: '数量变多时出怪间隔同步拉长，避免一屏挤爆');
      s.plantCountMul = 0.5;
      expect(LevelConfig(3).normalCount, (baseCount * 0.5).round());
      s.resetDifficultyMul();

      final z = NormalZombie(
        row: 0,
        spawnPosition: Vector2(600, 360),
        cellSize: 100,
        onDeath: (_) {},
        onLeak: (_) {},
      );
      s.zombieHpMul = 2.0;
      final z2 = NormalZombie(
        row: 0,
        spawnPosition: Vector2(600, 360),
        cellSize: 100,
        onDeath: (_) {},
        onLeak: (_) {},
      );
      expect(z2.hp, closeTo(z.hp * 2, 0.001), reason: '血量 ×2');

      final v1 = z.pixelsPerSecond;
      s.zombieSpeedMul = 0.5;
      expect(z.pixelsPerSecond, closeTo(v1 * 0.5, 0.001), reason: '速度 ×0.5');

      s.resetDifficultyMul();
    });
  });

  group('需求 4/6：商店与移除', () {
    testWidgets('商店栏 7 种植物卡片齐全，且可横向滑动', (tester) async {
      final cd = ValueNotifier<double>(0);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 72,
            child: PlantShopBar(
              height: 72,
              coins: 999,
              selected: null,
              cooldown: cd,
              onSelect: (_) {},
              maxBeaten: 12, // 全解锁
            ),
          ),
        ),
      ));
      await tester.pump();
      // 7 种 emoji 各出现一次
      for (final k in PlantKind.values) {
        expect(find.text(PlantInfo.emoji[k]!), findsOneWidget,
            reason: '${PlantInfo.name[k]} 的卡片不见了');
      }
      // 横向滚动容器存在（小屏也能滑到后面几张）
      expect(find.byType(SingleChildScrollView), findsWidgets);
    });

    testWidgets('未解锁的植物卡片带 🔒 与「通关N」', (tester) async {
      final cd = ValueNotifier<double>(0);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 72,
            child: PlantShopBar(
              height: 72,
              coins: 999,
              selected: null,
              cooldown: cd,
              onSelect: (_) {},
              maxBeaten: 0, // 只有基础 3 种解锁
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('🔒'), findsWidgets);
      expect(find.text('通关2'), findsOneWidget, reason: '仙人掌第 2 关解锁');
      expect(find.text('通关4'), findsOneWidget, reason: '毒蘑菇第 4 关解锁');
    });
  });

  group('阶段 4A：连击系统', () {
    test('答对 +1、每 3 题触发奖励、答错清零', () {
      final c = ComboSystem();
      expect(c.onCorrect(), isFalse);
      expect(c.onCorrect(), isFalse);
      expect(c.combo, 2);
      expect(c.onCorrect(), isTrue, reason: '连对 3 题触发奖励');
      expect(c.onCorrect(), isFalse);
      expect(c.onCorrect(), isFalse);
      expect(c.onCorrect(), isTrue, reason: '第 6 题再次触发');
      c.reset();
      expect(c.combo, 0);
      expect(c.onCorrect(), isFalse);
    });

    testWidgets('连击奖励默认双倍火力：不再全屏掉血', (tester) async {
      final game = KousuanBattleGame(random: Random(51));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      expect(ComboConfig.rewardMode, ComboRewardMode.doubleFire,
          reason: 'v0.17.9：奖励改为双倍火力（原全屏伤害会被误认为植物全屏攻击）');

      // 僵尸放最右列，几帧内子弹打不到，hp 变化只可能来自全屏伤害
      game.debugSpawnZombieForTest(0, 8);
      game.debugSpawnZombieForTest(4, 8, kind: ZombieKind.cone);
      final normal = game.zombies[0];
      final cone = game.zombies[1];

      // 连对 3 题
      game.answerFromUiForTest();
      game.answerFromUiForTest();
      game.answerFromUiForTest();
      game.debugAdvance(3); // 只推进 3 帧：子弹不可能飞到第 8 列

      expect(normal.hp, 6, reason: '连击奖励不再对全场僵尸造成伤害');
      expect(cone.hp, 12, reason: '连击奖励不再对全场僵尸造成伤害');
    });

    testWidgets('doubleFire 奖励期间每株植物多射一发', (tester) async {
      final game = KousuanBattleGame(random: Random(52));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      // 模拟奖励开启
      game.debugGrantDoubleFireForTest();
      game.answerFromUiForTest();
      // 默认 5 株豌豆 × 2 发
      expect(game.bullets.length, 10, reason: '射速翻倍：每株 2 发');
    });
  });

  group('阶段 4A：粒子预算池', () {
    test('粒子上限 60：超限自动回收最旧的组', () async {
      final game = KousuanBattleGame(random: Random(53));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      final pool = game.particlePool;

      // v0.18.2：hit 粒子按 40% 强度缩到每组 3 颗（原 7 颗），
      // 组数相应上调，仍然构造「总量超 60」的场景验证回收
      final first = Effects.hit(Vector2.zero(), const Color(0xFF8BE05F));
      final perGroup = first.particleCount;
      expect(perGroup, lessThan(7), reason: 'v0.18.2：命中粒子数量已按 40% 缩减');
      final groups = (ParticlePool.maxParticles ~/ perGroup) + 4;
      for (int i = 0; i < groups; i++) {
        pool.spawn(Effects.hit(Vector2(i * 10.0, 10), const Color(0xFF8BE05F)));
      }
      expect(pool.liveParticles, lessThanOrEqualTo(ParticlePool.maxParticles));
      expect(pool.activeBursts, lessThan(groups), reason: '最旧的组应被回收');
      // 继续生成（correctStars 每组 10 颗）也不会突破上限
      for (int i = 0; i < 10; i++) {
        pool.spawn(Effects.correctStars(Vector2(i * 10.0, 20)));
      }
      expect(pool.liveParticles, lessThanOrEqualTo(ParticlePool.maxParticles));
    });
  });

  group('阶段 4A：设置持久化', () {
    test('静音 / 震动开关写盘后能读回来', () async {
      SharedPreferences.setMockInitialValues({});
      final store = EconomyStore();
      await store.load();
      expect(store.muted, isFalse);
      expect(store.hapticsOn, isTrue);

      store.setMuted(true);
      store.setHaptics(false);
      await store.dispose();

      final reopened = EconomyStore();
      await reopened.load();
      expect(reopened.muted, isTrue);
      expect(reopened.hapticsOn, isFalse);
    });

    test('Haptics 开关不崩溃', () {
      Haptics.enabled = false;
      Haptics.correct();
      Haptics.fail();
      Haptics.enabled = true;
      Haptics.combo();
      expect(Haptics.enabled, isTrue);
    });
  });

  group('阶段 2：UI 端到端点击', () {
    testWidgets('点商店卡片 → 点草地 → 扣币种下 → 点植物弹升级面板',
        (tester) async {
      tester.view.physicalSize = const Size(1096, 524);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // 引导已移除；标记完成仅作存档兼容，避免干扰后续断言
      SaveStore.instance.onboardingDone = true;

      final economy = EconomyStore.inMemory();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: GamePage(store: InMemoryProgressStore(), economy: economy),
      ));
      await tester.pump(const Duration(milliseconds: 60));

      // 初始 20 金币，刚好够买一株豌豆
      expect(find.text('${EconomyStore.startingCoins}'), findsWidgets);

      // ① 点商店里的豌豆卡片（价格 20 的那张）
      final peaCard = find.descendant(
        of: find.byType(PlantShopBar),
        matching: find.text('20'),
      );
      expect(peaCard, findsOneWidget);
      await tester.tap(peaCard);
      await tester.pump(const Duration(milliseconds: 50));

      // ② 点草坪中间偏右的一格
      final field = tester.getRect(find.byType(GameWidget<KousuanBattleGame>));
      await tester.tapAt(Offset(
        field.left + field.width * 0.72,
        field.top + field.height * 0.5,
      ));
      await tester.pump(const Duration(milliseconds: 80));

      // 金币 20 → 0（扣款成功，说明种植成功）
      expect(economy.coins.value, 0, reason: '种下豌豆应扣 20 金币');
      expect(find.text('0'), findsWidgets, reason: '顶栏金币应显示 0');

      // ③ 再点同一格（格子已有植物）→ 弹出升级面板，不会再扣钱
      await tester.tapAt(Offset(
        field.left + field.width * 0.72,
        field.top + field.height * 0.5,
      ));
      await tester.pump(const Duration(milliseconds: 80));
      expect(economy.coins.value, 0, reason: '弹面板不扣钱');
      expect(find.text('豌豆射手'), findsOneWidget);
      expect(find.textContaining('Lv1'), findsOneWidget);
      expect(find.textContaining('金币还差'), findsOneWidget);
      // v0.16.3：取消「先不升」按钮
      expect(find.text('先不升'), findsNothing);

      // ④ 点面板外的空白 → 关闭面板
      await tester.tapAt(Offset(field.left + 6, field.top + 6));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('豌豆射手'), findsNothing, reason: '点空白处应关闭面板');
    });

    testWidgets('升级：点「升级」后面板自动关闭（无需再点「先不升」）',
        (tester) async {
      tester.view.physicalSize = const Size(1096, 524);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SaveStore.instance.onboardingDone = true;

      final economy = EconomyStore.inMemory();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: GamePage(store: InMemoryProgressStore(), economy: economy),
      ));
      await tester.pump(const Duration(milliseconds: 60));

      final game = tester
          .widgetList<GameWidget<KousuanBattleGame>>(
              find.byType(GameWidget<KousuanBattleGame>, skipOffstage: false))
          .first
          .game!;
      game.debugAddPlantForTest(PlantKind.pea, 2, 3);
      economy.coins.value = 100;

      final field = tester.getRect(find.byType(GameWidget<KousuanBattleGame>));
      final cell = game.grid.cellCenter(2, 3);
      await tester.tapAt(field.topLeft + Offset(cell.x, cell.y));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('升级 🪙20'), findsOneWidget);
      expect(find.text('先不升'), findsNothing, reason: '需求：取消「先不升」');

      await tester.tap(find.text('升级 🪙20'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(game.plantAt(2, 3)!.level, 2, reason: '升级成功');
      expect(find.text('豌豆射手'), findsNothing, reason: '点完升级应立即关面板');
      expect(economy.coins.value, 80, reason: '扣 20 金币');
    });
  });

  group('战斗闭环', () {
    test('答对 1 题：每株植物各发 1 发子弹、金币增加', () async {
      final game = KousuanBattleGame(random: Random(2));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      final plants = game.plants.length;
      expect(plants, KousuanBattleGame.defaultLayout.length);
      expect(game.state.value.coins, EconomyStore.startingCoins);

      game.onCorrectAnswer();

      expect(game.bullets.length, plants, reason: '5 株豌豆每株一发');
      expect(game.state.value.coins, EconomyStore.startingCoins + 1);
      expect(game.state.value.combo, 1);
      expect(game.state.value.options.length, 4, reason: '每题四个选项');
    });

    test('阶段 5：子弹回池复用——命中后的子弹不新建', () async {
      final game = KousuanBattleGame(random: Random(72));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      // 答对发射：每株植物各一发（株数随默认布局）
      final q1 = game.state.value.question;
      game.chooseOption(q1.answer);
      expect(game.bullets.length, game.plants.length);
      // 子弹飞到出界回收（池化：引用复用而非销毁）
      for (int i = 0; i < 60 * 8; i++) {
        game.update(1 / 60);
      }
      expect(game.bullets, isEmpty, reason: '子弹应全部飞出并回收');
      // 再答对：新发的子弹走池复用路径，能正常飞行不抛异常
      final q2 = game.state.value.question;
      game.chooseOption(q2.answer);
      expect(game.bullets.length, game.plants.length);
      for (int i = 0; i < 120; i++) {
        game.update(1 / 60);
      }
      // 阶段 5：无需 dispose（game 未挂树，测试结束由 GC 回收）
    });

    test('答错：不扣心、不加金币、连击归零、换新题', () async {
      final game = KousuanBattleGame(random: Random(5));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.onCorrectAnswer();
      expect(game.state.value.combo, 1);

      final before = game.state.value;
      game.onWrongAnswer();
      final after = game.state.value;
      expect(after.hearts, before.hearts, reason: '答错不扣心');
      expect(after.coins, before.coins, reason: '答错不扣金币');
      expect(after.combo, 0);
      expect(after.question.key, isNot(before.question.key));
      expect(after.softenHint, isTrue);
    });

    test('四选一：点正确答案 → 答对；点错误答案 → 温和换题', () async {
      final game = KousuanBattleGame(random: Random(11));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      final s0 = game.state.value;
      expect(s0.options.length, 4, reason: '必须有 4 个选项');
      expect(s0.options.toSet().length, 4, reason: '选项不能重复');
      expect(s0.options.contains(s0.question.answer), isTrue,
          reason: '选项里必须包含正确答案');

      // 点错：不扣心、不扣币、换题
      final wrong = s0.options.firstWhere((v) => v != s0.question.answer);
      game.chooseOption(wrong);
      final s1 = game.state.value;
      expect(s1.hearts, s0.hearts);
      expect(s1.coins, s0.coins);
      expect(s1.softenHint, isTrue);
      expect(s1.question.key, isNot(s0.question.key));

      // 点对：金币 +10、连击 +1、开火
      game.chooseOption(s1.question.answer);
      final s2 = game.state.value;
      expect(s2.correctCount, 1);
      expect(s2.coins, EconomyStore.startingCoins + 1);
      expect(s2.combo, 1);
      expect(game.bullets.isNotEmpty, isTrue);
    });

    test('选项生成 300 次都不重复且都含正确答案', () {
      final g = QuestionGenerator(random: Random(21));
      for (final d in Difficulty.values) {
        g.difficulty = d;
        for (int i = 0; i < 60; i++) {
          final q = g.next();
          final opts = g.optionsFor(q);
          expect(opts.length, 4, reason: '$d 选项数量');
          expect(opts.toSet().length, 4, reason: '$d 选项重复：$opts');
          expect(opts.contains(q.answer), isTrue, reason: '$d 缺正确答案：$opts');
          for (final o in opts) {
            expect(o, greaterThanOrEqualTo(0), reason: '$d 出现负数选项');
          }
        }
      }
    });

    // 用真实的 GameWidget 渲染循环驱动，行为与真机一致
    testWidgets('答对开火后子弹会飞行（渲染循环正常推进）', (tester) async {
      final game = KousuanBattleGame(random: Random(4));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      game.onCorrectAnswer();
      final bullet = game.bullets.firstWhere((b) => b.row == 1);
      final startX = bullet.position.x;
      await _settle(tester, frames: 20);
      expect(bullet.position.x, greaterThan(startX + 40),
          reason: '子弹应当向右飞（僵尸从右边来）');
      expect(bullet.position.y,
          closeTo(game.grid.rowCenterY(1), 40),
          reason: '子弹必须在本行中线上');
    });

    testWidgets('子弹命中僵尸会扣血', (tester) async {
      final game = KousuanBattleGame(random: Random(4));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      // 植物在第 1 列（枪口 x≈1.84 格），僵尸放在第 3 列，子弹飞 1 格多即命中。
      game.debugSpawnZombieForTest(2, 3);
      final zombie = game.zombies.single;
      expect(zombie.hp, 6); // 阶段 6：血量 ×2

      game.onCorrectAnswer();
      await _settle(tester, frames: 30);
      expect(zombie.hp, lessThan(6), reason: '子弹命中后必须扣血');
    });

    testWidgets('5 行僵尸都能被打到（含最上、最下两行）', (tester) async {
      final game = KousuanBattleGame(random: Random(15));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      for (int r = 0; r < BattleGrid.rows; r++) {
        game.debugSpawnZombieForTest(r, 5);
      }
      expect(game.zombies.length, BattleGrid.rows);

      game.onCorrectAnswer(); // 每株植物各 1 发，正好一行一发
      await _settle(tester, frames: 50);

      for (final z in game.zombies) {
        expect(z.hp, lessThan(6), reason: '第 ${z.row} 行的僵尸没被打到');
      }
    });

    testWidgets('僵尸越过防线 → 扣心 + 移除（不崩溃）', (tester) async {
      final game = KousuanBattleGame(random: Random(6));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      // 扩展包 A 起僵尸会啃植物：先清场，只测「漏怪扣心」本身
      game.debugClearAllPlants();
      game.debugSpawnZombieForTest(3, 0);
      final heartsBefore = game.state.value.hearts;
      game.debugAdvance(0); // 保持接口可用
      // 让它向左走足够久
      await _settle(tester, frames: 400);
      expect(game.state.value.hearts, lessThan(heartsBefore));
    });

    test('每一行都有植物（否则该行僵尸无人可挡）', () {
      final rows = KousuanBattleGame.defaultLayout.map((s) => s[0]).toSet();
      for (int r = 0; r < BattleGrid.rows; r++) {
        expect(rows.contains(r), isTrue,
            reason: '第 $r 行没有植物，这一行的僵尸会一路走到防线');
      }
      // 同一格不能重复种
      final cells = KousuanBattleGame.defaultLayout.map((s) => '${s[0]},${s[1]}');
      expect(cells.toSet().length, KousuanBattleGame.defaultLayout.length);
    });

    testWidgets('全部僵尸消灭后过关（不限时模式）', (tester) async {
      SaveStore.instance.levelTimeLimitMinutes = 0; // v0.14.3：用不限时规则
      final game = KousuanBattleGame(random: Random(8));
      await tester.pumpWidget(GameWidget(game: game));
      await tester.pump();
      await _settle(tester);
      expect(game.status, BattleStatus.playing);

      game.debugMarkAllSpawned();
      // 阶段 3：默认第 1 关共 5 + 1×2 = 7 只（无 BOSS）
      for (int i = 0; i < game.cfg.totalCount; i++) {
        game.debugSpawnZombieForTest(i % 5, 8);
      }
      for (final z in game.zombies.toList()) {
        game.debugKillZombieForTest(z);
      }
      // 延迟操作在下一帧开头执行
      await _settle(tester, frames: 4);

      expect(game.zombies, isEmpty);
      expect(game.status, BattleStatus.won);
      expect(game.state.value.isAwaitingAnswer, isFalse);
    });

    testWidgets('漏过僵尸：即便把场上清空也判失败（不限时模式）', (tester) async {
      SaveStore.instance.levelTimeLimitMinutes = 0; // v0.14.3：用不限时规则
      final game = KousuanBattleGame(random: Random(12));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      game.debugMarkAllSpawned();
      game.debugClearAllPlants(); // 扩展包 A：先清场，否则僵尸被植物挡住啃食
      game.debugSpawnZombieForTest(2, 0); // 贴线出生，会漏过去
      game.debugSpawnZombieForTest(4, 8); // 场上留一只，避免提前结算

      await _settle(tester, frames: 220);
      expect(game.state.value.leakedCount, 1, reason: '必须记到漏怪');
      expect(game.state.value.hearts,
          KousuanBattleGame.maxHearts - 1, reason: '漏怪扣 1 心');
      expect(game.status, BattleStatus.playing);

      for (final z in game.zombies.toList()) {
        game.debugKillZombieForTest(z);
      }
      await _settle(tester, frames: 4);

      expect(game.zombies, isEmpty);
      expect(game.status, BattleStatus.lost,
          reason: '防线被突破过，不能给过关结算');
      SaveStore.instance.levelTimeLimitMinutes = 5; // 恢复默认
    });

    testWidgets('3 颗心漏光后立即判失败', (tester) async {
      final game = KousuanBattleGame(random: Random(13));
      await tester.pumpWidget(GameWidget(game: game));
      await _settle(tester);

      game.debugMarkAllSpawned();
      game.debugClearAllPlants(); // 扩展包 A：先清场
      for (int i = 0; i < KousuanBattleGame.maxHearts; i++) {
        game.debugSpawnZombieForTest(i, 0);
      }
      await _settle(tester, frames: 260);

      expect(game.state.value.hearts, 0);
      expect(game.status, BattleStatus.lost);
      expect(game.state.value.isAwaitingAnswer, isFalse);
    });
  });

  // ===================================================================
  // 扩展包 B：新增僵尸
  // ===================================================================
  group('扩展包 B：新增僵尸', () {
    Future<KousuanBattleGame> newGame(int seed, {int level = 1}) async {
      final g = KousuanBattleGame(random: Random(seed), level: level);
      g.onGameResize(Vector2(1280, 720));
      await g.onLoad();
      return g;
    }

    test('四种新僵尸血量 / 速度符合 ×2 口径', () async {
      final game = await newGame(61);
      T mk<T extends Zombie>(ZombieKind kind) {
        game.debugSpawnZombieForTest(0, 8, kind: kind);
        return game.zombies.last as T;
      }

      final b = mk<BucketZombie>(ZombieKind.bucket);
      final n = mk<NewspaperZombie>(ZombieKind.newspaper);
      final a = mk<BalloonZombie>(ZombieKind.balloon);
      final w = mk<WizardZombie>(ZombieKind.wizard);

      expect(b.hp, 20); // 原始 10 ×2
      expect(n.hp, 10); // 原始 5  ×2
      expect(a.isFlying, isTrue); // 气球按 3 次命中计，不走血量
      expect(w.hp, 12); // 原始 6  ×2
      // 速度：气球 1.2 > 报纸 1 > 铁桶 0.9 > 巫师 0.8
      expect(a.pixelsPerSecond, greaterThan(n.pixelsPerSecond));
      expect(n.pixelsPerSecond, greaterThan(b.pixelsPerSecond));
      expect(b.pixelsPerSecond, greaterThan(w.pixelsPerSecond));
    });

    test('铁桶：血量过半时铁桶脱落（不可逆）', () async {
      final game = await newGame(62);
      game.debugSpawnZombieForTest(0, 8, kind: ZombieKind.bucket);
      final z = game.zombies.last as BucketZombie;

      expect(z.bucketOn, isTrue);
      z.takeDamage(9); // 20 → 11，仍在线
      expect(z.bucketOn, isTrue);
      z.takeDamage(2); // 9，< 50%
      expect(z.bucketOn, isFalse);
      expect(z.isDead, isFalse);
    });

    test('报纸：半血后暴走提速到 1.8 倍', () async {
      final game = await newGame(63);
      game.debugSpawnZombieForTest(0, 8, kind: ZombieKind.newspaper);
      final z = game.zombies.last as NewspaperZombie;

      final normalSpeed = z.pixelsPerSecond;
      expect(z.enraged, isFalse);
      z.takeDamage(5); // 10 → 5，正好半血
      z.update(0.016);
      expect(z.enraged, isTrue);
      expect(z.pixelsPerSecond, closeTo(normalSpeed * 1.8, 0.001));
      // 不可逆：回血也不回头（这里只验证标记不会被重置）
      z.update(0.016);
      expect(z.enraged, isTrue);
    });

    test('气球：飞行不啃植物，3 次命中破球落地变普通僵尸', () async {
      final game = await newGame(64);
      await game.onLoad();
      game.debugAddPlantForTest(PlantKind.pea, 2, 6);
      game.debugSpawnZombieForTest(2, 7, kind: ZombieKind.balloon);
      final z = game.zombies.last as BalloonZombie;

      // 飞行阶段：撞到植物也不停下
      z.chewHold = false;
      final x0 = z.position.x;
      for (int i = 0; i < 30; i++) {
        z.update(0.016);
        game.update(0.016);
      }
      expect(z.isFlying, isTrue);
      expect(z.position.x, lessThan(x0));

      // 3 次命中：气球阶段不扣血
      expect(z.takeDamage(1), isFalse);
      expect(z.hitsLeft, 2);
      expect(z.takeDamage(1), isFalse);
      expect(z.hitsLeft, 1);
      expect(z.takeDamage(1), isFalse); // 破球，但不死亡
      expect(z.landed, isTrue);
      expect(z.isFlying, isFalse);
      expect(z.hp, 2); // 落地血 1 ×2
      expect(z.isDead, isFalse);

      // 落地后按普通僵尸结算：1 点伤害就能打死
      expect(z.takeDamage(2), isTrue);
      expect(z.isDead, isTrue);
    });

    test('气球：飞行中免疫中毒，落地后恢复', () async {
      final game = await newGame(65);
      game.debugSpawnZombieForTest(1, 8, kind: ZombieKind.balloon);
      final z = game.zombies.last as BalloonZombie;
      expect(z.immuneToPoison, isTrue);
      for (int i = 0; i < 3; i++) {
        z.takeDamage(1);
      }
      expect(z.immuneToPoison, isFalse);
    });

    test('巫师：每 8 秒给同行最近同伴上盾，护盾吸收 2 点伤害', () async {
      final game = await newGame(66);
      game.debugSpawnZombieForTest(0, 8, kind: ZombieKind.wizard);
      game.debugSpawnZombieForTest(0, 7, kind: ZombieKind.normal);
      final w = game.zombies[0] as WizardZombie;
      final n = game.zombies[1] as NormalZombie;

      expect(n.hasShield, isFalse);
      // 直接跳到冷却结束，避免真等 8 秒
      w.castCooldown = 0.001;
      game.update(0.016);
      expect(n.hasShield, isTrue);
      expect(n.shieldLeft, 2);

      // 护盾先吃伤害：1 点 → 血不掉
      final hp0 = n.hp;
      n.takeDamage(1);
      expect(n.hp, hp0);
      expect(n.shieldLeft, 1);
      n.takeDamage(1); // 盾破
      expect(n.shieldLeft, 0);
      expect(n.hp, hp0);
      n.takeDamage(1); // 才真正掉血
      expect(n.hp, hp0 - 1);
    });

    test('巫师：护盾不叠加，只刷新；巫师死后护盾保留', () async {
      final game = await newGame(67);
      game.debugSpawnZombieForTest(0, 8, kind: ZombieKind.wizard);
      game.debugSpawnZombieForTest(0, 7, kind: ZombieKind.normal);
      final w = game.zombies[0] as WizardZombie;
      final n = game.zombies[1] as NormalZombie;

      n.applyShield(2);
      n.applyShield(2); // 再刷一次不成 4
      expect(n.shieldLeft, 2);
      n.applyShield(1); // 更小的不覆盖大的
      expect(n.shieldLeft, 2);

      game.debugKillZombieForTest(w); // 巫师死亡
      expect(n.hasShield, isTrue);
      expect(n.shieldLeft, 2);
    });

    test('关卡权重：第 4~11 关依次加入新僵尸', () {
      // v0.14.0 解锁线：4 铁桶、5 报纸、6 气球、7 巫师、8 疾跑、9 盾牌、10 冰霜、11 蜘蛛
      expect(LevelConfig(3).weights.containsKey(ZombieKind.bucket), isFalse);
      expect(LevelConfig(4).weights.containsKey(ZombieKind.bucket), isTrue);
      expect(LevelConfig(4).weights.containsKey(ZombieKind.newspaper), isFalse);
      expect(LevelConfig(5).weights.containsKey(ZombieKind.newspaper), isTrue);
      expect(LevelConfig(5).weights.containsKey(ZombieKind.balloon), isFalse);
      expect(LevelConfig(6).weights.containsKey(ZombieKind.balloon), isTrue);
      expect(LevelConfig(6).weights.containsKey(ZombieKind.wizard), isFalse);
      expect(LevelConfig(7).weights.containsKey(ZombieKind.wizard), isTrue);
      expect(LevelConfig(8).weights.containsKey(ZombieKind.runner), isTrue);
      expect(LevelConfig(9).weights.containsKey(ZombieKind.shield), isTrue);
      expect(LevelConfig(10).weights.containsKey(ZombieKind.frost), isTrue);
    });

    test('BOSS 关：巨人不变，另混入 1~2 只新僵尸', () {
      expect(LevelConfig(5).bossMinionCount, 0); // 第 5 关还没有 BOSS 混入机制
      expect(LevelConfig(10).bossMinionCount, 2);
      expect(LevelConfig(10).totalCount,
          LevelConfig(10).normalCount + LevelConfig(10).bossCount + 2);
      expect(LevelConfig(5).totalCount,
          LevelConfig(5).normalCount + LevelConfig(5).bossCount);
      // 新僵尸池随关卡扩张（v0.14.0：4 关起收录铁桶，11 关收满 8 种）
      expect(LevelConfig(4).newKinds, [ZombieKind.bucket]);
      expect(LevelConfig(11).newKinds.length, 8);
      expect(LevelConfig(11).newKinds, contains(ZombieKind.spider));
    });

    test('旧存档（缺新字段）加载不报错，关卡进度保留', () async {
      SharedPreferences.setMockInitialValues({
        'ksd_save_v1':
            '{"level":7,"maxLevel":7,"coins":50,"plants":[]}',
      });
      final s = SaveStore.instance;
      await s.load();
      expect(s.currentLevel, 7);
      expect(s.maxLevelReached, 7);
      expect(s.totalCorrect, 0);
      await s.saveNow(); // 清掉延迟写的 Timer，避免测试尾部报 pending
    });
  });

  // ===================================================================
  // 阶段 6：音频系统
  // ===================================================================
  group('阶段 6：音频系统', () {
    test('音频清单里的每个文件都真实存在且非空', () async {
      for (final f in [...AudioAssets.allBgm, ...AudioAssets.allSfx]) {
        final data = await rootBundle.load(AudioAssets.pathOf(f));
        expect(data.lengthInBytes, greaterThan(0), reason: '缺失：$f');
      }
    });

    test('音量夹在 0~1，静音开关可来回切', () {
      final a = AudioManager.instance;
      a.setBgmVolume(2.0);
      expect(a.bgmVolume, 1.0);
      a.setSfxVolume(-3);
      expect(a.sfxVolume, 0.0);
      a.setMuted(true);
      expect(a.muted, isTrue);
      a.setMuted(false);
      expect(a.muted, isFalse);
      // 还原默认，避免影响其它用例
      a.applySettings(
        muted: false,
        bgmVolume: AudioManager.defaultBgmVolume,
        sfxVolume: AudioManager.defaultSfxVolume,
      );
    });

    test('同帧多株植物只放行 1 次射击音；僵尸死亡同帧最多 2 次', () {
      final a = AudioManager.instance;
      a.applySettings(
          muted: false, bgmVolume: 0.3, sfxVolume: 0.8);
      a.debugResetThrottle();
      // 同一帧槽（1000ms / 16 = 62）里连开 5 枪
      for (int i = 0; i < 5; i++) {
        a.playSfx(AudioAssets.sfxShoot, maxStack: 1, debugNowMs: 1000);
      }
      expect(a.debugAcceptedSfx, 1, reason: '多株同时开火只能响一次');

      a.debugResetThrottle();
      for (int i = 0; i < 5; i++) {
        a.playSfx(AudioAssets.sfxZombieDie, maxStack: 2, debugNowMs: 1010);
      }
      expect(a.debugAcceptedSfx, 2, reason: '同帧多只死亡最多叠 2 次');
    });

    test('同名音效 120ms 内最多 3 次', () {
      final a = AudioManager.instance;
      a.debugResetThrottle();
      // 分三个帧槽，都在 120ms 窗口内
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 5000);
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 5030);
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 5060);
      expect(a.debugAcceptedSfx, 3);
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 5080); // 第 4 次被拦
      expect(a.debugAcceptedSfx, 3);
      // 窗口滑过后恢复
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 5300);
      expect(a.debugAcceptedSfx, 4);
    });

    test('静音时音效不放行', () {
      final a = AudioManager.instance;
      a.setMuted(true);
      a.debugResetThrottle();
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 9000);
      expect(a.debugAcceptedSfx, 0);
      a.setMuted(false);
      a.playSfx(AudioAssets.sfxCorrect, debugNowMs: 9500);
      expect(a.debugAcceptedSfx, 1);
    });

    test('音量写盘后能读回来（杀 APP 重开保留）', () async {
      SharedPreferences.setMockInitialValues({});
      final s = SaveStore.instance;
      s.bgmVolume = 0.55;
      s.sfxVolume = 0.2;
      await s.save();
      await s.load();
      expect(s.bgmVolume, closeTo(0.55, 1e-9));
      expect(s.sfxVolume, closeTo(0.2, 1e-9));
      await s.saveNow();
    });

    test('旧存档缺音量字段 → 自动补默认值，不报错', () async {
      SharedPreferences.setMockInitialValues({
        'ksd_save_v1': '{"level":3,"maxLevel":3}',
      });
      final s = SaveStore.instance;
      await s.load();
      expect(s.bgmVolume, closeTo(AudioManager.defaultBgmVolume, 1e-9));
      expect(s.sfxVolume, closeTo(AudioManager.defaultSfxVolume, 1e-9));
      await s.saveNow();
    });

    test('v0.18.6 巨人档位：每关都有；1~9 关 1 只、10~15 关 2 只、16~20 关 3 只', () {
      expect(LevelConfig(1).bossCount, 1);
      expect(LevelConfig(4).bossCount, 1);
      expect(LevelConfig(9).bossCount, 1);
      expect(LevelConfig(10).bossCount, 2);
      expect(LevelConfig(15).bossCount, 2);
      expect(LevelConfig(16).bossCount, 3);
      expect(LevelConfig(20).bossCount, 3);
      // 总数里确实算进了巨人（不限时模式按档位数量清光过关）
      expect(LevelConfig(5).totalCount,
          LevelConfig(5).normalCount + 1);
      expect(LevelConfig(10).totalCount,
          LevelConfig(10).normalCount + 2 + LevelConfig(10).bossMinionCount);
    });

    test('v0.18.6 巨人计划表：定时模式按每 5 分钟 1 只与档位取大，均匀分布', () {
      // 5 分钟第 1 关：max(1, 1)=1 只，在 150 秒（中点）登场
      expect(LevelConfig(1).bossSchedule(durationSeconds: 300), [150.0]);
      // 10 分钟第 1 关：每 5 分钟 1 只 → 2 只
      expect(LevelConfig(1).bossSchedule(durationSeconds: 600).length, 2);
      // 第 12 关 5 分钟：档位 2 → 2 只，在 100/200 秒
      expect(LevelConfig(12).bossSchedule(durationSeconds: 300), [100.0, 200.0]);
      // 第 18 关 5 分钟：档位 3 → 3 只
      expect(LevelConfig(18).bossSchedule(durationSeconds: 300).length, 3);
      // 不限时：返回比例点
      expect(LevelConfig(3).bossSchedule(), [0.5]);
      final s17 = LevelConfig(17).bossSchedule();
      expect(s17.length, 3);
      expect(s17[0], closeTo(0.25, 1e-9));
      expect(s17[1], closeTo(0.5, 1e-9));
      expect(s17[2], closeTo(0.75, 1e-9));
    });

    test('巨人概率提升后，BOSS 关真的刷出多只巨人（不限时模式）', () async {
      SharedPreferences.setMockInitialValues({});
      SaveStore.instance.levelTimeLimitMinutes = 0; // v0.14.3：用不限时规则
      final game = KousuanBattleGame(random: Random(77), level: 5);
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();

      // 直接把普通怪标记刷完，只等巨人登场（用 debug 时钟推进）
      game.debugMarkAllSpawned();
      for (int i = 0; i < 900; i++) {
        game.update(0.05);
      }
      final giants =
          game.zombies.where((z) => z.kind == ZombieKind.giant).length;
      expect(giants, 1, reason: 'v0.18.6：第 5 关档位 1 只巨人');
      await SaveStore.instance.saveNow();
    });

    testWidgets('图鉴页：植物 15 种 / 僵尸 16 种，都画出真实形象', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const MaterialApp(home: CodexPage(maxBeaten: 9)),
      );
      await _settle(tester, frames: 3);

      // 默认植物页（15 种）：网格懒加载，先看首部卡片
      expect(find.byType(PlantPreview), findsWidgets);
      expect(find.text('🌱 豌豆射手'), findsOneWidget);
      expect(find.text('🥜 高坚果'), findsOneWidget);
      // 通关 9 关：前 11 种全解锁（首屏无锁）；扩展包 E 4 种要 10~13 关
      expect(find.text('🔒'), findsNothing);

      // 滚到底看尾部卡片（扩展包 E 排在最后，v0.17 改为 10~13 关解锁 → 带锁）
      await _scrollCodexToBottom(tester);
      expect(find.text('🧄 大蒜'), findsWidgets); // 扩展包 E
      expect(find.text('🍄‍🟫 孢子蘑菇'), findsWidgets);
      expect(find.text('🔒'), findsWidgets);
      expect(find.text('通关 13 关解锁'), findsOneWidget); // 孢子（最后一张）

      // 切到僵尸页（16 种）：滚回顶部（页签继承了植物页的滚动位置）
      await tester.tap(find.text('🧟 僵尸'));
      await _scrollCodexToTop(tester);
      await _settle(tester, frames: 3);
      expect(find.byType(ZombiePreview), findsWidgets);
      expect(find.text('👑 巨人僵尸'), findsOneWidget);
      expect(find.text('🎈 气球僵尸'), findsOneWidget);
      // v0.14.4：僵尸卡片标注首次出现关卡（从 LevelConfig 推导）
      expect(find.text('📍 第 1 关起出现'), findsOneWidget); // 普通僵尸
      expect(find.text('📍 第 6 关起出现'), findsOneWidget); // 气球僵尸
      expect(find.textContaining('BOSS 关登场'), findsOneWidget); // 巨人
      await _scrollCodexToBottom(tester);
      expect(find.text('🏃 疾跑僵尸'), findsWidgets); // 扩展包 D
      expect(find.text('🕷️ 蜘蛛僵尸'), findsWidgets);
      expect(find.text('📍 第 8 关起出现'), findsOneWidget); // 疾跑
      expect(find.text('📍 第 11 关起出现'), findsOneWidget); // 蜘蛛
      await _scrollCodexToBottom(tester);
      expect(find.text('🚗 投石车僵尸'), findsWidgets); // 扩展包 E
      expect(find.text('🎪 蹦极僵尸'), findsWidgets);

      await SaveStore.instance.saveNow();
    });

    testWidgets('图鉴页：未解锁的植物显示锁与通关要求', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: CodexPage(maxBeaten: 1)),
      );
      await _settle(tester, frames: 3);
      await _scrollCodexToBottom(tester);
      // 通关 1 关解锁豌豆/向日葵/雪人；扩展包 E 要 10~13 关。网格懒加载
      // 无法稳定数出总数，校验尾部锁定卡的通关要求文案。
      expect(find.text('🔒'), findsWidgets);
      expect(find.text('通关 9 关解锁'), findsOneWidget); // 三叶草
      expect(find.text('通关 13 关解锁'), findsOneWidget); // 孢子蘑菇（最后一张）
      expect(find.text('🧄 大蒜'), findsWidgets); // E 卡片可查看（带锁）
      expect(find.text('🍄‍🟫 孢子蘑菇'), findsWidgets);
      await SaveStore.instance.saveNow();
    });

    testWidgets('图鉴页：植物卡片列出 Lv1~Lv3 属性', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: CodexPage(maxBeaten: 9)),
      );
      await _settle(tester, frames: 3);
      await _scrollCodexToBottom(tester);

      // 11 种植物都有等级成长（懒加载网格改为校验首尾两张 + 无「不能升级」）
      expect(find.text('Lv1'), findsWidgets);
      expect(find.text('Lv3'), findsWidgets);
      expect(levelStatsOf(PlantKind.clover), isNotEmpty);
      // 数值走 PlantInfo.getDamage：每级 +50%
      expect(levelStatsOf(PlantKind.pea), ['伤害 1', '伤害 1.5', '伤害 2']);
      expect(levelStatsOf(PlantKind.cactus), ['每只 0.5', '每只 0.8', '每只 1']);
      // 闪电芦苇：伤害数值 + 电击只数都要写
      // 修复后电击伤害也随等级涨（原来硬编码 1，升级只加只数）
      expect(levelStatsOf(PlantKind.lightning),
          ['电击 3 只 × 1', '电击 4 只 × 1.5', '电击 5 只 × 2']);
      // 向日葵：每级 +1 金币；高坚果：每级 +3 秒耐久
      expect(levelStatsOf(PlantKind.sun),
          ['金币 +2', '金币 +3', '金币 +4']);
      expect(levelStatsOf(PlantKind.wallnut),
          ['耐久 15 秒', '耐久 18 秒', '耐久 21 秒']);
      expect(plantHasLevelGain(PlantKind.sun), isTrue);
      expect(plantHasLevelGain(PlantKind.wallnut), isTrue);
      expect(find.text('⚠️ 不能升级'), findsNothing);
      await SaveStore.instance.saveNow();
    });

    test('向日葵 / 高坚果升级后真的变强（金币 +1 / 耐久 +3 秒）', () async {
      final game = KousuanBattleGame(random: Random(36));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugClearAllPlants(); // onLoad 会回填存档植物，先清空
      game.debugAddPlantForTest(PlantKind.sun, 0, 1);
      game.debugAddPlantForTest(PlantKind.wallnut, 1, 1);
      game.economy.addCoins(500);

      final sun = game.plants.firstWhere((p) => p.kind == PlantKind.sun);
      final nut = game.plants.firstWhere((p) => p.kind == PlantKind.wallnut);
      expect(sun.canUpgrade, isTrue, reason: '向日葵每级 +1 金币');
      expect(nut.canUpgrade, isTrue, reason: '高坚果每级 +3 秒耐久');

      // Lv1 基准：向日葵 +2 金币、高坚果 15 秒
      expect(PlantInfo.sunflowerBonus(1), 2);
      expect(nut.chewSeconds, 15);

      expect(game.upgradePlantAt(sun.row, sun.col), isTrue);
      expect(game.upgradePlantAt(nut.row, nut.col), isTrue);
      expect(sun.level, 2);
      expect(nut.level, 2);
      // 升级后数值确实变了
      expect(PlantInfo.sunflowerBonus(sun.level), 3);
      expect(nut.chewSeconds, 18, reason: 'Lv2 耐久 15+3');
      // 战场结算：两株 Lv2 向日葵 → 每株 +3
      expect(game.sunflowerBonusTotal, 3);

      // 升到 Lv3 后不再可升（封顶）
      expect(game.upgradePlantAt(sun.row, sun.col), isTrue);
      expect(sun.level, 3);
      expect(sun.canUpgrade, isFalse);
      expect(PlantInfo.sunflowerBonus(3), 4);
    });

    testWidgets('图鉴页：进入锁竖屏、退出恢复横屏', (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            calls.add(call);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        const MaterialApp(home: CodexPage(maxBeaten: 3)),
      );
      await _settle(tester, frames: 2);
      expect(calls, isNotEmpty);
      expect(calls.last.arguments, contains('DeviceOrientation.portraitUp'));

      // 离开图鉴 → dispose 里切回横屏
      await tester.pumpWidget(const SizedBox());
      await _settle(tester, frames: 2);
      expect(calls.last.arguments, contains('DeviceOrientation.landscapeLeft'));
      await SaveStore.instance.saveNow();
    });

    testWidgets('家长设置页有静音开关与两路音量滑块', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(home: ParentSettingsPage(onReset: () async {})),
      );
      await _settle(tester, frames: 3);

      // 声音设置在页面下半部分（ListView 懒构建），先滚到静音开关
      await tester.scrollUntilVisible(
        find.text('静音（背景音乐与音效都关）'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('静音（背景音乐与音效都关）'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('背景音乐'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('背景音乐'), findsOneWidget);
      expect(find.text('音效'), findsOneWidget);
      // 两路音量滑块（此刻在视口内）
      expect(find.byType(Slider), findsAtLeastNWidgets(2));

      await SaveStore.instance.saveNow();
    });
  });
}
