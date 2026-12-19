import 'dart:math' as math;

import '../game/zombie.dart';
import '../math/question_generator.dart';
import 'save.dart';

/// ===================================================================
/// 阶段 3：关卡系统（12 关 + 难度曲线 + BOSS）
/// ===================================================================
///
/// · 僵尸数量 = 5 + 关卡数 × 2；每 5 关（第 5 / 10 关）额外加 1 只巨人 BOSS
/// · 僵尸类型按权重抽取：第 1-2 关只出普通；第 3 关起加路障；第 5 关起加撑杆
/// · 出怪节奏「前期慢后期快」：间隔从 [spawnIntervalStart] 渐变到 [spawnIntervalEnd]
/// · 题目难度联动：难度档位由关卡号决定（10 以内 → 20 以内 → 100 以内 →
///   乘法 → 混合），复用阶段 1 题库的 [QuestionGenerator.difficultyForLevel]
class LevelConfig {
  LevelConfig(this.level)
      : assert(level >= 1 && level <= LevelCatalog.totalLevels);

  final int level;

  static const double firstSpawnDelay = 2.5;

  /// 本关普通僵尸数量（不含 BOSS）
  /// 阶段 6：题量 ×2（僵尸与题目一一对应，多刷一倍的怪）
  /// 需求 5：再乘以家长设置的「数量系数」（默认 1.0，不改变原有数值）
  int get normalCount {
    final mul = SaveStore.instance.plantCountMul;
    final base = (5 + level * 2) * 2;
    if (mul == 1.0) return base;
    return (base * mul).round().clamp(2, 300);
  }

  /// 是否 BOSS 关（每 5 关；v0.18.6 起只决定是否额外混入新僵尸，
  /// 巨人 BOSS 已经改为**每关都有**，见 [bossCount]）
  bool get isBoss => level % 5 == 0;

  /// v0.18.6：巨人 BOSS 数量档位（每关都有巨人）。
  /// 需求：1~9 关 1 只；10~15 关 2 只；16~20 关 3 只。
  /// 定时模式下实际数量还会与「每 5 分钟 1 只」取较大值（见 [bossSchedule]）。
  int get bossCount => level >= 16 ? 3 : (level >= 10 ? 2 : 1);

  /// v0.18.6：巨人登场计划表。
  ///  · 定时模式：传关卡时长（秒）——数量 = max(档位, 时长 ÷ 5分钟)，
  ///    即「每 5 分钟出一个」，再与档位取大；登场时刻在时长内均匀分布，
  ///    保证数量再多也能全部出场（留在后半段才出会来不及打）。
  ///  · 不限时：返回「普通僵尸刷到几分之几时登场」的比例点
  ///    （第 1 只在 normalCount × 1/(n+1) 时，依此类推）。
  List<double> bossSchedule({double? durationSeconds}) {
    if (durationSeconds != null && durationSeconds > 0) {
      final timeBased = (durationSeconds / 300).floor();
      final count = math.max(bossCount, timeBased);
      return [
        for (int i = 1; i <= count; i++) durationSeconds * i / (count + 1)
      ];
    }
    return [for (int i = 1; i <= bossCount; i++) i / (bossCount + 1)];
  }

  /// v0.18.6：结束前 1 分钟的加场巨人是否启用（仅定时模式且时长 > 90 秒）
  bool hasFinalWave(double durationSeconds) =>
      durationSeconds > 0 && durationSeconds > 90;

  /// 本关僵尸总数（含 BOSS 与 BOSS 关混入的新僵尸）
  int get totalCount => normalCount + bossCount + bossMinionCount;

  /// 多只巨人之间的登场间隔（出怪节奏的倍数，避免同时出现两只巨人人墙）
  static const double bossWaveGap = 3.0;

  /// 出怪间隔（秒）：随进度从慢到快线性收紧。
  /// 数量系数放大时同步拉长间隔，否则一屏会挤满僵尸（体验崩坏）。
  double get spawnIntervalStart {
    final base = (4.8 - level * 0.18).clamp(2.4, 4.8);
    final mul = SaveStore.instance.plantCountMul;
    if (mul == 1.0) return base;
    return (base * mul.clamp(0.5, 2.0)).clamp(1.6, 8.0);
  }

  double get spawnIntervalEnd => spawnIntervalStart * 0.55;

  /// 题目难度档位（接口保持不变，只在这里传参）
  Difficulty get difficulty => QuestionGenerator.difficultyForLevel(level);

  /// 阶段 4B：家长设置过滤后的实际难度。
  /// 当前档位被家长关闭时，向下找最近的可用档位；全关则兜底 within10。
  Difficulty get effectiveDifficulty {
    final s = SaveStore.instance;
    bool allowed(Difficulty d) => switch (d) {
          Difficulty.within10 ||
          Difficulty.within20 ||
          Difficulty.within100Tens =>
            s.allowAddSub,
          Difficulty.timesTable => s.allowMul,
          Difficulty.mixed => s.allowMixed,
        };

    var d = difficulty;
    if (allowed(d)) return d;
    // 先向下找最近的可用档位（更简单的），找不到再向上找
    const order = [
      Difficulty.within10,
      Difficulty.within20,
      Difficulty.within100Tens,
      Difficulty.timesTable,
      Difficulty.mixed,
    ];
    final idx = order.indexOf(d);
    for (int i = idx - 1; i >= 0; i--) {
      if (allowed(order[i])) return order[i];
    }
    for (int i = idx + 1; i < order.length; i++) {
      if (allowed(order[i])) return order[i];
    }
    return Difficulty.within10; // 全关时兜底
  }

