import 'audio_assets.dart';
import 'audio_manager.dart';

/// ===================================================================
/// 阶段 4A / 阶段 6：语义化音效入口（需求指定文件 lib/audio/sound.dart）
/// ===================================================================
///
/// 真正的播放逻辑全部在 [AudioManager]（阶段 6 起唯一出口），
/// 本类只做「玩法事件 → 音频资源」的映射，游戏逻辑一律调这里，
/// 不直接碰音频文件名。
///
/// 静音规则：静音时 BGM 与音效都不响（震动不受影响，两者独立开关），
/// 静音状态与音量值持久化在存档里（SaveStore.muted / bgmVolume / sfxVolume）。
class Sound {
  Sound._();

  static AudioManager get _audio => AudioManager.instance;

  static bool get muted => _audio.muted;
  static set muted(bool v) => _audio.setMuted(v);

  // —— 玩法音效（同一帧的叠加次数由 AudioManager 内部限流）——

  /// 答对：上行三音清脆
  static void correct() => _audio.playSfx(AudioAssets.sfxCorrect);

  /// 答错：柔和低音，不刺耳
  static void wrong() => _audio.playSfx(AudioAssets.sfxWrong);

  /// 植物发射：同帧多株只响一次，避免爆音
  static void shot() => _audio.playSfx(AudioAssets.sfxShoot, maxStack: 1);

  /// 子弹命中：允许同帧叠 2 次（多株同时命中时有层次）
  static void hit() => _audio.playSfx(AudioAssets.sfxHit, maxStack: 2);

  /// 僵尸死亡：同帧最多叠 2 次
  static void zombieDie() =>
      _audio.playSfx(AudioAssets.sfxZombieDie, maxStack: 2);

  /// 过关
  static void victory() => _audio.playSfx(AudioAssets.sfxLevelWin);

  /// 失败（独立素材，比「答错」更完整地下行三音）
  static void fail() => _audio.playSfx(AudioAssets.sfxLevelFail);

  /// 连击奖励
  static void comboReward() => _audio.playSfx(AudioAssets.sfxCombo);

  /// BOSS 警告
  static void bossWarning() => _audio.playSfx(AudioAssets.sfxBossWarning);

  /// 通用轻点：暂无独立素材，只出震动（由 Feedback 一起发）。
  static void tap() {}

  // —— 背景音乐 ——

  /// 普通关 BGM
  static void bgmMain() => _audio.playBgm(AudioAssets.bgmMain);

  /// BOSS 关 BGM
  static void bgmBoss() => _audio.playBgm(AudioAssets.bgmBoss);
}
