import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../game/plant.dart';
import 'level.dart'; // v0.16.0：关卡上限跟随 LevelCatalog.totalLevels（Dart 允许循环导入）
import 'save.dart';

/// ===================================================================
/// 阶段 2：金币经济 + 本地存档
/// ===================================================================
///
/// 阶段 4B 起：落盘统一走 [SaveStore.instance]（单一 prefs 键），
/// 本类保留金币 / 布局 / 关卡的内存 API，只负责「把状态镜像进 SaveStore」。
class EconomyStore {
  EconomyStore({this.autoSave = true});

  /// 测试 / 单机临时局：只改内存，不碰磁盘
  EconomyStore.inMemory() : autoSave = false;

  /// 新档开局送 20 金币：刚好够买第一株豌豆射手，孩子立刻能体验商店
  static const int startingCoins = SaveStore.startingCoins;

  final ValueNotifier<int> coins = ValueNotifier<int>(startingCoins);

  /// 阶段 3：当前关卡（杀掉 APP 重开回到这一关）与最高通关记录
  int currentLevel = 1;
  int maxLevelReached = 1;

  // —— 阶段 4A：设置（持久化） ——
  /// 静音：true = 所有音效不播（震动不受影响）
  bool muted = false;

  /// 震动开关：true = 开（默认）
  bool hapticsOn = true;

  // —— 阶段 6：音频音量（0~1，1 = 100%）——
  double bgmVolume = 0.32;
  double sfxVolume = 0.85;

  void setBgmVolume(double v) {
    bgmVolume = v.clamp(0.0, 1.0);
    _persist();
  }

  void setSfxVolume(double v) {
    sfxVolume = v.clamp(0.0, 1.0);
    _persist();
  }

  void setMuted(bool v) {
    muted = v;
    _persist();
  }

  void setHaptics(bool v) {
    hapticsOn = v;
    _persist();
  }

  /// 当前植物布局（战场每次种植 / 升级后回写）
  final List<PlantSave> layout = <PlantSave>[];

  /// 是否已从磁盘读过（load 之前 layout / coins 不代表真实存档）
  bool _loaded = false;
  bool get isLoaded => _loaded;

  /// false = 内存模式（测试），不落盘
  final bool autoSave;

  /// 从统一存档 [SaveStore] 读取；没有存档时保持初始值（新档）。
  Future<void> load() async {
    // 内存模式（测试 / 临时局）：不碰统一存档
    if (!autoSave) {
      _loaded = true;
      return;
    }
    await SaveStore.instance.load();
    // 阶段 4B：统一存档是唯一数据源，这里只做内存镜像
    coins.value = SaveStore.instance.coins;
    currentLevel = SaveStore.instance.currentLevel;
    maxLevelReached = SaveStore.instance.maxLevelReached;
    muted = SaveStore.instance.muted;
    hapticsOn = SaveStore.instance.hapticsOn;
    bgmVolume = SaveStore.instance.bgmVolume;
    sfxVolume = SaveStore.instance.sfxVolume;
    layout
      ..clear()
      ..addAll(SaveStore.instance.plants);
    _loaded = true;
  }

  bool canAfford(int amount) => coins.value >= amount;

  void addCoins(int amount) {
    if (amount <= 0) return;
    coins.value += amount;
    _persist();
  }

  /// 花钱：余额不足返回 false（调用方先 [canAfford] 拦截，双保险）
  bool spend(int amount) {
    if (amount <= 0) return true;
    if (coins.value < amount) return false;
    coins.value -= amount;
    _persist();
    return true;
  }

  /// 扩展包 A：按格子删除一株植物（被啃光 / 玩家主动移除）
  void removePlant(int row, int col) {
    layout.removeWhere((p) => p.row == row && p.col == col);
    _persist();
  }

  /// 战场的随机源（电击随机选目标时复用，避免每帧新建 Random）
  final math.Random random = math.Random();

  /// 战场把最新布局回写进来（种植 / 升级 / 重开时调用）
  void syncLayout(Iterable<PlantSave> plants) {
    layout
      ..clear()
      ..addAll(plants);
    _persist();
  }

  /// 阶段 3：推进关卡进度（过关进入下一关 / 失败原地重试时调用）。
  /// 顺带刷新最高纪录。
  void setCurrentLevel(int level) {
    // v0.16.0：原来硬编码 clamp(1, 12)，关卡扩到 20 后 13 关以上永远存不进去
    currentLevel = level.clamp(1, LevelCatalog.totalLevels);
    if (currentLevel > maxLevelReached) maxLevelReached = currentLevel;
    _persist();
  }

  /// 需求：新的一关清零植物和金币。
  /// 过关进入下一关时调用：场上植物清空、金币不结转（归零），
  /// 然后发一笔固定的开局金（见 [levelStartCoins]），让孩子能重建防线。
  static const int levelStartCoins = 100;

  void prepareNewLevel() {
    layout.clear();
    coins.value = levelStartCoins;
    _persist();
  }

  /// 清档（家长设置的「重置进度」用）：统一存档一并归零
  Future<void> reset() async {
    await SaveStore.instance.reset();
    coins.value = startingCoins;
    layout.clear();
    // 阶段 3：清档同时回到第 1 关
    currentLevel = 1;
    maxLevelReached = 1;
    muted = false;
    hapticsOn = true;
    bgmVolume = 0.32;
    sfxVolume = 0.85;
  }

  /// 把内存状态镜像进统一存档并防抖落盘（阶段 4B：唯一落盘点）
  void _persist() {
    final s = SaveStore.instance;
    s.coins = coins.value;
    s.currentLevel = currentLevel;
    s.maxLevelReached = maxLevelReached;
    s.muted = muted;
    s.hapticsOn = hapticsOn;
    s.bgmVolume = bgmVolume;
    s.sfxVolume = sfxVolume;
    s.plants = List.of(layout);
    if (autoSave) s.scheduleSave();
  }

  /// 退出前强制落盘（清掉防抖尾巴，不留 pending Timer）
  Future<void> dispose() async {
    _persist();
    if (autoSave) await SaveStore.instance.saveNow();
    coins.dispose();
  }
}

/// 一株已种植物的存档快照（种类 + 格子 + 等级）
class PlantSave {
  const PlantSave({
    required this.kind,
    required this.row,
    required this.col,
    required this.level,
  });

  factory PlantSave.fromJson(Map<String, dynamic> json) => PlantSave(
        kind: PlantKind.values.firstWhere(
          (k) => k.name == json['kind'],
          orElse: () => PlantKind.pea,
        ),
        row: (json['row'] as num?)?.toInt() ?? 0,
        col: (json['col'] as num?)?.toInt() ?? 0,
        level: ((json['level'] as num?)?.toInt() ?? 1)
            .clamp(1, PlantInfo.maxLevel),
      );

  final PlantKind kind;
  final int row;
  final int col;
  final int level;

  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'row': row, 'col': col, 'level': level};
}