  /// 普通僵尸的种类权重。
  /// 需求：每一关多一种僵尸 —— 第 1 关只有普通僵尸，
  /// 之后每关战场上加入一种新僵尸（2 路障、3 撑杆、4 铁桶、5 报纸、
  /// 6 气球、7 巫师、8 疾跑、9 盾牌、10 冰霜、11 蜘蛛，
  /// 扩展包 E：12 投石车、13 挖掘、14 幽灵、15 蹦极），第 15 关阵容齐全。
  /// v0.16.0：关卡扩到 20 关 —— 第 16-20 关不再加新僵尸，
  /// 改为「高压强化关」：高危僵尸权重继续爬坡 + 出怪量按公式自然增长。
  Map<ZombieKind, int> get weights {
    final w = <ZombieKind, int>{ZombieKind.normal: 10};
    if (level >= 2) w[ZombieKind.cone] = math.min(3 + level - 2, 8);
    if (level >= 3) w[ZombieKind.poleVault] = math.min(2 + level - 3, 7);
    if (level >= 4) w[ZombieKind.bucket] = math.min(2 + level - 4, 6);
    if (level >= 5) w[ZombieKind.newspaper] = math.min(2 + level - 5, 5);
    if (level >= 6) w[ZombieKind.balloon] = math.min(2 + level - 6, 4);
    if (level >= 7) w[ZombieKind.wizard] = math.min(2 + level - 7, 3);
    if (level >= 8) w[ZombieKind.runner] = math.min(2 + level - 8, 4);
    if (level >= 9) w[ZombieKind.shield] = math.min(2 + level - 9, 4);
    if (level >= 10) w[ZombieKind.frost] = math.min(2 + level - 10, 3);
    if (level >= 11) w[ZombieKind.spider] = math.min(2 + level - 11, 3);
    // —— 扩展包 E：每关多一种新僵尸（12-15 关解锁期，权重封顶 3）——
    // 16 关起进入强化期：投石车 / 挖掘 / 幽灵权重上限提到 4~5，蹦极提到 3~4
    if (level >= 12) {
      w[ZombieKind.catapult] = math.min(2 + level - 12, level >= 16 ? 5 : 3);
    }
    if (level >= 13) {
      w[ZombieKind.digger] = math.min(2 + level - 13, level >= 16 ? 5 : 3);
    }
    if (level >= 14) {
      w[ZombieKind.ghost] = math.min(2 + level - 14, level >= 16 ? 4 : 3);
    }
    if (level >= 15) {
      w[ZombieKind.bungee] = level >= 19 ? 4 : (level >= 17 ? 3 : 2);
    }
    return w;
  }

  /// BOSS 关额外混入的新僵尸数量（第 10 关起 2 只，第 6~9 关的 BOSS 关为 1 只）
  int get bossMinionCount {
    if (!isBoss || level < 6) return 0;
    return level >= 10 ? 2 : 1;
  }

  /// 新僵尸池（不含普通 / 路障 / 撑杆），给 BOSS 关收尾强行混入；
  /// 随「每关多一种」的解锁线同步扩展。
  List<ZombieKind> get newKinds => [
        if (level >= 4) ZombieKind.bucket,
        if (level >= 5) ZombieKind.newspaper,
        if (level >= 6) ZombieKind.balloon,
        if (level >= 7) ZombieKind.wizard,
        if (level >= 8) ZombieKind.runner,
        if (level >= 9) ZombieKind.shield,
        if (level >= 10) ZombieKind.frost,
        if (level >= 11) ZombieKind.spider,
        // —— 扩展包 E ——
        if (level >= 12) ZombieKind.catapult,
        if (level >= 13) ZombieKind.digger,
        if (level >= 14) ZombieKind.ghost,
        if (level >= 15) ZombieKind.bungee,
      ];

  /// 从新僵尸池里抽一只（池空则退回普通权重）
  ZombieKind rollNewKind(math.Random rnd) {
    final pool = newKinds;
    if (pool.isEmpty) return rollKind(rnd);
    return pool[rnd.nextInt(pool.length)];
  }

  /// 按权重随机抽一种普通僵尸
  ZombieKind rollKind(math.Random rnd) {
    final w = weights;
    final sum = w.values.reduce((a, b) => a + b);
    var r = rnd.nextInt(sum);
    for (final e in w.entries) {
      r -= e.value;
      if (r < 0) return e.key;
    }
    return ZombieKind.normal;
  }

  /// 某进度（0~1）下的出怪间隔。
  /// v0.18.6：曲线从线性改为 1.6 次幂——前半段降得慢、后半段降得快，
  /// 「后期越来越密」的压迫感更强（仍然单调递减，且两端点不变）。
  double intervalAt(double progress) {
    final p = progress.clamp(0.0, 1.0);
    final curved = math.pow(p, 1.6).toDouble();
    return spawnIntervalStart +
        (spawnIntervalEnd - spawnIntervalStart) * curved;
  }

  /// v0.18.6：同关出怪数量逐步增加——某进度下每次出怪同时出几只。
  /// 前 50% 每次 1 只；50%~80% 每次 2 只；80% 以后每次 3 只。
  /// （战场侧会按剩余量截断，不会超出本关总数。）
  int burstCountAt(double progress) {
    final p = progress.clamp(0.0, 1.0);
    if (p >= 0.8) return 3;
    if (p >= 0.5) return 2;
    return 1;
  }
}

/// 关卡目录：静态查询入口
class LevelCatalog {
  LevelCatalog._();

  /// v0.16.0：关卡扩到 20 关（第 15 关集齐阵容，16-20 关为高压强化关）
  static const int totalLevels = 20;

  static bool isValid(int level) => level >= 1 && level <= totalLevels;
}
