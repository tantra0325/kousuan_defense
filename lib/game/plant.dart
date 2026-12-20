// 三个子类构造给 level 默认值 1，无法整体转 super 参数（lint 误报）
// ignore_for_file: use_super_parameters

import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'bullet.dart'; // 扩展包 A：BulletEffect（子弹效果枚举）

/// ===================================================================
/// 阶段 2：植物模块（基类 + 三种植物）
/// ===================================================================
///
/// · 🌱 豌豆射手  20 币  伤害 1        每答对一题发一发
/// · 🌻 向日葵    25 币  不攻击        答对时每株额外 +2 金币（可叠加）
/// · ❄️ 寒冰射手  30 币  伤害 1        命中后僵尸速度 ×0.5 持续 2 秒
///
/// 等级 1~3：每升 1 级伤害 +50%，统一走 [PlantInfo.getDamage]，
/// 后续新植物只要进这个工厂就能享受等级公式。
/// 升级费按「战力增幅占比」定价（见 [PlantInfo.upgradeCostOf]），
/// 保证每 1 金币买到的战力在任何植物、任何等级都一致。

/// 扩展包 C：新增 4 种「新机制型」植物（玉米 / 辣椒 / 葡萄 / 三叶草），
/// 机制各不相同，与扩展包 A 的 7 种不重复；商店共 11 种。
enum PlantKind {
  pea,
  sun,
  snow,
  cactus,
  mushroom,
  lightning,
  wallnut,
  corn, // 🌽 玉米投手：答对定身同行最近僵尸
  pepper, // 🌶️ 火爆辣椒：每答对 3 题烧整行
  grape, // 🍇 葡萄弹：答对向随机 3~5 行溅射
  clover, // 🍀 三叶草：答对吹飞全部飞行僵尸
  // —— 扩展包 E：4 种「新机制型」植物（机制与 A/C 全不重复）——
  garlic, // 🧄 大蒜：被啃 N 次后消失，每次让僵尸换行
  boomerang, // 🍌 香蕉回旋镖：答对飞出折返，同只僵尸最多吃 2 次
  thistle, // 🎯 导向蓟：答对发追踪弹，锁定全场血最厚的僵尸
  spore, // 🍄‍🟫 孢子蘑菇：被啃死时向 3×3 格释放孢子
}

/// 工厂：按种类造植物（战场种植 / 存档恢复都走这里）
class PlantFactory {
  PlantFactory._();

