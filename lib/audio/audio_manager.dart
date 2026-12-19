import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'audio_assets.dart';

/// ===================================================================
/// 阶段 6：音频总控（所有播放调用的唯一出口）
/// ===================================================================
///
/// 设计约束（对应验收项）：
///   · BGM 单播放器、循环，切曲 250ms 淡出→淡入，不硬切出爆音；
///   · 音效走 4 个播放器轮转池 + 启动预加载，不每次重新解码；
///   · 同名音效 120ms 内最多 3 次、同帧按事件类型限次（射击 1、死亡 2）；
///   · 静音 = 停 BGM + 跳过音效，但保留「想播放哪首曲」的意图；
///   · 切后台暂停、回前台恢复；暂停菜单 duck 到 30%；
///   · 任何平台异常只打日志，绝不影响玩法（测试环境整体禁用）。
///
/// 音量/静音的「持久化」不在这里做：AudioManager 只负责实时生效，
/// 存档读写由 SaveStore / EconomyStore 负责，避免音频层反向依赖数据层。
class AudioManager {
  AudioManager._();

  static final AudioManager instance = AudioManager._();

  // —— 可调参数（都带 rationale，不散落 magic number）——
  /// 默认 BGM 音量：压得很低，避免盖住答题提示音
  static const double defaultBgmVolume = 0.32;

  /// 默认音效音量：略高一点，孩子反馈要「有回应」
  static const double defaultSfxVolume = 0.85;

  /// 暂停菜单 / 弹窗时 BGM 压到 30%
  static const double duckRatio = 0.3;

  /// 切曲淡入淡出总时长（需求 200~300ms）
  static const int fadeMs = 250;
  static const int _fadeSteps = 10;

  /// 音效池大小：4 个足够让「连发 + 死亡 + 答对」同时响而不互相打断
  static const int sfxPoolSize = 4;

  /// 同名音效节流窗口：120ms 内最多 3 次（约 2 帧），防止连发爆音
  static const int sfxWindowMs = 120;
  static const int sfxWindowMax = 3;

  // —— 运行状态 ——
  double _bgmVolume = defaultBgmVolume;
  double _sfxVolume = defaultSfxVolume;
  bool _muted = false;
  bool _ducked = false;
  bool _backgrounded = false;
  double _fade = 1.0;

  String? _intentTrack; // 想放的曲（静音/后台时也保留）
  String? _currentTrack; // 播放器里实际装着的曲

  Timer? _fadeTimer;
  int _fadeToken = 0;

  final List<AudioPlayer> _pool = [];
  int _cursor = 0;
  bool _inited = false;
  bool _initRunning = false;

  /// 探测不到的资源（缺失即静默跳过，debug 日志里有完整路径）
  final Set<String> _missing = <String>{};
  Set<String> get missingAssets => Set.unmodifiable(_missing);

  /// 单元测试 / 纯逻辑环境：没有音频插件，整体禁用
  static final bool _disabled = _detectTestEnv();

