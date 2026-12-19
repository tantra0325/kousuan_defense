import 'dart:math';

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/economy.dart';
import 'package:kousuan_defense/data/save.dart';
import 'package:kousuan_defense/game/plant.dart';
import 'package:kousuan_defense/game/zombie.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.14.0：新关清零 / 关卡时长 / 扩展包 C 植物 / 扩展包 D 僵尸
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SaveStore.instance.reset();
  });

  group('新关清零与开局金', () {
    test('prepareNewLevel：清空种植计划 + 发 100 开局金', () {
      final econ = EconomyStore(autoSave: false);
      econ.layout
        ..add(const PlantSave(kind: PlantKind.pea, row: 0, col: 0, level: 1))
        ..add(const PlantSave(kind: PlantKind.sun, row: 3, col: 5, level: 2));
      econ.addCoins(500);
      expect(econ.coins.value, greaterThanOrEqualTo(500));
      expect(econ.layout, isNotEmpty);

      econ.prepareNewLevel();
      expect(econ.layout, isEmpty, reason: '进入新关必须清空场上植物');
      expect(econ.coins.value, EconomyStore.levelStartCoins);
      expect(EconomyStore.levelStartCoins, 100);
    });
  });

  group('每关时长（家长可调）', () {
    test('默认 5 分钟，档位含 0=不限时', () {
      expect(SaveStore.instance.levelTimeLimitMinutes, 5);
      expect(SaveStore.levelTimeChoices, [0, 3, 5, 8, 10]);
    });

    test('设置后持久化，旧档缺字段默认 5', () async {
      final s = SaveStore.instance;
      s.levelTimeLimitMinutes = 8;
      await s.saveNow();
      s.levelTimeLimitMinutes = 0;
      await s.load();
      expect(s.levelTimeLimitMinutes, 8);

      SharedPreferences.setMockInitialValues({
        'ksd_save_v1': '{"level":2,"maxLevel":2,"coins":50,"plants":[]}',
      });
      await s.load();
      expect(s.levelTimeLimitMinutes, 5, reason: '旧档缺字段默认 5 分钟');
      await s.saveNow();
    });

    test('reset 恢复默认 5 分钟', () async {
      final s = SaveStore.instance;
      s.levelTimeLimitMinutes = 10;
      await s.reset();
      expect(s.levelTimeLimitMinutes, 5);
    });
  });

  group('扩展包 C：四种新植物', () {
    test('价格：玉米 70 / 辣椒 90 / 葡萄 65 / 三叶草 40，老价格恢复 v0.12.0', () {
      expect(PlantInfo.costOf(PlantKind.corn), 70);
      expect(PlantInfo.costOf(PlantKind.pepper), 90);
      expect(PlantInfo.costOf(PlantKind.grape), 65);
      expect(PlantInfo.costOf(PlantKind.clover), 40);
      expect(PlantInfo.costOf(PlantKind.pea), 20);
      expect(PlantInfo.costOf(PlantKind.sun), 30);
      expect(PlantInfo.costOf(PlantKind.snow), 50);
      expect(PlantInfo.costOf(PlantKind.cactus), 45);
      expect(PlantInfo.costOf(PlantKind.mushroom), 35);
      expect(PlantInfo.costOf(PlantKind.lightning), 60);
      expect(PlantInfo.costOf(PlantKind.wallnut), 55);
      // v0.15.0 扩展包 E：商店共 15 种
      expect(PlantKind.values.length, 15);
    });

    test('升级收益数值随等级增长', () {
      // 玉米：定身每级 +0.3 秒
      expect(PlantInfo.stunSeconds(1), closeTo(1.5, 0.001));
      expect(PlantInfo.stunSeconds(2), closeTo(1.8, 0.001));
      // 辣椒：每答对 3 题燒整行，伤害每级 +1，引爆后冷却 10 秒
      expect(PlantInfo.pepperInterval, 3);
      expect(PlantInfo.pepperCooldown, 10);
      expect(PlantInfo.blastDamage(1), 3);
      expect(PlantInfo.blastDamage(3), 5);
      // 葡萄：溅射行数 3~5，每级 +1
      expect(PlantInfo.targetRows(1), 3);
      expect(PlantInfo.targetRows(2), 4);
      expect(PlantInfo.targetRows(3), 5);
      // 三叶草：Lv1 只吹飞，Lv2/3 附带全场风压减速 1/2 秒
      expect(PlantInfo.windSlowSeconds(1), 0);
      expect(PlantInfo.windSlowSeconds(2), 1);
      expect(PlantInfo.windSlowSeconds(3), 2);
    });

    test('解锁线：玉米 6 / 辣椒 7 / 葡萄 8 / 三叶草 9', () {
      expect(PlantInfo.unlockAfterBeating[PlantKind.corn], 6);
      expect(PlantInfo.unlockAfterBeating[PlantKind.pepper], 7);
      expect(PlantInfo.unlockAfterBeating[PlantKind.grape], 8);
      expect(PlantInfo.unlockAfterBeating[PlantKind.clover], 9);
    });
  });

  group('扩展包 D：四种新僵尸', () {
    test('血量 / 速度符合「原始 ×2」口径', () {
      // 疾跑：血 4 / 速度 2.2
      expect(ZombieConfig.of(ZombieKind.runner).hp, 4);
      expect(ZombieConfig.of(ZombieKind.runner).speed, 2.2);
      // 盾牌：血 16 / 0.9
      expect(ZombieConfig.of(ZombieKind.shield).hp, 16);
      expect(ZombieConfig.of(ZombieKind.shield).speed, 0.9);
      // 冰霜：血 10 / 1
      expect(ZombieConfig.of(ZombieKind.frost).hp, 10);
      expect(ZombieConfig.of(ZombieKind.frost).speed, 1);
      // 蜘蛛：血 8 / 1.4
      expect(ZombieConfig.of(ZombieKind.spider).hp, 8);
      expect(ZombieConfig.of(ZombieKind.spider).speed, 1.4);
    });

    test('工厂能创建四种新僵尸', () {
      for (final k in [
        ZombieKind.runner,
        ZombieKind.shield,
        ZombieKind.frost,
        ZombieKind.spider,
      ]) {
        final z = ZombieFactory.create(
          kind: k,
          row: 0,
          spawnPosition: Vector2(800, 100),
          cellSize: 80,
          onDeath: (_) {},
          onLeak: (_) {},
        );
        expect(z.kind, k);
        expect(z.hp, ZombieConfig.of(k).hp.toDouble(),
            reason: '配置血量即为「原始 ×2」后的最终值');
      }
      // 疾跑僵尸不啃食冲线；蜘蛛会爬防御植物
      final runner = ZombieFactory.create(
          kind: ZombieKind.runner,
          row: 1,
          spawnPosition: Vector2(800, 200),
          cellSize: 80,
          onDeath: (_) {},
          onLeak: (_) {});
      expect(runner.neverChews, isTrue, reason: '疾跑僵尸冲线不啃食');
      final spider = ZombieFactory.create(
          kind: ZombieKind.spider,
          row: 2,
          spawnPosition: Vector2(800, 300),
          cellSize: 80,
          onDeath: (_) {},
          onLeak: (_) {});
      expect(spider.climbsDefenses, isTrue, reason: '蜘蛛能爬过高坚果');
      expect(Random(1), isNotNull); // 保持 import 使用
    });
  });
}