  static Plant create({
    required PlantKind kind,
    required int row,
    required int col,
    required Vector2 cellCenter,
    required double cellSize,
    int level = 1,
  }) {
    switch (kind) {
      case PlantKind.pea:
        return Peashooter(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.sun:
        return Sunflower(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.snow:
        return SnowPea(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      // 扩展包 A：4 种新植物
      case PlantKind.cactus:
        return Cactus(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.mushroom:
        return Mushroom(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.lightning:
        return LightningReed(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.wallnut:
        return TallWallnut(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      // —— 扩展包 C：4 种新植物 ——
      case PlantKind.corn:
        return CornPitcher(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.pepper:
        return Pepper(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.grape:
        return GrapeCannon(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.clover:
        return Clover(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      // —— 扩展包 E：4 种新植物 ——
      case PlantKind.garlic:
        return Garlic(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.boomerang:
        return BananaBoomerang(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.thistle:
        return Thistle(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
      case PlantKind.spore:
        return SporeMushroom(
            row: row,
            col: col,
            cellCenter: cellCenter,
            cellSize: cellSize,
            level: level);
    }
  }
}

/// 种植失败原因（UI 据此给儿童友好的温和提示）
enum PlantFailReason { none, busy, cooling, occupied, noCoins, locked }

/// 植物静态配置 + 全局统一的数值入口
class PlantInfo {
  PlantInfo._();

  static const int maxLevel = 3;

  /// 本体价（需求：价格恢复到 v0.12.0 版本；扩展包 C 4 种为新增定价）
  static const Map<PlantKind, int> cost = {
    PlantKind.pea: 20,
    PlantKind.sun: 30,
    PlantKind.snow: 50,
    // v0.12.0 的扩展包 A 定价
    PlantKind.cactus: 45,
    PlantKind.mushroom: 35,
    PlantKind.lightning: 60,
    PlantKind.wallnut: 55,
    // 扩展包 C 定价
    PlantKind.corn: 70,
    PlantKind.pepper: 90,
    PlantKind.grape: 65,
    PlantKind.clover: 40,
    // 扩展包 E 定价（需求指定：45 / 75 / 85 / 55）
    PlantKind.garlic: 45,
    PlantKind.boomerang: 75,
    PlantKind.thistle: 85,
    PlantKind.spore: 55,
  };

  static const Map<PlantKind, double> baseDamage = {
    PlantKind.pea: 1,
    PlantKind.sun: 0, // 向日葵不造成伤害
    PlantKind.snow: 1,
    PlantKind.cactus: 0.5, // 靠穿透覆盖同行多只
    PlantKind.mushroom: 1, // 直伤 + 中毒 DoT
    PlantKind.lightning: 1, // 每次电击 1 点
    PlantKind.wallnut: 0, // 纯肉盾
    // 扩展包 C：玉米定身 / 三叶草吹飞都不造成伤害
    PlantKind.corn: 0,
    PlantKind.grape: 1, // 每颗葡萄 1 点，溅射 1 格内所有僵尸
    PlantKind.clover: 0,
    // 辣椒伤害不走通用 ×1.5 公式（需求：每级 +1），见 [blastDamage]
    PlantKind.pepper: 3,
    // —— 扩展包 E ——
    PlantKind.garlic: 0, // 不攻击，靠换行拖住僵尸
    PlantKind.boomerang: 1, // 去程 + 回程各 1 次 → 战力 ×2
    PlantKind.thistle: 1, // 必中追踪弹
    PlantKind.spore: 0, // 不主动攻击，死亡时才溅射，见 [sporeDamage]
  };

  static const Map<PlantKind, String> emoji = {
    PlantKind.pea: '🌱',
    PlantKind.sun: '🌻',
    PlantKind.snow: '❄️',
    PlantKind.cactus: '🌵',
    PlantKind.mushroom: '🍄',
    PlantKind.lightning: '⚡',
    PlantKind.wallnut: '🥜',
    PlantKind.corn: '🌽',
    PlantKind.pepper: '🌶️',
    PlantKind.grape: '🍇',
    PlantKind.clover: '🍀',
    PlantKind.garlic: '🧄',
    PlantKind.boomerang: '🍌',
    PlantKind.thistle: '🎯',
    PlantKind.spore: '🍄‍🟫',
  };

  static const Map<PlantKind, String> name = {
    PlantKind.pea: '豌豆射手',
    PlantKind.sun: '向日葵',
    PlantKind.snow: '寒冰射手',
    PlantKind.cactus: '仙人掌',
    PlantKind.mushroom: '毒蘑菇',
    PlantKind.lightning: '闪电芦苇',
    PlantKind.wallnut: '高坚果',
    PlantKind.corn: '玉米投手',
    PlantKind.pepper: '火爆辣椒',
    PlantKind.grape: '葡萄弹',
    PlantKind.clover: '三叶草',
    PlantKind.garlic: '大蒜',
    PlantKind.boomerang: '香蕉回旋镖',
    PlantKind.thistle: '导向蓟',
    PlantKind.spore: '孢子蘑菇',
  };

  /// v0.20.0：本地化植物名（UI 显示用）。中文 Map 保留给测试与逻辑。
  static String nameOf(PlantKind kind) {
    final zh = name[kind]!;
    switch (kind) {
      case PlantKind.pea: return L10n.I.t(zh, 'Peashooter');
      case PlantKind.sun: return L10n.I.t(zh, 'Sunflower');
      case PlantKind.snow: return L10n.I.t(zh, 'Snow Pea');
      case PlantKind.cactus: return L10n.I.t(zh, 'Cactus');
      case PlantKind.mushroom: return L10n.I.t(zh, 'Poison Mushroom');
      case PlantKind.lightning: return L10n.I.t(zh, 'Lightning Reed');
      case PlantKind.wallnut: return L10n.I.t(zh, 'Tall Wallnut');
      case PlantKind.corn: return L10n.I.t(zh, 'Corn Pitcher');
      case PlantKind.pepper: return L10n.I.t(zh, 'Jalapeno');
      case PlantKind.grape: return L10n.I.t(zh, 'Grape Cannon');
      case PlantKind.clover: return L10n.I.t(zh, 'Clover');
      case PlantKind.garlic: return L10n.I.t(zh, 'Garlic');
      case PlantKind.boomerang: return L10n.I.t(zh, 'Banana Boomerang');
      case PlantKind.thistle: return L10n.I.t(zh, 'Guided Thistle');
      case PlantKind.spore: return L10n.I.t(zh, 'Spore Mushroom');
    }
  }

  static int costOf(PlantKind kind) => cost[kind]!;

  /// 仙人掌一发子弹平均能打到几只（穿透整行；按 3 只折算战力，和别的植物同口径）
  static const int cactusHitsPerShot = 3;

  /// ★ 战力当量：每答对一题带来的收益，统一折算成「等效伤害」。
  /// 升级费就按这个口径定价 —— 各植物、各等级都同一把尺子量。
  static double powerOf(PlantKind kind, int level) {
    switch (kind) {
      case PlantKind.pea:
      case PlantKind.snow:
        return getDamage(kind, level);
      case PlantKind.cactus:
        // 穿透：一发穿一整行，按 3 只折算
        return getDamage(kind, level) * cactusHitsPerShot;
      case PlantKind.mushroom:
        // 直伤 + 中毒打满（0.5/秒 × 3 秒）
        return getDamage(kind, level) + poisonDps * poisonSeconds;
      case PlantKind.lightning:
        // 等级同时涨「电击只数」和「每只伤害」，两条相乘
        return electricTargets(level) * getDamage(kind, level);
      case PlantKind.sun:
        // 经济位：按每题的额外金币折算
        return sunflowerBonus(level).toDouble();
      case PlantKind.wallnut:
        // 肉盾位：按能扛的秒数折算
        return chewSecondsAt(kind, level);
      // —— 扩展包 C ——
      case PlantKind.corn:
        // 定身位：定身秒数 × 2（冻结一秒 ≈ 2 点等效伤害）
        return stunSeconds(level) * 2;
      case PlantKind.pepper:
        // 每 3 题烧整行 → 每题均摊 = 伤害 ×3 ÷3 = 伤害本身
        return blastDamage(level).toDouble();
      case PlantKind.grape:
        // 随机行溅射：按目标行数 × 1 点折算
        return targetRows(level).toDouble();
      case PlantKind.clover:
        // 吹飞一只飞行僵尸当量 2；Lv2/Lv3 附带全场风压减速（1/2 秒 = 0.5/1）
        return 2 + (level - 1) * 0.5;
      // —— 扩展包 E ——
      case PlantKind.garlic:
        // 拖住位：能扛几次啃食（每次都把僵尸换行，当量 ≈ 1 点伤害）
        return garlicMaxChews(level).toDouble();
      case PlantKind.boomerang:
        // 去程 + 回程各命中一次 → 每答对 ≈ 2 发
        return getDamage(kind, level) * 2;
      case PlantKind.thistle:
        // 必中 + 无视行 → 每发按 3 点当量（与仙人掌穿透同口径）
        return thistleCount(level) * getDamage(kind, level) * cactusHitsPerShot;
      case PlantKind.spore:
        // 死亡溅射一次的总伤害（3×3 格）
        return sporeDamage(level);
    }
  }

  // =================================================================
  // 扩展包 C：新植物数值（全部集中在这里，改数值图鉴自动同步）
  // =================================================================

  /// 🌽 玉米投手：定身秒数 Lv1=1.5、Lv2=1.8、Lv3=2.1（每级 +0.3）
  static double stunSeconds(int level) => 1.2 + 0.3 * level;

  /// 🌶️ 火爆辣椒：每答对 3 题引爆一次
  static const int pepperInterval = 3;

  /// 🌶️ 火爆辣椒：引爆后的冷却秒数
  static const double pepperCooldown = 10;

  /// 🌶️ 火爆辣椒：整行伤害 Lv1=3、Lv2=4、Lv3=5（需求：每级 +1，
  /// 不走通用 ×1.5 公式）
  static double blastDamage(int level) => (2 + level).toDouble();

  /// 🍇 葡萄弹：目标行数 Lv1=3、Lv2=4、Lv3=5（上限 5 行，随机不重复）
  static int targetRows(int level) => (2 + level).clamp(3, 5);

  /// 🍇 葡萄弹：溅射半径（1 格内的僵尸都吃伤害）
  static const int grapeSplashCols = 1;

  /// 🍀 三叶草：Lv2/Lv3 吹飞时的全场风压减速秒数（Lv1 = 0 = 无风压）
  static double windSlowSeconds(int level) =>
      (level - 1).clamp(0, maxLevel - 1).toDouble();

  // —— 扩展包 E：新植物数值（改这里，图鉴 / 商店自动同步）——

  /// 🧄 大蒜：能被啃几次，Lv1=3、Lv2=4、Lv3=5（需求：每级 +1，最多 5 次）
  static int garlicMaxChews(int level) => (2 + level).clamp(3, 5);

  /// 🎯 导向蓟：答对发射的追踪弹数量，Lv1=1、Lv2=2、Lv3=3（每级 +1）
  static int thistleCount(int level) => level.clamp(1, 3);

  /// 🍄‍🟫 孢子蘑菇：死亡溅射伤害，Lv1=2、Lv2=3、Lv3=4（需求：每级 +1）
  static double sporeDamage(int level) => (1 + level).toDouble();

  /// 🍄‍🟫 孢子蘑菇：溅射范围 = 自身格向四周各扩 1 格（3×3）
  static const int sporeRadius = 1;

  /// 植物血量（扩展包 E：投石车的石块会砸血；啃食仍走耐久秒数）。
  /// 普通植物 6（挨 3 块石头）、高坚果更结实 12。
  static double plantHpOf(PlantKind kind) => kind == PlantKind.wallnut ? 12 : 6;

  /// 一句话特性（商店卡片 / 升级面板给家长和孩子看）
  static String traitOf(PlantKind kind, {int level = 1}) {
    switch (kind) {
      case PlantKind.pea:
        return L10n.I.t('单发豌豆', 'Single pea shot');
      case PlantKind.sun:
        return L10n.I.t('不攻击，答对每株 +${sunflowerBonus(level)} 金币', 'No attack, +${sunflowerBonus(level)} coins per plant on correct answer');
      case PlantKind.snow:
        return L10n.I.t('命中减速 2 秒', 'Slows zombies 2s on hit');
      case PlantKind.cactus:
        return L10n.I.t('穿透整行（每只 ${PlantInfo.getDamage(kind, level)}）', 'Pierces the whole row (${PlantInfo.getDamage(kind, level)} each)');
      case PlantKind.mushroom:
        return L10n.I.t('中毒 0.5/秒 × 3 秒', 'Poison 0.5/s × 3s');
      case PlantKind.lightning:
        return L10n.I.t('答对电击 ${PlantInfo.electricTargets(level)} 只', 'Zaps ${PlantInfo.electricTargets(level)} zombies on correct answer');
      case PlantKind.wallnut:
        return L10n.I.t('耐久 ${chewSecondsAt(kind, level).toInt()} 秒（${(chewSecondsAt(kind, level) / 5).round()} 倍）', 'Lasts ${chewSecondsAt(kind, level).toInt()}s (${(chewSecondsAt(kind, level) / 5).round()}×)');
      // —— 扩展包 C ——
      case PlantKind.corn:
        return L10n.I.t('答对定身同行最近僵尸 ${stunSeconds(level)} 秒', 'Freezes nearest zombie in row ${stunSeconds(level)}s on correct answer');
      case PlantKind.pepper:
        return L10n.I.t('每答对 3 题烧整行（每只 ${_num0(blastDamage(level))}）', 'Burns whole row every 3 correct (${_num0(blastDamage(level))} each)');
      case PlantKind.grape:
        return L10n.I.t('答对向 ${targetRows(level)} 行发葡萄（溅射 1 格）', 'Fires grapes at ${targetRows(level)} rows on correct (1-tile splash)');
      case PlantKind.clover:
        return level <= 1
            ? L10n.I.t('答对吹飞全部飞行僵尸', 'Blows away all flying zombies on correct')
            : L10n.I.t('吹飞 + 全场风压减速 ${windSlowSeconds(level)} 秒', 'Blow away + wind-slow all for ${windSlowSeconds(level)}s');
      // —— 扩展包 E ——
      case PlantKind.garlic:
        return L10n.I.t('被啃 ${garlicMaxChews(level)} 次，每次让僵尸换行', 'Survives ${garlicMaxChews(level)} chews, each forces a lane change');
      case PlantKind.boomerang:
        return L10n.I.t('答对飞出折返（每只最多吃 ${_num0(getDamage(kind, level))} ×2）', 'Boomerangs on correct (${_num0(getDamage(kind, level))} ×2 per zombie)');
      case PlantKind.thistle:
        return L10n.I.t('答对发 ${thistleCount(level)} 枚追踪弹（必中血最厚）', 'Fires ${thistleCount(level)} homing shots (hits the toughest) on correct');
      case PlantKind.spore:
        return L10n.I.t('被啃死时 3×3 格溅射 ${_num0(sporeDamage(level))}', '3×3 spore splash ${_num0(sporeDamage(level))} on death');
    }
  }

  /// 3.0 → "3"（辣椒伤害恒为整数，孩子看不惯 ".0"）
  static String _num0(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static double chewSecondsOf(PlantKind kind) => chewSeconds[kind] ?? 5;

  /// ★ 升级费用（需求：价格标准完全还原至最初）——
  /// 恢复第一版的「本体价 × 当前等级」：Lv1→2 花 1 份本体价、Lv2→3 花 2 份。
  /// 例：豌豆 20 → 升 Lv2 花 20、升 Lv3 花 40。
  static int upgradeCostOf(PlantKind kind, int currentLevel) {
    if (currentLevel >= maxLevel) return 0; // 已封顶
    return costOf(kind) * currentLevel;
  }

  /// 某一级要花多少金币（Lv1 = 本体价，Lv2/Lv3 = 升到这一级的费用）
  static int levelCost(PlantKind kind, int level) =>
      level <= 1 ? costOf(kind) : upgradeCostOf(kind, level - 1);

  /// 从买到手一路升到 Lv3 的总花费（图鉴「升满共 X 币」）
  static int costToMax(PlantKind kind) => [
        for (int lv = 1; lv <= maxLevel; lv++) levelCost(kind, lv),
      ].fold(0, (a, b) => a + b);

  /// 解锁所需通过的关卡数（0 = 一开始就有）。
  /// 需求：每一关多一种植物 —— 初始豌豆 + 向日葵（经济保底），
  /// 之后每通过 1 关解锁一种，通关 9 关集齐全部 11 种。
  static const Map<PlantKind, int> unlockAfterBeating = {
    PlantKind.pea: 0,
    PlantKind.sun: 0,
    PlantKind.snow: 1,
    PlantKind.cactus: 2,
    PlantKind.mushroom: 3,
    PlantKind.lightning: 4,
    PlantKind.wallnut: 5,
    PlantKind.corn: 6,
    PlantKind.pepper: 7,
    PlantKind.grape: 8,
    PlantKind.clover: 9,
    // 扩展包 E：新需求改解锁节奏——大蒜 10 / 香蕉回旋镖 11 / 导向蓟 12 / 孢子 13
    PlantKind.garlic: 10,
    PlantKind.boomerang: 11,
    PlantKind.thistle: 12,
    PlantKind.spore: 13,
  };

  /// ⚡ 闪电芦苇的电击目标数：Lv1=3、Lv2=4、Lv3=5（上限 5）
  static int electricTargets(int level) => (2 + level).clamp(3, 5);

  /// 🌻 向日葵：答对时每株额外金币，Lv1=2、Lv2=3、Lv3=4（每级 +1）
  static int sunflowerBonus(int level) =>
      2 + (level - 1).clamp(0, maxLevel - 1);

  /// 🥜 高坚果：被啃耐久秒数，Lv1=15、Lv2=18、Lv3=21（每级 +3 秒）
  static double chewSecondsAt(PlantKind kind, int level) {
    final base = chewSecondsOf(kind);
    if (kind != PlantKind.wallnut) return base; // 其他植物耐久不随等级变
    return base + 3.0 * (level - 1).clamp(0, maxLevel - 1);
  }

  /// 中毒：每秒伤害与持续秒数（要求：0.5 血/秒 × 3 秒）
  static const double poisonDps = 0.5;
  static const double poisonSeconds = 3;

  /// 被啃食的耐久秒数（高坚果 15 秒 = 普通植物的 3 倍）
  static const Map<PlantKind, double> chewSeconds = {
    PlantKind.pea: 5,
    PlantKind.sun: 5,
    PlantKind.snow: 5,
    PlantKind.cactus: 5,
    PlantKind.mushroom: 5,
    PlantKind.lightning: 5,
    PlantKind.wallnut: 15,
    PlantKind.corn: 5,
    PlantKind.pepper: 5,
    PlantKind.grape: 5,
    PlantKind.clover: 5,
    // 扩展包 E：大蒜每次被啃也是 5 秒一轮（啃完换行不消失）
    PlantKind.garlic: 5,
    PlantKind.boomerang: 5,
    PlantKind.thistle: 5,
    PlantKind.spore: 5,
  };

  /// 该植物当前是否已解锁（maxBeaten = 存档里的最高通过关卡数）
  static bool isUnlocked(PlantKind kind, int maxBeaten) =>
      maxBeaten >= (unlockAfterBeating[kind] ?? 0);

  /// 该植物升级后是否真的变强（有等级收益）。
  /// 每种植物看自己的成长维度：伤害 / 电击只数 / 金币 / 耐久；
  /// 逐级取「特征值」，只要不全都一样就算有收益（防止再出现「升了没变化」）。
  static bool hasLevelGain(PlantKind kind) =>
      {for (int lv = 1; lv <= maxLevel; lv++) _gainSignature(kind, lv)}.length >
      1;

  /// 某等级的成长特征值（升一级只要这里变了，就是真的变强）
  static String _gainSignature(PlantKind kind, int lv) => switch (kind) {
        PlantKind.lightning => '${electricTargets(lv)}/${getDamage(kind, lv)}',
        PlantKind.sun => '${sunflowerBonus(lv)}',
        PlantKind.wallnut => '${chewSecondsAt(kind, lv)}',
        // 扩展包 C：各看自己的成长维度
        PlantKind.corn => '${stunSeconds(lv)}',
        PlantKind.pepper => '${blastDamage(lv)}',
        PlantKind.grape => '${targetRows(lv)}',
        PlantKind.clover => '${windSlowSeconds(lv)}',
        // —— 扩展包 E：各看自己的成长维度 ——
        PlantKind.garlic => '${garlicMaxChews(lv)}',
        PlantKind.boomerang => '${getDamage(kind, lv)}',
        PlantKind.thistle => '${thistleCount(lv)}',
        PlantKind.spore => '${sporeDamage(lv)}',
        _ => '${getDamage(kind, lv)}',
      };

  /// ★ 统一伤害入口（需求指定）：等级每 +1，伤害 +50%。
  /// 返回 double：豌豆 Lv1=1 → Lv2=1.5 → Lv3=2，取整会让 Lv2/Lv3 一样。
  static double getDamage(PlantKind kind, int level) =>
      baseDamage[kind]! * (1 + 0.5 * (level - 1));
}

/// 植物基类：位置 / 等级 / 数值 / 公共绘制（花盆、茎、等级星星）
abstract class Plant extends PositionComponent {
  Plant({
    required this.kind,
    required this.level,
    required this.row,
    required this.col,
    required Vector2 cellCenter,
    required this.cellSize,
  }) : super(
          position: cellCenter,
          size: Vector2.all(cellSize),
          anchor: Anchor.center,
          priority: 10,
        );

  final PlantKind kind;
  final int row;
  final int col;
  final double cellSize;

  /// 等级 1~3，升级时由主控直接 ++
  int level;

  /// 会「答对发子弹」的植物（向前飞一颗弹）。
  /// 扩展包 C：4 种新植物都不发直射弹 —— 玉米投黄油、辣椒整行引爆、
  /// 葡萄溅射、三叶草吹风，全部由主控在答对结算里特殊处理。
  static const Set<PlantKind> _directShooters = {
    PlantKind.pea,
    PlantKind.snow,
    PlantKind.cactus,
    PlantKind.mushroom,
  };

  /// 是否会开火（向日葵攒金币、闪电走电击，都不发子弹）
  bool get shoots => _directShooters.contains(kind);

  /// 是否带减速（寒冰射手 true）
  bool get slows => kind == PlantKind.snow;

  /// 是否带中毒（毒蘑菇 true）
  bool get poisons => kind == PlantKind.mushroom;

  /// 子弹是否穿透（仙人掌 true：同行所有僵尸依次受伤）
  bool get pierces => kind == PlantKind.cactus;

  /// 是否是电击型（闪电芦苇 true：不发子弹，答对时放电）
  bool get isElectric => kind == PlantKind.lightning;

  // ── 扩展包 A：两个可选钩子，老植物行为完全不变 ────────────────

  /// 答对时的额外行为钩子。默认什么都不做；
  /// 闪电芦苇返回「本次要电击的僵尸只数」，由主控去挑目标。
  int onCorrectAnswer() => isElectric ? PlantInfo.electricTargets(level) : 0;

  /// 命中效果钩子：返回本株子弹携带的效果（穿透 / 中毒 / 减速）。
  BulletEffect bulletEffect() {
    if (pierces) return BulletEffect.pierce;
    if (poisons) return BulletEffect.poison;
    if (slows) return BulletEffect.frozen;
    return BulletEffect.normal;
  }

  /// 被僵尸啃食的耐久秒数（普通 5 秒、高坚果 15 秒）
  double get chewSeconds => PlantInfo.chewSecondsAt(kind, level);

  /// 剩余耐久（秒）；> 0 表示正在被啃。由主控维护。
  double chewLeft = 0;

  /// 剩余耐久比例（1 = 满血，0 = 快被吃光），高坚果据此画裂纹
  double get chewRatio =>
      chewLeft <= 0 ? 1 : (chewLeft / chewSeconds).clamp(0.0, 1.0);

  /// 当前伤害：统一走 [PlantInfo.getDamage]
  double get damage => PlantInfo.getDamage(kind, level);

  /// 封顶或「升级没收益」都不让升（对应图鉴上「升级不改变这项数值」的提示）
  bool get canUpgrade =>
      level < PlantInfo.maxLevel && PlantInfo.hasLevelGain(kind);

  int get upgradeCost => PlantInfo.upgradeCostOf(kind, level);

  /// 后仰动画进度（1 → 0）
  double _kick = 0;
  double _time = math.Random().nextDouble() * 6;

  // —— 扩展包 D：冰霜僵尸死亡冻结 ——
  /// 被冻结的剩余秒数（>0 = 不能开火 / 放电 / 投掷，头顶结冰晶）
  double frozenLeft = 0;
  bool get isFrozen => frozenLeft > 0;

  /// 冻结指定秒数（重复冻结只刷新时间，不叠加）
  void applyFreeze(double seconds) {
    frozenLeft = math.max(frozenLeft, seconds);
  }

  // —— 扩展包 E：植物血量（投石车石块砸血；啃食仍走耐久秒数）——
  /// 当前血量，归零即被砸毁（由主控移除并结算）
  double plantHp = PlantInfo.plantHpOf(PlantKind.pea);

  /// 扩展包 E：大蒜已承受的完整啃食次数（达到上限才消失）
  int chewsTaken = 0;

  /// 砸毁 / 啃烂时是否已结算过死亡（防止重复触发孢子）
  bool deathHandled = false;

  /// 投石车石块等造成的植物伤害；返回 true = 被砸毁
  bool takePlantDamage(double dmg) {
    if (deathHandled) return false;
    plantHp -= dmg;
    if (plantHp <= 0) {
      plantHp = 0;
      return true;
    }
    return false;
  }

  // —— 扩展包 C：火爆辣椒的私有计数（独立于全局连击）——
  /// 该株辣椒自己的「累计答对」计数（每 3 次引爆一次）
  int correctStreak = 0;

  /// 引爆后的冷却剩余秒数（冷却中不计答对）
  double blastCooldownLeft = 0;

  /// 视觉发光条（辣椒引爆红光 / 三叶草吹风风叶摆动），1 → 0 自动衰减
  double glowFx = 0;

  @override
  void update(double dt) {
    _time += dt;
    if (_kick > 0) _kick = math.max(0, _kick - dt * 4);
    if (frozenLeft > 0) frozenLeft = math.max(0, frozenLeft - dt);
    if (blastCooldownLeft > 0) {
      blastCooldownLeft = math.max(0, blastCooldownLeft - dt);
    }
    if (glowFx > 0) glowFx = math.max(0, glowFx - dt * 2);
  }

  /// 触发一次开火动画；返回枪口位置（+x 朝僵尸来的方向）。
  /// 向日葵调用时只做「开心摇摆」，返回 null。
  Vector2? shoot() {
    _kick = 1;
    if (!shoots) return null;
    return position + Vector2(size.x * 0.34, -size.y * 0.02);
  }

  @override
  void render(Canvas canvas) {
    final s = size.x;
    final sway = math.sin(_time * 2.2 + col) * 0.02;
    final pushBack = _kick * s * 0.06;
    // 阶段 5：idle 呼吸动画（缩放 0.98~1.02，各株相位错开更自然）
    final breath = 1 + math.sin(_time * 2.6 + col * 1.3) * 0.02;

    canvas.save();
    canvas.translate(size.x / 2, size.y / 2);
    canvas.translate(-pushBack, 0);
    canvas.rotate(sway);
    canvas.scale(breath);

    // 阴影
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(0, s * 0.42), width: s * 0.62, height: s * 0.2),
      Paint()..color = Colors.black.withOpacity(0.12),
    );

    // 花盆 / 泥土底
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(0, s * 0.34), width: s * 0.56, height: s * 0.2),
        Radius.circular(s * 0.08),
      ),
      Paint()..color = const Color(0xFFB4794F),
    );

    // 茎
    final stemPaint = Paint()
      ..color = const Color(0xFF4CAF50)
      ..strokeWidth = s * 0.09
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, s * 0.28), Offset(0, -s * 0.02), stemPaint);

    // 叶子
    canvas.save();
    canvas.translate(-s * 0.02, s * 0.16);
    canvas.rotate(-0.5);
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(-s * 0.12, 0), width: s * 0.3, height: s * 0.14),
      Paint()..color = const Color(0xFF68C96A),
    );
    canvas.restore();

    // 子类画各自的「头部」
    drawBody(canvas, s, Offset(0, -s * 0.18));

    // 等级星星（Lv1 一颗，往上加）
    _drawStars(canvas, s);

    // 扩展包 D：被冻结时头顶盖一块半透明冰晶
    if (frozenLeft > 0) {
      final t = (frozenLeft / 3).clamp(0.25, 1.0); // 快解冻时冰变薄
      final iceRect = Rect.fromCenter(
          center: Offset(0, -s * 0.18), width: s * 0.72, height: s * 0.9);
      canvas.drawRRect(
        RRect.fromRectAndRadius(iceRect, Radius.circular(s * 0.14)),
        Paint()
          ..color = const Color(0xFF9ED8F5).withOpacity(0.45 * t)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(iceRect, Radius.circular(s * 0.14)),
        Paint()
          ..color = const Color(0xFF4BA3D8).withOpacity(0.7 * t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      // 冰花
      canvas.drawLine(Offset(0, -s * 0.45), Offset(0, s * 0.05),
          Paint()..color = Colors.white.withOpacity(0.5 * t));
      canvas.drawLine(Offset(-s * 0.22, -s * 0.2), Offset(s * 0.22, -s * 0.2),
          Paint()..color = Colors.white.withOpacity(0.4 * t));
    }

    // 开火闪光（只有射手类）
    if (shoots && _kick > 0.55) {
      canvas.drawCircle(
        Offset(size.x * 0.42, size.y * 0.44),
        s * 0.1 * _kick,
        Paint()..color = Colors.white,
      );
    }

    canvas.restore();
  }

  /// 子类实现：画头部（圆心在本地坐标 (0, -s*0.18)）
  void drawBody(Canvas canvas, double s, Offset headC);

  /// 头顶等级星星：Lv1~Lv3 分别 1/2/3 颗小金星
  void _drawStars(Canvas canvas, double s) {
    if (level <= 1) return;
    const starR = 3.2; // 相对尺寸由外层 scale 控制
    for (int i = 0; i < level; i++) {
      final dx = (i - (level - 1) / 2) * starR * 2.6;
      _drawStar(
        canvas,
        Offset(s * 0.5 + dx, s * 0.02),
        starR,
        const Color(0xFFFFC93C),
      );
    }
  }

  void _drawStar(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final ang = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? r : r * 0.45;
      final p = c + Offset(math.cos(ang) * rad, math.sin(ang) * rad);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawPath(path, Paint()..color = color);
  }
}

/// 🌱 豌豆射手：经典绿豌豆
class Peashooter extends Plant {
  Peashooter({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.pea, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    canvas.drawCircle(
        headC, s * 0.27, Paint()..color = const Color(0xFF9BE05B));
    canvas.drawCircle(
        headC,
        s * 0.27,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xFF6FBF3F));

    // 炮口（开火时向前伸出）
    final muzzleX = s * (0.2 + _kick * 0.08);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(muzzleX, headC.dy - s * 0.04),
            width: s * 0.2,
            height: s * 0.18),
        Radius.circular(s * 0.07),
      ),
      Paint()..color = const Color(0xFF7ECC45),
    );
    canvas.drawCircle(Offset(muzzleX + s * 0.06, headC.dy - s * 0.04),
        s * 0.055, Paint()..color = const Color(0xFF4E8C2A));

    _drawEyes(canvas, s, headC);
  }
}

/// 🌻 向日葵：不攻击，答对时每株额外 +2 金币
class Sunflower extends Plant {
  Sunflower({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.sun, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 花瓣：12 片黄瓣
    final petal = Paint()..color = const Color(0xFFFFD54F);
    for (int i = 0; i < 12; i++) {
      canvas.save();
      canvas.translate(headC.dx, headC.dy);
      canvas.rotate(i * math.pi / 6 + math.sin(_time * 1.5) * 0.04);
      canvas.drawOval(
        Rect.fromLTWH(-s * 0.055, -s * 0.42, s * 0.11, s * 0.17),
        petal,
      );
      canvas.restore();
    }
    // 花盘 + 笑脸
    canvas.drawCircle(headC, s * 0.2, Paint()..color = const Color(0xFF8D6E3A));
    _drawEyes(canvas, s, headC.translate(0, -s * 0.02), scale: 0.8);
    // 微笑
    canvas.drawArc(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.015),
          width: s * 0.16,
          height: s * 0.14),
      0.3,
      math.pi - 0.6,
      false,
      Paint()
        ..color = const Color(0xFF3E2C1A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round,
    );
  }
}

/// ❄️ 寒冰射手：冰蓝豌豆，命中减速 2 秒
class SnowPea extends Plant {
  SnowPea({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.snow, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 头部淡蓝 + 冰晶描边
    canvas.drawCircle(
        headC, s * 0.27, Paint()..color = const Color(0xFF9ED8F5));
    canvas.drawCircle(
        headC,
        s * 0.27,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xFF4BA3D8));

    final muzzleX = s * (0.2 + _kick * 0.08);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(muzzleX, headC.dy - s * 0.04),
            width: s * 0.2,
            height: s * 0.18),
        Radius.circular(s * 0.07),
      ),
      Paint()..color = const Color(0xFF7CC4E8),
    );
    canvas.drawCircle(Offset(muzzleX + s * 0.06, headC.dy - s * 0.04),
        s * 0.055, Paint()..color = const Color(0xFF2E6E96));

    _drawEyes(canvas, s, headC);
  }
}

/// 🌵 仙人掌：细黄穿透弹，同行所有僵尸依次掉血（每只 0.5 × 等级加成）
class Cactus extends Plant {
  Cactus({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.cactus, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 柱状身体（比豌豆细长，暗示"刺"）
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(0, s * 0.05),
            width: s * 0.28,
            height: s * 0.5),
        Radius.circular(s * 0.12),
      ),
      Paint()..color = const Color(0xFF7FBF6A),
    );
    // 两只手臂
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(-s * 0.19, -s * 0.02),
            width: s * 0.16,
            height: s * 0.1),
        Radius.circular(s * 0.05),
      ),
      Paint()..color = const Color(0xFF7FBF6A),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(s * 0.19, -s * 0.06),
            width: s * 0.16,
            height: s * 0.1),
        Radius.circular(s * 0.05),
      ),
      Paint()..color = const Color(0xFF6DAB58),
    );
    // 尖刺（黄色，与穿透弹同色系）
    final spike = Paint()
      ..color = const Color(0xFFFFE082)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final dy in [-0.12, 0.0, 0.12]) {
      canvas.drawLine(headC.translate(-s * 0.15, s * dy),
          headC.translate(-s * 0.24, s * dy), spike);
      canvas.drawLine(headC.translate(s * 0.15, s * dy),
          headC.translate(s * 0.24, s * dy), spike);
    }
    _drawEyes(canvas, s, headC.translate(0, -s * 0.1));
  }
}

