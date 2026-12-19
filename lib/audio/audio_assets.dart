/// ===================================================================
/// 阶段 6：音频资源清单（唯一硬编码路径的地方）
/// ===================================================================
///
/// 版权说明：当前素材由脚本合成，仅用于个人原型测试。
/// 后续替换为可商用素材时，只需替换 assets/audio/ 下的同名文件，
/// 或在这里改名——游戏逻辑与播放代码一行都不用动。
///
/// 资源缺失不会崩溃：AudioManager 启动时会逐个探测并写入 debug 日志，
/// 缺失的音效/音乐静默跳过（见 [AudioManager._probeAssets]）。
class AudioAssets {
  AudioAssets._();

  /// audioplayers 的 AssetSource 根目录（pubspec 里声明的是 assets/audio/）
  static const String dir = 'audio/';

  // —— 背景音乐 ——
  static const String bgmMain = 'bgm_main.mp3';
  static const String bgmBoss = 'bgm_boss.mp3';

  // —— 音效 ——
  static const String sfxCorrect = 'sfx_correct.mp3';
  static const String sfxWrong = 'sfx_wrong.mp3';
  static const String sfxShoot = 'sfx_shoot.mp3';
  static const String sfxZombieDie = 'sfx_zombie_die.mp3';
  static const String sfxLevelWin = 'sfx_level_win.mp3';
  static const String sfxLevelFail = 'sfx_level_fail.mp3';
  static const String sfxCombo = 'sfx_combo.mp3';
  static const String sfxBossWarning = 'sfx_boss_warning.mp3';

  /// 子弹命中（阶段 2 起就有，需求清单外保留）
  static const String sfxHit = 'sfx_hit.mp3';

  /// 启动时预加载的音效
  static const List<String> allSfx = [
    sfxCorrect,
    sfxWrong,
    sfxShoot,
    sfxZombieDie,
    sfxLevelWin,
    sfxLevelFail,
    sfxCombo,
    sfxBossWarning,
    sfxHit,
  ];

  static const List<String> allBgm = [bgmMain, bgmBoss];

  /// 完整资源路径（日志/排查用）
  static String pathOf(String file) => 'assets/$dir$file';
}
