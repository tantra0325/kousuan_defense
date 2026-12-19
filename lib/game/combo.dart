/// ===================================================================
/// 阶段 4A：连击系统（需求指定文件 lib/game/combo.dart）
/// ===================================================================
///
/// · 答对连击 +1，答错清零
/// · 连对 [ComboConfig.rewardEvery]（=3）题触发一次连击奖励
/// · 奖励二选一，由 [ComboConfig.rewardMode] 常量控制：
///     aoeDamage  → 对场上所有僵尸造成 1 点伤害
///     doubleFire → 5 秒内所有射手射速翻倍（每次答对每株多射一发）
///   v0.17.9：改为 doubleFire —— 原 aoeDamage 是「全屏掉血」，玩家会误以为
///   是辣椒/其他植物在全屏攻击（辣椒每 3 题引爆，和奖励同节奏），与植物面板
///   写的「攻击本行」冲突。改为双倍火力后，答题不再产生无来源的全屏伤害。
///
/// 连击数本体仍镜像在 BattleState.combo 里供顶栏显示；
/// 本类只负责判定逻辑，UI 不直接读它。
enum ComboRewardMode { aoeDamage, doubleFire }

class ComboConfig {
  ComboConfig._();

  /// ★ 二选一开关：改这一行即可切换奖励模式
  static const ComboRewardMode rewardMode = ComboRewardMode.doubleFire;

  /// 每连对多少题触发一次奖励
  static const int rewardEvery = 3;

  /// doubleFire 模式的持续时间（秒）
  static const double doubleFireSeconds = 5.0;

  /// 顶栏连击高亮：combo 为 rewardEvery 的倍数时
  static bool isHighlight(int combo) => combo > 0 && combo % rewardEvery == 0;
}

class ComboSystem {
  int _combo = 0;

  int get combo => _combo;

  /// 答错清零
  void reset() => _combo = 0;

  /// 答对 +1；返回「本次是否触发连击奖励」
  bool onCorrect() {
    _combo++;
    return ComboConfig.isHighlight(_combo);
  }
}