/// 🍄 毒蘑菇：子弹带毒，命中后每秒 0.5 血、持续 3 秒
class Mushroom extends Plant {
  Mushroom({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.mushroom, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 菌柄
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(0, s * 0.16),
            width: s * 0.2,
            height: s * 0.26),
        Radius.circular(s * 0.06),
      ),
      Paint()..color = const Color(0xFFF3EBDD),
    );
    // 菌盖：紫红半球
    canvas.drawArc(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.06),
          width: s * 0.56,
          height: s * 0.46),
      math.pi,
      math.pi,
      true,
      Paint()..color = const Color(0xFFB158A8),
    );
    // 毒斑
    final spot = Paint()..color = const Color(0xFFE9C7E4);
    canvas.drawCircle(headC.translate(-s * 0.12, -s * 0.02), s * 0.05, spot);
    canvas.drawCircle(headC.translate(s * 0.06, -s * 0.08), s * 0.04, spot);
    canvas.drawCircle(headC.translate(s * 0.16, s * 0.02), s * 0.03, spot);
    _drawEyes(canvas, s, headC.translate(0, s * 0.02), scale: 0.95);
  }
}

/// ⚡ 闪电芦苇：不发子弹，答对时电击全场随机 3 只（升级 +1 只，上限 5）
class LightningReed extends Plant {
  LightningReed({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.lightning, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 芦苇秆
    final stem = Paint()
      ..color = const Color(0xFF6FA8C7)
      ..strokeWidth = s * 0.07
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        headC.translate(0, s * 0.3), headC.translate(0, -s * 0.2), stem);
    // 叶片
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(-s * 0.14, s * 0.1),
          width: s * 0.26,
          height: s * 0.1),
      Paint()..color = const Color(0xFF7FBF6A),
    );
    // 顶端的电球（答对时会闪）
    final glow = 0.18 + (_kick * 0.12);
    canvas.drawCircle(
        headC, s * glow, Paint()..color = const Color(0xFFFFF176));
    canvas.drawPath(
      _boltPath(headC, s * 0.24),
      Paint()..color = const Color(0xFFFFC107),
    );
    _drawEyes(canvas, s, headC.translate(0, -s * 0.01), scale: 0.9);
  }

  /// 折线闪电（黄色）
  Path _boltPath(Offset c, double r) {
    final path = Path()
      ..moveTo(c.dx - r * 0.3, c.dy - r)
      ..lineTo(c.dx + r * 0.18, c.dy - r * 0.15)
      ..lineTo(c.dx - r * 0.1, c.dy - r * 0.1)
      ..lineTo(c.dx + r * 0.3, c.dy + r)
      ..lineTo(c.dx - r * 0.2, c.dy + r * 0.1)
      ..lineTo(c.dx + r * 0.08, c.dy + r * 0.05)
      ..close();
    return path;
  }
}