  static bool _detectTestEnv() {
    if (kIsWeb) return false;
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  bool get muted => _muted;
  double get bgmVolume => _bgmVolume;
  double get sfxVolume => _sfxVolume;
  String? get currentTrack => _currentTrack;

  // =================================================================
  // 初始化 / 预加载
  // =================================================================

  Future<void> _ensureInit() async {
    if (_inited || _initRunning || _disabled) return;
    _initRunning = true;
    try {
      await _probeAssets();
      await _preloadSfx();
      for (int i = 0; i < sfxPoolSize; i++) {
        final p = AudioPlayer();
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setVolume(_sfxVolume);
        _pool.add(p);
      }
      _inited = true;
    } catch (e) {
      debugPrint('[Audio] 初始化失败，降级为静音：$e');
      _pool.clear();
    } finally {
      _initRunning = false;
    }
  }

  /// 逐个探测资源是否存在：缺失只记日志，不抛给上层
  Future<void> _probeAssets() async {
    for (final f in [...AudioAssets.allBgm, ...AudioAssets.allSfx]) {
      try {
        // 交给 audioplayers 的缓存层真正读一次资产（顺带完成预加载）
        await AudioCache.instance.load('${AudioAssets.dir}$f');
      } catch (e) {
        _missing.add(f);
        debugPrint('[Audio] 缺少资源 ${AudioAssets.pathOf(f)}（已静默跳过）：$e');
      }
    }
  }

  /// 预加载：把音效字节先读进缓存，首次播放不再走磁盘解码
  Future<void> _preloadSfx() async {
    for (final f in AudioAssets.allSfx) {
      if (_missing.contains(f)) continue;
      try {
        await AudioCache.instance.load('${AudioAssets.dir}$f');
      } catch (e) {
        _missing.add(f);
        debugPrint('[Audio] 预加载失败 ${AudioAssets.pathOf(f)}：$e');
      }
    }
  }

  static bool _available(String file) =>
      !AudioManager.instance._missing.contains(file);

  // =================================================================
  // 设置（实时生效，由 UI 持久化）
  // =================================================================

  void setMuted(bool v) {
    if (_muted == v) return;
    _muted = v;
    if (v) {
      _pauseBgmNow();
    } else {
      _restoreBgm();
    }
  }

  /// 背景音乐音量 0~1（0 = 静音但不算「静音开关」）
  void setBgmVolume(double v) {
    _bgmVolume = v.clamp(0.0, 1.0);
    _applyBgmVolume();
  }

  /// 音效音量 0~1
  void setSfxVolume(double v) {
    _sfxVolume = v.clamp(0.0, 1.0);
    for (final p in _pool) {
      p.setVolume(_sfxVolume).catchError((Object _) {});
    }
  }

  /// 一次性套用存档里的设置（启动时调用）
  void applySettings({
    required bool muted,
    required double bgmVolume,
    required double sfxVolume,
  }) {
    _bgmVolume = bgmVolume.clamp(0.0, 1.0);
    _sfxVolume = sfxVolume.clamp(0.0, 1.0);
    _muted = muted;
    for (final p in _pool) {
      p.setVolume(_sfxVolume).catchError((Object _) {});
    }
    _applyBgmVolume();
    if (muted) _pauseBgmNow();
  }

  // =================================================================
  // 背景音乐
  // =================================================================

  /// 切到指定曲目（同一首重复调用无副作用）
  Future<void> playBgm(String track) async {
    _intentTrack = track;
    if (_disabled || _muted || _backgrounded) return;
    await _ensureInit();
    if (_currentTrack == track) {
      if (_bgmPlayer?.state == PlayerState.playing) return; // 已在放，别打断
      // 同一首只是被暂停（结算页/切后台）：续播，别从头再来
      await _resumeOrPlay(track);
      return;
    }
    await _crossFadeTo(track);
  }

  /// 暂停（切后台 / 结算页）：直接停，不走淡出——切后台要立刻静
  void pauseBgm() {
    _pauseBgmNow();
  }

  /// 恢复（回前台 / 关结算页）
  void resumeBgm() => _restoreBgm();

  /// 暂停菜单：BGM 压到 30%，不是停
  void setDucked(bool v) {
    if (_ducked == v) return;
    _ducked = v;
    _applyBgmVolume();
  }

  /// 切后台：暂停；回前台：恢复
  void setBackgrounded(bool v) {
    if (_backgrounded == v) return;
    _backgrounded = v;
    if (v) {
      _pauseBgmNow();
    } else {
      _restoreBgm();
    }
  }

  void _pauseBgmNow() {
    _fadeToken++; // 打断进行中的淡入淡出，避免恢复后又被拉低
    _fadeTimer?.cancel();
    _fadeTimer = null;
    try {
      _bgmPlayer?.pause().catchError((Object _) {});
    } catch (_) {}
  }

  void _restoreBgm() {
    final track = _intentTrack;
    if (track == null || _muted || _backgrounded || _disabled) return;
    unawaited(_resumeOrPlay(track));
  }

  Future<void> _resumeOrPlay(String track) async {
    await _ensureInit();
    await _ensureBgmPlayer();
    final p = _bgmPlayer;
    if (p == null) return;
    try {
      // 先把音量压到 0，避免 resume 的瞬间出现「满音量爆一下」
      _fade = 0;
      _applyBgmVolume();
      if (_currentTrack != track) {
        await _startTrack(track, p);
      } else if (p.state != PlayerState.playing) {
        await p.resume();
      }
      _fadeTo(1.0);
    } catch (e) {
      debugPrint('[Audio] 恢复背景音乐失败：$e');
    }
  }

  AudioPlayer? _bgmPlayer;

  Future<void> _ensureBgmPlayer() async {
    if (_bgmPlayer != null) return;
    try {
      final p = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(0);
      _bgmPlayer = p;
    } catch (e) {
      debugPrint('[Audio] BGM 播放器创建失败：$e');
      _bgmPlayer = null;
    }
  }

  /// 淡出旧曲 → 换源 → 淡入新曲
  Future<void> _crossFadeTo(String track) async {
    if (_muted || _backgrounded) return; // 静音/后台期间只记意图，不真的放
    await _ensureBgmPlayer();
    final p = _bgmPlayer;
    if (p == null) return;
    final token = ++_fadeToken;
    await _fadeTo(0.0);
    if (token != _fadeToken) return; // 淡出期间又被切歌/暂停，放弃本次
    try {
      await _startTrack(track, p);
      _fadeTo(1.0);
    } catch (e) {
      debugPrint('[Audio] 切换背景音乐失败 ${AudioAssets.pathOf(track)}：$e');
      _missing.add(track);
    }
  }

  Future<void> _startTrack(String track, AudioPlayer p) async {
    if (!_available(track)) {
      debugPrint('[Audio] 跳过缺失的 BGM：${AudioAssets.pathOf(track)}');
      return;
    }
    await p.play(AssetSource('${AudioAssets.dir}$track'));
    _currentTrack = track;
  }

  /// 线性淡入淡出（10 步 × 25ms）。
  /// 用 [_fadeWait] 兜住被后续调用打断的等待，否则上一个 await 会永久挂起。
  Future<void> _fadeTo(double target) {
    _fadeTimer?.cancel();
    if (_fadeWait != null && !_fadeWait!.isCompleted) _fadeWait!.complete();
    final token = ++_fadeToken;
    final from = _fade;
    final steps = math.max(1, _fadeSteps);
    var step = 0;
    final completer = Completer<void>();
    _fadeWait = completer;
    _fadeTimer = Timer.periodic(
      Duration(milliseconds: math.max(1, fadeMs ~/ steps)),
      (timer) {
        if (token != _fadeToken) {
          timer.cancel();
          if (!completer.isCompleted) completer.complete();
          return;
        }
        step++;
        _fade = from + (target - from) * (step / steps);
        _applyBgmVolume();
        if (step >= steps) {
          timer.cancel();
          _fadeTimer = null;
          _fade = target;
          _applyBgmVolume();
          if (!completer.isCompleted) completer.complete();
        }
      },
    );
    return completer.future;
  }

  Completer<void>? _fadeWait;

  void _applyBgmVolume() {
    final p = _bgmPlayer;
    if (p == null) return;
    final v = _bgmVolume * _fade * (_ducked ? duckRatio : 1.0);
    p.setVolume(v.clamp(0.0, 1.0)).catchError((Object _) {});
  }

  // =================================================================
  // 音效
  // =================================================================

  /// 播放音效。[maxStack] = 同一「帧槽」（约 16ms）内最多叠加几次。
  /// [debugNowMs] 仅供测试注入时间轴，真机传 null 用系统时钟。
  void playSfx(String file, {int maxStack = 1, int? debugNowMs}) {
    if (_muted || _sfxVolume <= 0.001) return;
    if (!_available(file)) return;

    final now = debugNowMs ?? DateTime.now().millisecondsSinceEpoch;
    final frame = now ~/ 16;
    // ① 同帧限次：同帧多株植物开火只响一次，多只僵尸死不炸成噪音
    final frameKey = '$file#$frame';
    final frameCount = (_frameCounts[frameKey] ?? 0) + 1;
    if (frameCount > maxStack) return;
    _frameCounts[frameKey] = frameCount;
    if (_frameCounts.length > 64) {
      _frameCounts.removeWhere((k, _) => !k.endsWith('#$frame'));
    }

    // ② 短窗口限次：120ms 内同名最多 3 次
    final recent = _recent[file] ??= <int>[];
    recent.removeWhere((t) => now - t > sfxWindowMs);
    if (recent.length >= sfxWindowMax) return;
    recent.add(now);

    debugAcceptedSfx++; // 通过全部限流（测试用它验证「不爆音」）
    if (_disabled) return; // 测试环境不出声，但限流结果照算
    unawaited(_fire(file));
  }

  /// 通过限流的音效次数（测试观测点）
  @visibleForTesting
  int debugAcceptedSfx = 0;

  /// 清空限流窗口（测试用例之间互不影响）
  @visibleForTesting
  void debugResetThrottle() {
    _frameCounts.clear();
    _recent.clear();
    debugAcceptedSfx = 0;
  }

  final Map<String, int> _frameCounts = <String, int>{};
  final Map<String, List<int>> _recent = <String, List<int>>{};

  Future<void> _fire(String file) async {
    await _ensureInit();
    if (_pool.isEmpty) return;
    final p = _pool[_cursor++ % _pool.length];
    try {
      await p.stop();
      await p.setVolume(_sfxVolume);
      await p.play(AssetSource('${AudioAssets.dir}$file'));
    } catch (e) {
      debugPrint('[Audio] 播放失败 ${AudioAssets.pathOf(file)}：$e');
      _missing.add(file);
    }
  }

  // =================================================================
  // 生命周期
  // =================================================================

  Future<void> dispose() async {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    try {
      for (final p in _pool) {
        await p.dispose();
      }
    } catch (_) {}
    _pool.clear();
    try {
      await _bgmPlayer?.dispose();
    } catch (_) {}
    _bgmPlayer = null;
    _currentTrack = null;
    _inited = false;
    _frameCounts.clear();
    _recent.clear();
  }
}
