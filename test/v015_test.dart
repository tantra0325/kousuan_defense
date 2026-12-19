import 'dart:math';

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/game/e_projectiles.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/game/zombie.dart';
import 'package:kousuan_defense/data/level.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.15.0：升级费还原最初公式 + 扩展包 E（4 植物 / 4 僵尸 / 交互矩阵）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
  });

  Future<KousuanBattleGame> newGame(int seed, {int level = 1}) async {
    final g = KousuanBattleGame(random: Random(seed), level: level);
    g.onGameResize(Vector2(1280, 720));
    await g.onLoad();
    return g;
  }

  group('v015 升级费还原最初公式（本体价 × 当前等级）', () {
    test('豌豆 Lv1→2 花 20、Lv2→3 花 40；升到顶不再收费', () {
      expect(PlantInfo.upgradeCostOf(PlantKind.pea, 1), 20);
      expect(PlantInfo.upgradeCostOf(PlantKind.pea, 2), 40);
      expect(PlantInfo.upgradeCostOf(PlantKind.pea, 3), 0);
      // 换一种贵的也满足同一公式
      expect(PlantInfo.upgradeCostOf(PlantKind.thistle, 1), 85);
      expect(PlantInfo.upgradeCostOf(PlantKind.thistle, 2), 170);
    });
  });

  group('v015 扩展包 E：4 种新植物数值', () {
    test('价格 45/75/85/55；解锁 10~13 关（v0.17 改：不再默认解锁）', () {
      expect(PlantInfo.costOf(PlantKind.garlic), 45);
      expect(PlantInfo.costOf(PlantKind.boomerang), 75);
      expect(PlantInfo.costOf(PlantKind.thistle), 85);
      expect(PlantInfo.costOf(PlantKind.spore), 55);
      expect(PlantInfo.unlockAfterBeating[PlantKind.garlic], 10);
      expect(PlantInfo.unlockAfterBeating[PlantKind.boomerang], 11);
      expect(PlantInfo.unlockAfterBeating[PlantKind.thistle], 12);
      expect(PlantInfo.unlockAfterBeating[PlantKind.spore], 13);
      expect(PlantInfo.isUnlocked(PlantKind.garlic, 9), isFalse);
      expect(PlantInfo.isUnlocked(PlantKind.garlic, 10), isTrue);
      expect(PlantInfo.isUnlocked(PlantKind.spore, 13), isTrue);
    });

    test('成长数值：大蒜 3+级-1（封顶5）/ 蓟 LvN 枚封顶3 / 孢子 1+级', () {
      expect(PlantInfo.garlicMaxChews(1), 3);
      expect(PlantInfo.garlicMaxChews(2), 4);
      expect(PlantInfo.garlicMaxChews(3), 5);
      expect(PlantInfo.thistleCount(1), 1);
      expect(PlantInfo.thistleCount(2), 2);
      expect(PlantInfo.thistleCount(3), 3);
      expect(PlantInfo.sporeDamage(1), 2);
      expect(PlantInfo.sporeDamage(2), 3);
      expect(PlantInfo.sporeDamage(3), 4);
      expect(PlantInfo.sporeRadius, 1);
      // 植物血量：普通 6 / 高坚果 12
      expect(PlantInfo.plantHpOf(PlantKind.pea), 6);
      expect(PlantInfo.plantHpOf(PlantKind.wallnut), 12);
    });
  });

  group('v015 扩展包 E：伤害来源交互矩阵', () {
    Zombie mk(ZombieKind kind) => ZombieFactory.create(
          kind: kind,
          row: 1,
          spawnPosition: Vector2(800, 300),
          cellSize: 80,
          onDeath: (_) {},
          onLeak: (_) {},
        );

    test('幽灵态免疫普通伤害，闪电无视免疫', () {
      final ghost = mk(ZombieKind.ghost) as GhostZombie;
      // 出场时不是幽灵态：普通伤害有效
      expect(ghost.isGhostState, isFalse);
      expect(ghost.acceptsDamage(DamageSource.normal), isTrue);
      // 推进 3.2 秒进入幽灵态（周期 5 秒，其中 2 秒幽灵态）
      ghost.update(3.2);
      expect(ghost.isGhostState, isTrue);
      expect(ghost.acceptsDamage(DamageSource.normal), isFalse);
      expect(ghost.acceptsDamage(DamageSource.lightning), isTrue);
      // 中毒对幽灵态无效
      expect(ghost.immuneToPoison, isTrue);
      // 幽灵态下普通伤害不掉血
      final hp0 = ghost.hp;
      expect(ghost.takeDamage(2, source: DamageSource.normal), isFalse);
      expect(ghost.hp, hp0);
      // 闪电照常掉血（返回值是「是否致死」，4 血吃 2 点不会死）
      expect(ghost.takeDamage(2, source: DamageSource.lightning), isFalse);
      expect(ghost.hp, hp0 - 2);
    });

    test('挖掘僵尸钻出期免疫一切伤害，钻出后正常', () {
      final digger = mk(ZombieKind.digger) as DiggerZombie;
      expect(digger.isEmerging, isTrue);
      for (final s in DamageSource.values) {
        expect(digger.acceptsDamage(s), isFalse, reason: '钻出动画 0.8 秒免伤');
      }
      digger.update(1.0);
      expect(digger.isEmerging, isFalse);
      expect(digger.acceptsDamage(DamageSource.normal), isTrue);
      expect(digger.acceptsDamage(DamageSource.poison), isTrue);
    });

    test('蹦极只吃闪电 / 追踪弹；普通子弹穿过；玉米定不住', () {
      final bungee = mk(ZombieKind.bungee);
      expect(bungee.acceptsDamage(DamageSource.normal), isFalse);
      expect(bungee.acceptsDamage(DamageSource.lightning), isTrue);
      expect(bungee.acceptsDamage(DamageSource.homing), isTrue);
      expect(bungee.acceptsDamage(DamageSource.poison), isFalse);
      expect(bungee.acceptsDamage(DamageSource.splash), isFalse);
      expect(bungee.isFlying, isTrue, reason: '空中单位：三叶草可吹飞');
      expect(bungee.canBeStunned, isFalse);
    });

    test('投石车不啃不走在最右；大蒜对投石车/蹦极无效、对挖掘/幽灵有效', () {
      final cat = mk(ZombieKind.catapult) as CatapultZombie;
      expect(cat.neverChews, isTrue);
      expect(cat.neverWalks, isTrue);
      expect(cat.speedValue, 0);
      expect(CatapultZombie.throwInterval, 6);
      expect(CatapultZombie.rockDamage, 2);

      // 蚂蚁啃食物表 —— 换行有效性由 battle_game 按僵尸种类判定：
      // 投石车（不啃）/ 蹦极（不啃）天然无效；挖掘 / 幽灵正常被换行。
      final digger = mk(ZombieKind.digger);
      final ghost = mk(ZombieKind.ghost);
      expect(digger.neverChews, isFalse);
      expect(ghost.neverChews, isFalse);
    });
  });

  group('v015 特殊投射物', () {
    test('回旋镖：飞到右端折返，同只僵尸去/回各吃 1 次', () {
      final z = ZombieFactory.create(
        kind: ZombieKind.normal,
        row: 1,
        spawnPosition: Vector2(500, 300),
        cellSize: 80,
        onDeath: (_) {},
        onLeak: (_) {},
      );
      final b = BoomerangProjectile(
        from: Vector2(100, 300),
        row: 1,
        damage: 1,
        speed: 1000,
        returnX: 100,
        limitX: 900,
      );
      // 去程
      b.update(0.3); // x=400 已扫过僵尸
      expect(b.direction, 1);
      expect(b.alreadyHit(z), isFalse);
      b.markHit(z);
      expect(b.alreadyHit(z), isTrue, reason: '去程已命中，不再重复结算');
      // 折返
      b.update(0.55); // x=950 → 折返 → 900 → x=400
      expect(b.direction, -1);
      expect(b.hitOut.contains(z), isTrue);
      expect(b.hitBack.contains(z), isFalse, reason: '回程可以再吃 1 次');
      // 飞回出发点消失（折返后还需飞完 900-50=850px）
      b.update(0.9); // x=950-900=50 ≤ returnX → expired
      expect(b.expired, isTrue);
    });

    test('追踪弹：目标死了换最近目标，全场无目标则消散', () {
      Zombie? nearest;
      final b = ThistleBullet(
        from: Vector2(100, 300),
        damage: 1,
        findNearestTarget: (_) => nearest,
      );
      final target = ZombieFactory.create(
        kind: ZombieKind.normal,
        row: 0,
        spawnPosition: Vector2(160, 300),
        cellSize: 80,
        onDeath: (_) {},
        onLeak: (_) {},
      );
      b.target = target;
      b.update(0.01); // 距离约 60 > 22：前进
      expect(b.hitReached, isFalse);
      b.update(0.2); // 一帧 92px 越过目标 → 再补小步进入命中半径
      b.update(0.05);
      b.update(0.01); // 命中判定在移动之前做，需再推进一帧才置位
      expect(b.hitReached, isTrue, reason: '追踪弹必中');
      // 目标死了：没新目标 → 消散
      b.hitReached = false;
      b.expired = false;
      target.takeDamage(999);
      b.update(0.01);
      expect(b.expired, isTrue, reason: '无目标不发射/消散');
    });

    test('石块：抛物线飞行 1.2 秒后落地回调，地面投影推进', () {
      var landed = false;
      final rock = CatapultRock(
        from: Vector2(1000, 300),
        target: Vector2(400, 300),
        flightSeconds: 1.2,
        onLand: (_) => landed = true,
      );
      rock.update(0.6);
      expect(rock.landed, isFalse);
      expect(rock.progress, closeTo(0.5, 0.001));
      expect(rock.groundPos.x, closeTo(700, 0.001)); // 阴影推进到中点
      expect(rock.position.y, lessThan(300), reason: '弧顶在落点上方');
      rock.update(0.6);
      expect(rock.landed, isTrue);
      expect(landed, isTrue);
    });
  });

  group('v015 战场集成', () {
    test('大蒜：僵尸啃一口换相邻行（优先向上），啃满 3 口消失', () async {
      final game = await newGame(51);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.garlic, 2, 3);
      // 三只僵尸从不同距离进同一行（每只只啃一口就换行走人）
      game.debugSpawnZombieForTest(2, 7);
      game.debugSpawnZombieForTest(2, 5);
      final z0 = game.zombies.first;
      expect(z0.row, 2);

      // 推进最长 90 秒：第一口啃完必须换行（row 2 → row 1，优先向上）
      var changed = false;
      for (int i = 0; i < 180; i++) {
        game.debugAdvance(1, dt: 0.5);
        if (z0.row != 2) {
          changed = true;
          break;
        }
      }
      expect(changed, isTrue, reason: '被大蒜啃一口后必须换行');
      expect(z0.row, 1, reason: '非顶行优先向上');
      expect(game.plantAt(2, 3), isNotNull, reason: '只啃 1 口不会啃烂');

      // 剩下两只各啃一口，凑满 3 口 → 大蒜被啃烂消失
      var gone = false;
      for (int i = 0; i < 240; i++) {
        game.debugAdvance(1, dt: 0.5);
        if (game.plantAt(2, 3) == null) {
          gone = true;
          break;
        }
      }
      expect(gone, isTrue, reason: '啃满 garlicMaxChews(1)=3 口后消失');
    });

    test('大蒜在顶行被啃：换行向下（不回头）', () async {
      final game = await newGame(52);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.garlic, 0, 3);
      game.debugSpawnZombieForTest(0, 5);
      final z = game.zombies.first;
      var changed = false;
      for (int i = 0; i < 180; i++) {
        game.debugAdvance(1, dt: 0.5);
        if (z.row != 0) {
          changed = true;
          break;
        }
      }
      expect(changed, isTrue);
      expect(z.row, 1, reason: '顶行（row 0）被啃后向下换行');
    });

    test('投石车：不走路，每 6 秒砸同行最左植物 2 点，3 块砸毁', () async {
      final game = await newGame(53);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.pea, 1, 3);
      game.debugAddPlantForTest(PlantKind.pea, 1, 6);
      game.debugSpawnZombieForTest(1, 8, kind: ZombieKind.catapult);
      final cat = game.zombies.single;
      final x0 = cat.position.x;
      final peaLeft = game.plantAt(1, 3)!;

      // 首块冷却 2 秒 + 飞行 1.2 秒 → 推进 3.5 秒后左边的豌豆掉 2 血
      game.debugAdvance(14, dt: 0.25);
      expect(cat.position.x, x0, reason: '投石车原地不动');
      expect(peaLeft.plantHp, 4, reason: '石块 2 点植物伤害（普通植物 6 血）');
      expect(game.plantAt(1, 6), isNotNull, reason: '只砸最靠左的植物');

      // 再推进 ~13 秒：第 2、3 块落下 → 6 血豌豆被砸毁
      var gone = false;
      for (int i = 0; i < 60; i++) {
        game.debugAdvance(1, dt: 0.25);
        if (game.plantAt(1, 3) == null) {
          gone = true;
          break;
        }
      }
      expect(gone, isTrue, reason: '3 块石块（2×3=6 伤害）应砸毁普通植物');
    });

    test('挖掘僵尸从第 4 列出生、钻出期不可被普通子弹结算', () async {
      final game = await newGame(54);
      game.debugSpawnZombieForTest(1, 4, kind: ZombieKind.digger);
      final z = game.zombies.single as DiggerZombie;
      expect(z.position.x, closeTo(game.grid.origin.x + 4.5 * game.grid.cellWidth, 1),
          reason: '挖掘僵尸固定从第 4 列钻出');
      expect(z.isEmerging, isTrue);
      expect(z.acceptsDamage(DamageSource.normal), isFalse);
      game.debugAdvance(60, dt: 1 / 60); // 1 秒 > 0.8 秒钻出动画
      expect(z.isEmerging, isFalse);
    });

    test('蹦极：悬停 3 秒偷走植物（不扣心不返币），然后飞离被回收', () async {
      SaveStore.instance.levelTimeLimitMinutes = 0; // 关闭不限量刷怪（定时模式无视出怪上限）
      final game = await newGame(55);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.pea, 1, 3);
      final coinsBefore = game.economy.coins.value;
      game.debugSpawnZombieForTest(1, 3,
          kind: ZombieKind.bungee, bungeeTarget: game.plantAt(1, 3));
      game.debugMarkAllSpawned(); // 屏蔽关卡自然刷怪，避免「场上无僵尸」判定被干扰
      expect(game.zombies.single.isFlying, isTrue, reason: '蹦极是空中单位');

      // 下降 + 悬停 3 秒 + 飞离：推进足够长
      // v0.18.6：每关都有巨人 → debugMarkAllSpawned 会触发巨人登场，
      // 场上可能残留巨人；本测试只关注蹦极本身
      for (int i = 0; i < 200; i++) {
        game.debugAdvance(1, dt: 0.25);
        if (!game.zombies.any((z) => z.kind == ZombieKind.bungee)) break;
      }
      expect(game.plantAt(1, 3), isNull, reason: '植物被偷走');
      expect(game.economy.coins.value, coinsBefore, reason: '偷植物不返币');
      expect(game.zombies.any((z) => z.kind == ZombieKind.bungee), isFalse,
          reason: '得手后飞离屏幕被无声回收');
    });

    test('香蕉回旋镖：答对发射，同只僵尸去程回程各吃 1 次（共 -2 血）', () async {
      final game = await newGame(56);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.boomerang, 2, 1);
      game.debugSpawnZombieForTest(2, 6);
      final z = game.zombies.single;
      final hp0 = z.hp;

      game.answerFromUiForTest(); // 答对 → 发射回旋镖
      for (int i = 0; i < 120; i++) {
        game.debugAdvance(1, dt: 0.1);
      }
      expect(z.hp, hp0 - 2, reason: 'Lv1 伤害 1：去程 +1、回程 +1');
    });

    test('导向蓟：答对锁定全场血最厚的僵尸必中，打不到第二只', () async {
      final game = await newGame(57);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.thistle, 1, 1);
      game.debugSpawnZombieForTest(0, 7, kind: ZombieKind.giant); // 血 60 最厚
      game.debugSpawnZombieForTest(2, 7); // 血 6
      final giant = game.zombies.firstWhere((z) => z.kind == ZombieKind.giant);
      final normal = game.zombies.firstWhere((z) => z.kind == ZombieKind.normal);

      game.answerFromUiForTest(); // Lv1：1 枚追踪弹
      // 用真实帧长推进（大步长会让追踪弹在一帧内越过目标来回震荡）
      for (int i = 0; i < 480; i++) {
        game.debugAdvance(1, dt: 1 / 60);
      }
      expect(giant.hp, 59, reason: '追踪弹必中血最厚的巨人（-1）');
      expect(normal.hp, 6, reason: 'Lv1 只有 1 枚，第二只不掉血');
    });

    test('孢子蘑菇：被啃死时向 3×3 格溅射 2 点', () async {
      final game = await newGame(58);
      game.debugClearAllPlants();
      game.debugAddPlantForTest(PlantKind.spore, 2, 4);
      game.debugSpawnZombieForTest(2, 5); // 同格右侧（半径内）
      game.debugSpawnZombieForTest(1, 4); // 上邻行（半径内）
      game.debugSpawnZombieForTest(4, 7); // 行距 2（半径外）
      final near = game.zombies[0];
      final mid = game.zombies[1];
      final far = game.zombies[2];
      game.debugMarkAllSpawned(); // 屏蔽自然刷怪，保证场上只有这 3 只

      // 溅射半径按「死亡瞬间所在格」判定：把 mid 钉在相邻行同列、
      // far 钉在 2 行外（僵尸会自己走动，走动会破坏半径判定的前提）
      final spore = game.plantAt(2, 4)!;
      final pinMid = Vector2(spore.position.x, game.grid.rowCenterY(1));
      final pinFar = Vector2(spore.position.x + 3 * game.grid.cellWidth,
          game.grid.rowCenterY(4));

      // 推进到孢子被啃死（啃食 5 秒一轮，普通植物被啃一口即消失）
      var gone = false;
      for (int i = 0; i < 200; i++) {
        game.debugAdvance(1, dt: 0.5);
        mid.position = pinMid;
        far.position = pinFar;
        if (game.plantAt(2, 4) == null) {
          gone = true;
          break;
        }
      }
      expect(gone, isTrue, reason: '僵尸啃食后植物死亡');
      expect(near.hp, 4, reason: '3×3 溅射 2 点（6-2）');
      expect(mid.hp, 4, reason: '相邻行也在半径内');
      expect(far.hp, 6, reason: '行距 2 超出溅射半径');
    });
  });

  group('v016 关卡：20 关封顶与新僵尸出场线', () {
    test('总关卡 20；投石车 12 / 挖掘 13 / 幽灵 14 / 蹦极 15 起加入权重，16 关起强化', () {
      expect(LevelCatalog.totalLevels, 20);
      final w12 = LevelConfig(12).weights;
      final w13 = LevelConfig(13).weights;
      final w14 = LevelConfig(14).weights;
      final w15 = LevelConfig(15).weights;
      expect(w12[ZombieKind.catapult], greaterThan(0));
      expect(w13[ZombieKind.digger], greaterThan(0));
      expect(w14[ZombieKind.ghost], greaterThan(0));
      expect(w15[ZombieKind.bungee], greaterThan(0));
      expect(LevelConfig(11).weights.containsKey(ZombieKind.catapult), isFalse,
          reason: '第 11 关还没有扩展包 E 僵尸');
      // 16 关起不加新僵尸，但高危僵尸权重继续爬坡
      final w16 = LevelConfig(16).weights;
      final w20 = LevelConfig(20).weights;
      expect(w16[ZombieKind.catapult], greaterThan(w15[ZombieKind.catapult]!),
          reason: '16 关起投石车权重强化');
      expect(w20[ZombieKind.bungee], greaterThan(w15[ZombieKind.bungee]!),
          reason: '蹦极权重随关卡爬坡');
      // 12-15 关解锁期权重保持原样（不受强化期影响）
      expect(LevelConfig(13).weights[ZombieKind.catapult], 3,
          reason: '解锁期投石车封顶 3');
    });
  });
  group('v016.1 暂停双保险：uiPaused 冻结战场', () {
  test('引擎被外部 resume 后，只要 uiPaused 仍在，僵尸/子弹/计时全部冻结', () async {
    final game = KousuanBattleGame(random: Random(61));
    game.onGameResize(Vector2(1280, 720));
    await game.onLoad();
    game.debugSpawnZombieForTest(2, 6);
    final z = game.zombies.single;
    final x0 = z.position.x;
    final seconds0 = game.state.value.levelSecondsLeft;

    // 模拟暂停菜单打开，但引擎被某条未知路径恢复运行
    game.uiPaused = true;
    game.paused = false; // 直接清掉引擎暂停标记（比 resumeEngine 更极端）

    for (int i = 0; i < 120; i++) {
      game.update(1 / 60); // update 现在会被调用了，但必须短路
    }

    expect(z.position.x, x0, reason: '僵尸必须原地不动');
    expect(game.state.value.levelSecondsLeft, seconds0, reason: '倒计时必须停住');
    expect(game.bullets, isEmpty);

    // 恢复运行后一切照常
    game.uiPaused = false;
    game.update(1 / 60);
    expect(z.position.x, lessThan(x0), reason: '解除暂停后僵尸恢复行走');
  });
  });

  group('v016.2 大帧截断：图鉴返回不再瞬移/多出怪', () {
    test('单帧 dt=8 秒只推进 33ms：僵尸不瞬移、倒计时只走一帧', () async {
      final game = KousuanBattleGame(random: Random(63));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugSpawnZombieForTest(2, 6);
      final z = game.zombies.single;

      // 基准：正常一帧的位移
      final x0 = z.position.x;
      game.update(1 / 60);
      final stepPerFrame = x0 - z.position.x;
      expect(stepPerFrame, greaterThan(0));

      // 模拟「图鉴静音 8 秒后返回」：Ticker 一次性喂来 8 秒
      final x1 = z.position.x;
      final sec1 = game.state.value.levelSecondsLeft;
      final spawned1 = game.zombies.length;
      game.update(8.0);

      final jump = x1 - z.position.x;
      expect(jump, lessThan(stepPerFrame * 3),
          reason: '大帧必须被截断到 33ms，僵尸不许瞬移越过防线');
      expect(game.state.value.levelSecondsLeft, sec1,
          reason: '8 秒大帧不许倒计时猛跳');
      expect(game.zombies.length - spawned1, lessThanOrEqualTo(1),
          reason: '单帧最多出一只怪');
    });

    test('暂停帧与巨帧交替：恢复后位置连续，无穿透', () async {
      final game = KousuanBattleGame(random: Random(64));
      game.onGameResize(Vector2(1280, 720));
      await game.onLoad();
      game.debugAddPlantForTest(PlantKind.pea, 2, 1);
      game.debugSpawnZombieForTest(2, 7);
      final z = game.zombies.single;
      final x0 = z.position.x;

      // 暂停 → 图鉴（update 完全不被调用）→ 恢复首帧 dt 巨大
      game.uiPaused = true;
      game.update(8.0); // 被 uiPaused 短路
      expect(z.position.x, x0);
      game.uiPaused = false;
      game.update(8.0); // 恢复首帧：必须被截断

      expect(x0 - z.position.x, lessThan(10),
          reason: '恢复首帧位移应为一帧量级，不能穿过第 1 列的植物');
    });
  });

  group('v016.3 resize 重排不把出生区僵尸搬到防线前', () {
    test('网格外（右侧出生区）的僵尸重建后仍留在右侧', () async {
      final game = await newGame(65);
      game.debugSpawnZombieForTest(2, 7);
      final z = game.zombies.single;
      // 模拟「刚生成、还在草坪右侧出生区」
      z.position = Vector2(game.grid.spawnX, game.grid.rowCenterY(2));
      // 旧实现正是踩到这个越界哨兵：colAt 返回 -1 → clamp 成第 0 列
      expect(game.grid.colAt(z.position.x), -1,
          reason: '出生点必须在网格外（复现条件）');

      game.onGameResize(Vector2(1000, 560)); // 尺寸变化 → 触发重建

      expect(z.position.x, greaterThan(game.grid.rightEdge),
          reason: '出生区僵尸必须仍在右侧，不能被搬到防守线前');
      expect(z.row, 2, reason: '行不能变');
    });

    test('图鉴路线：横屏 → 竖屏 → 横屏，出生区僵尸始终不出现在防线前', () async {
      final game = await newGame(67);
      game.debugSpawnZombieForTest(3, 7);
      final z = game.zombies.single;
      z.position = Vector2(game.grid.spawnX, game.grid.rowCenterY(3));

      game.onGameResize(Vector2(560, 1000)); // 进图鉴：锁竖屏
      expect(z.position.x, greaterThan(game.grid.rightEdge - 1),
          reason: '竖屏重建后仍在右侧出生区');

      game.onGameResize(Vector2(1280, 720)); // 返回：恢复横屏
      expect(z.position.x, greaterThan(game.grid.rightEdge - 1),
          reason: '回横屏后仍不能被搬到第 0 列');
      expect(z.row, 3);
    });

    test('草坪内僵尸重建后按比例落在同一列', () async {
      final game = await newGame(66);
      game.debugSpawnZombieForTest(1, 7);
      final z = game.zombies.single;
      final before = (z.position.x - game.grid.origin.x) / game.grid.cellWidth;

      game.onGameResize(Vector2(1000, 560));

      final after = (z.position.x - game.grid.origin.x) / game.grid.cellWidth;
      expect(after, closeTo(before, 0.01), reason: '列进度必须保持不变');
    });
  });
}