/// 🥜 高坚果：比普通植物更高更宽，耐久 15 秒（普通植物的 3 倍），
/// 剩余耐久按裂纹显示。
class TallWallnut extends Plant {
  TallWallnut({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.wallnut, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 坚果壳：比普通头大一圈的椭圆
    final shell = Rect.fromCenter(
        center: headC.translate(0, s * 0.02),
        width: s * 0.62,
        height: s * 0.78);
    canvas.drawOval(shell, Paint()..color = const Color(0xFFD9A05B));
    canvas.drawOval(
      shell,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..color = const Color(0xFF9E6B2F),
    );
    // 顶部小尖
    canvas.drawCircle(headC.translate(0, -s * 0.44), s * 0.05,
        Paint()..color = const Color(0xFF9E6B2F));
    _drawEyes(canvas, s, headC.translate(0, -s * 0.08), scale: 1.1);

    // 裂纹：耐久越低裂得越多（1 道 → 3 道）
    final dmg = 1 - chewRatio;
    if (dmg > 0.25) {
      final crack = Paint()
        ..color = const Color(0xFF6B4515)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawLine(headC.translate(-s * 0.18, -s * 0.2),
          headC.translate(-s * 0.06, s * 0.02), crack);
      canvas.drawLine(headC.translate(-s * 0.06, s * 0.02),
          headC.translate(-s * 0.14, s * 0.2), crack);
    }
    if (dmg > 0.5) {
      final crack = Paint()
        ..color = const Color(0xFF6B4515)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawLine(headC.translate(s * 0.1, -s * 0.24),
          headC.translate(s * 0.2, -s * 0.02), crack);
      canvas.drawLine(headC.translate(s * 0.2, -s * 0.02),
          headC.translate(s * 0.12, s * 0.18), crack);
    }
    if (dmg > 0.75) {
      final crack = Paint()
        ..color = const Color(0xFF6B4515)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawLine(headC.translate(-s * 0.02, s * 0.14),
          headC.translate(s * 0.06, s * 0.34), crack);
    }
  }
}

/// ===================================================================
/// 扩展包 C：4 种新植物（机制各不相同，数值见 PlantInfo）
/// ===================================================================

/// 🌽 玉米投手：不发射子弹；答对时向同行最近的僵尸投黄油，定身一小段。
/// 定身逻辑在主控里结算（见 battle_game 的 _applyCornButter），这里只画外观。
class CornPitcher extends Plant {
  CornPitcher({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.corn, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 玉米棒：黄色椭圆 + 排列的玉米粒
    final cob = Rect.fromCenter(
        center: headC.translate(0, s * 0.02), width: s * 0.34, height: s * 0.6);
    canvas.drawOval(cob, Paint()..color = const Color(0xFFFFD24A));
    canvas.drawOval(
      cob,
      Paint()
        ..color = const Color(0xFFD9A21B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    final kernel = Paint()..color = const Color(0xFFFFE98A);
    for (final dy in [-0.16, 0.0, 0.16]) {
      canvas.drawCircle(headC.translate(-s * 0.08, s * dy), s * 0.045, kernel);
      canvas.drawCircle(headC.translate(s * 0.08, s * dy), s * 0.045, kernel);
    }
    // 绿色苞叶（两片）
    final leaf = Paint()..color = const Color(0xFF68C96A);
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(-s * 0.12, s * 0.24),
          width: s * 0.22,
          height: s * 0.34),
      leaf,
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(s * 0.12, s * 0.24),
          width: s * 0.22,
          height: s * 0.34),
      Paint()..color = const Color(0xFF58B458),
    );
    _drawEyes(canvas, s, headC.translate(0, -s * 0.16), scale: 0.85);
  }
}

/// 🌶️ 火爆辣椒：不发射子弹；每答对 3 题引爆一次，烧毁整行（见主控结算）。
class Pepper extends Plant {
  Pepper({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.pepper, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 辣椒身体：弯月形红色
    final body = Path();
    body.moveTo(headC.dx - s * 0.1, headC.dy - s * 0.26);
    body.quadraticBezierTo(
      headC.dx + s * 0.26,
      headC.dy - s * 0.1,
      headC.dx + s * 0.05,
      headC.dy + s * 0.34,
    );
    body.quadraticBezierTo(
      headC.dx - s * 0.02,
      headC.dy + s * 0.38,
      headC.dx - s * 0.06,
      headC.dy + s * 0.32,
    );
    body.quadraticBezierTo(
      headC.dx + s * 0.1,
      headC.dy - s * 0.04,
      headC.dx - s * 0.16,
      headC.dy - s * 0.2,
    );
    body.close();
    canvas.drawPath(body, Paint()..color = const Color(0xFFE8443A));
    canvas.drawPath(
      body,
      Paint()
        ..color = const Color(0xFFB22A22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    // 辣椒柄（绿色）
    canvas.drawLine(
      Offset(headC.dx - s * 0.1, headC.dy - s * 0.24),
      Offset(headC.dx - s * 0.18, headC.dy - s * 0.4),
      Paint()
        ..color = const Color(0xFF4E8C2A)
        ..strokeWidth = s * 0.06
        ..strokeCap = StrokeCap.round,
    );
    // 引爆时的红光（glowFx 由主控置位，基类自动衰减）
    if (glowFx > 0) {
      canvas.drawCircle(headC, s * (0.4 + glowFx * 0.3),
          Paint()..color = const Color(0xFFFF6B4A).withOpacity(glowFx * 0.6));
    }
    // 怒气脸
    _drawEyes(canvas, s, headC.translate(0, -s * 0.04), scale: 0.85);
  }
}

/// 🍇 葡萄弹：不发射直射弹；答对时主控向随机行「空投」葡萄并溅射。
class GrapeCannon extends Plant {
  GrapeCannon({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.grape, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 一串葡萄：6 颗紫粒堆成三角形
    final grape = Paint()..color = const Color(0xFF9C6BD4);
    final rim = Paint()
      ..color = const Color(0xFF6E48A0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    const pts = [
      (0.0, -0.14),
      (-0.12, -0.02),
      (0.12, -0.02),
      (-0.06, 0.12),
      (0.06, 0.12),
      (0.0, 0.26),
    ];
    for (final (dx, dy) in pts) {
      final c = headC.translate(s * dx, s * dy);
      canvas.drawCircle(c, s * 0.12, grape);
      canvas.drawCircle(c, s * 0.12, rim);
      canvas.drawCircle(
        c.translate(-s * 0.04, -s * 0.04),
        s * 0.03,
        Paint()..color = Colors.white.withOpacity(0.55),
      );
    }
    // 顶部小叶
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(s * 0.08, -s * 0.28),
          width: s * 0.2,
          height: s * 0.1),
      Paint()..color = const Color(0xFF68C96A),
    );
    _drawEyes(canvas, s, headC.translate(0, -s * 0.06), scale: 0.8);
  }
}

/// 🍀 三叶草：不发射子弹；答对时吹飞全部飞行僵尸（主控结算）。
class Clover extends Plant {
  Clover({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.clover, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 三片心形叶
    for (int i = 0; i < 3; i++) {
      canvas.save();
      canvas.translate(headC.dx, headC.dy);
      canvas.rotate(
          i * 2 * math.pi / 3 + math.sin(_time * 3) * (0.06 + glowFx * 0.25));
      final leaf = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(s * 0.06, -s * 0.2, 0, -s * 0.3)
        ..quadraticBezierTo(-s * 0.06, -s * 0.2, 0, 0);
      canvas.drawPath(leaf, Paint()..color = const Color(0xFF57C15C));
      canvas.drawPath(
        leaf,
        Paint()
          ..color = const Color(0xFF3E9E45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      canvas.restore();
    }
    // 茎
    canvas.drawLine(
      Offset(headC.dx, headC.dy),
      Offset(headC.dx, headC.dy + s * 0.3),
      Paint()
        ..color = const Color(0xFF3E9E45)
        ..strokeWidth = s * 0.05
        ..strokeCap = StrokeCap.round,
    );
  }
}

// ===================================================================
// 扩展包 E：4 种「新机制型」植物
// ===================================================================

/// 🧄 大蒜：白色蒜球 + 顶端小尖。被啃满 [PlantInfo.garlicMaxChews] 次
/// 才消失，每次啃完都会把僵尸换到相邻行（换行逻辑在主控）。
class Garlic extends Plant {
  Garlic({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.garlic, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 蒜球：一大一小的两个白瓣
    final skin = Paint()..color = const Color(0xFFF7F3E6);
    final line = Paint()
      ..color = const Color(0xFFD8CFB8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.022;
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.04),
          width: s * 0.44,
          height: s * 0.4),
      skin,
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.04),
          width: s * 0.44,
          height: s * 0.4),
      line,
    );
    // 蒜瓣分隔线
    canvas.drawLine(
        headC.translate(0, -s * 0.14), headC.translate(0, s * 0.22), line);
    canvas.drawLine(headC.translate(-s * 0.1, -s * 0.1),
        headC.translate(-s * 0.14, s * 0.2), line);
    canvas.drawLine(headC.translate(s * 0.1, -s * 0.1),
        headC.translate(s * 0.14, s * 0.2), line);
    // 顶端小尖
    canvas.drawCircle(headC.translate(0, -s * 0.2), s * 0.05,
        Paint()..color = const Color(0xFFD9CFAF));
    _drawEyes(canvas, s, headC, scale: 0.9);
  }
}

/// 🍌 香蕉回旋镖：一串弯香蕉。答对时主控发射回旋镖（去程 + 回程）。
class BananaBoomerang extends Plant {
  BananaBoomerang({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.boomerang, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 三根香蕉拼成一串
    for (final dy in [-0.05, 0.0, 0.05]) {
      final banana = Path()
        ..moveTo(headC.dx - s * 0.16, headC.dy + s * dy)
        ..quadraticBezierTo(headC.dx, headC.dy + s * (dy + 0.2),
            headC.dx + s * 0.18, headC.dy + s * (dy - 0.02))
        ..quadraticBezierTo(headC.dx, headC.dy + s * (dy + 0.1),
            headC.dx - s * 0.16, headC.dy + s * dy);
      canvas.drawPath(banana, Paint()..color = const Color(0xFFFFD24A));
      canvas.drawPath(
        banana,
        Paint()
          ..color = const Color(0xFFD8A412)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.02,
      );
    }
    // 蕉柄
    canvas.drawRect(
      Rect.fromCenter(
          center: headC.translate(-s * 0.18, -s * 0.02),
          width: s * 0.07,
          height: s * 0.1),
      Paint()..color = const Color(0xFF8B9A4B),
    );
    _drawEyes(canvas, s, headC.translate(s * 0.02, -s * 0.1), scale: 0.85);
  }
}

/// 🎯 导向蓟：紫红色蓟花 + 瞄准十字。答对发必中追踪弹。
class Thistle extends Plant {
  Thistle({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.thistle, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 花托（绿色小杯）
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.12),
          width: s * 0.26,
          height: s * 0.2),
      Paint()..color = const Color(0xFF5D9E52),
    );
    // 蓟花：一圈放射状紫色绒毛
    final petal = Paint()..color = const Color(0xFFB667C9);
    for (int i = 0; i < 10; i++) {
      final a = i * math.pi / 5 + math.sin(_time * 2) * 0.05;
      canvas.drawLine(
        headC.translate(0, s * 0.04),
        headC.translate(
            math.cos(a) * s * 0.2, s * 0.04 + math.sin(a) * s * 0.2),
        petal
          ..strokeWidth = s * 0.05
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(headC.translate(0, s * 0.02), s * 0.13,
        Paint()..color = const Color(0xFFD08BE0));
    // 瞄准十字（发弹瞬间更亮）
    final cross = Paint()
      ..color = Colors.white.withOpacity(0.5 + _kick * 0.5)
      ..strokeWidth = s * 0.022;
    canvas.drawLine(headC.translate(-s * 0.09, s * 0.02),
        headC.translate(s * 0.09, s * 0.02), cross);
    canvas.drawLine(headC.translate(0, s * 0.02 - s * 0.09),
        headC.translate(0, s * 0.02 + s * 0.09), cross);
  }
}

/// 🍄‍🟫 孢子蘑菇：棕色蘑菇。被啃死时向 3×3 格释放孢子（主控结算）。
class SporeMushroom extends Plant {
  SporeMushroom({
    required super.row,
    required super.col,
    required super.cellCenter,
    required super.cellSize,
    int level = 1,
  }) : super(kind: PlantKind.spore, level: level);

  @override
  void drawBody(Canvas canvas, double s, Offset headC) {
    // 菌伞：棕色半圆 + 浅色斑点
    final cap = Path()
      ..moveTo(headC.dx - s * 0.24, headC.dy + s * 0.04)
      ..quadraticBezierTo(headC.dx, headC.dy - s * 0.34, headC.dx + s * 0.24,
          headC.dy + s * 0.04)
      ..close();
    canvas.drawPath(cap, Paint()..color = const Color(0xFF8D6E4F));
    for (final dx in [-0.1, 0.02, 0.13]) {
      canvas.drawCircle(
        headC.translate(s * dx, s * (-0.14 + dx.abs() * 0.3)),
        s * 0.045,
        Paint()..color = const Color(0xFFD9C1A0),
      );
    }
    // 菌柄
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(0, s * 0.16),
            width: s * 0.16,
            height: s * 0.24),
        Radius.circular(s * 0.06),
      ),
      Paint()..color = const Color(0xFFEFE3CE),
    );
    // 眯眯眼（它不攻击，长得老实）
    canvas.drawLine(
        headC.translate(-s * 0.05, s * 0.1),
        headC.translate(-s * 0.01, s * 0.1),
        Paint()
          ..color = const Color(0xFF4A3B2C)
          ..strokeWidth = s * 0.02);
    canvas.drawLine(
        headC.translate(s * 0.01, s * 0.1),
        headC.translate(s * 0.05, s * 0.1),
        Paint()
          ..color = const Color(0xFF4A3B2C)
          ..strokeWidth = s * 0.02);
  }
}

/// 公共小眼睛
void _drawEyes(Canvas canvas, double s, Offset headC, {double scale = 1}) {
  canvas.drawCircle(headC.translate(-s * 0.02 * scale, -s * 0.06 * scale),
      s * 0.055 * scale, Paint()..color = Colors.white);
  canvas.drawCircle(headC.translate(0, -s * 0.06 * scale), s * 0.028 * scale,
      Paint()..color = const Color(0xFF2F3B2A));
}
