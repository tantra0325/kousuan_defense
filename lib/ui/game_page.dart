import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import '../audio/audio_assets.dart';
import '../audio/audio_manager.dart';
import '../audio/haptic.dart';
import '../audio/sound.dart';
import '../data/economy.dart';
import '../data/level.dart'; // 阶段 6：按关卡判断是否 BOSS 关（选 BGM）
import '../data/progress_store.dart';
import '../l10n/strings.dart';
import '../game/battle_game.dart';
import '../data/save.dart'; // 阶段 6：植物解锁读存档
import '../game/plant.dart';
import '../math/question_generator.dart';
import '../math/wrong_book.dart';
import 'choice_pad.dart';
import 'codex_page.dart'; // 优化 2：图鉴页
import 'parent_settings.dart';
import 'practice_overlay.dart';
import 'shop_bar.dart';
import 'theme.dart';
import 'top_bar.dart';

/// ===================================================================
/// UI 模块：游戏主页面
/// ===================================================================
///
/// 横屏布局（从上到下）：
/// ┌───────────────────────────────────────┐
/// │ 顶栏 ❤️❤️❤️ 第1关 🪙  ⚡  🔊 ⏸   （窄） │
/// ├───────────────────────────────────────┤
/// │          战 场（占屏幕大部分）           │
/// │   ┌ 题干浮层（左上角空白处，小字）        │
/// │   └ 草坪 / 植物 / 僵尸                  │
/// ├───────────────────────────────────────┤
/// │   ④ 个选项（横向一排，大按钮）            │
/// ├───────────────────────────────────────┤
/// │ 植物商店（压缩成一条）                   │
/// └───────────────────────────────────────┘
///
/// 所有浮层（暂停 / 结算）都挂在**根级 Stack** 上，
/// 这样它们永远在答题区之上，按钮不会被遮住、也一定可点。
class GamePage extends StatefulWidget {
  const GamePage({super.key, required this.store, this.economy});

  /// 阶段 2：金币与植物布局的持久化由 [EconomyStore] 负责
  final EconomyStore? economy;

  /// 阶段 1 只用到内存存储，阶段 4 换成 shared_preferences 实现
  final ProgressStore store;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// 修复「进新关画面静止」：关卡切换的淡入上浮动画原来用
  /// `key: ValueKey(_game.level)` 包住 GameWidget，key 一变整棵子树
  /// （含 GameWidget）就被销毁重建，Flame 在 dispose 里调 pauseEngine()
  /// 且把 _pausedBecauseBackgrounded 清零 —— 新引擎永远不会 resume，
  /// 表现就是僵尸/子弹全不动。改为自己拿控制器驱动外层动画，
  /// GameWidget 的 Element 身份保持稳定，永不重建。
  late final AnimationController _levelEnter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late final KousuanBattleGame _game =
      KousuanBattleGame(economy: widget.economy);
  bool _showResult = false;

  /// 是否在暂停菜单里
  bool _paused = false;
  bool _muted = false;

  /// 阶段 2：商店里选中的植物（null = 未选，点草坪无效）
  PlantKind? _selectedKind;

  /// 正在查看升级的植物（非 null 时弹出升级小面板）
  Plant? _inspect;

  // —— 阶段 4B：家长设置 / 错题重练 ——
  List<Question>? _practiceQs;

  // —— v0.17.3：关卡调试（试练任意关，不影响进度） ——
  /// 进入试练前抓的进度快照（SaveStore JSON），退出试练时整体回滚
  String? _debugSnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _game.state.addListener(_onStateChanged);
    // 背景音乐：进入游戏先放主循环，读到存档关卡后再按 BOSS/普通切换
    AudioManager.instance.playBgm(AudioAssets.bgmMain);
    // 阶段 2：读档 → 恢复金币和植物布局（杀掉 APP 重开也能接上）
    _restoreSave();
  }

  Future<void> _restoreSave() async {
    final econ = widget.economy;
    if (econ == null) return; // 测试环境可能不注入经济存档
    await econ.load();
    if (!mounted) return;
    // 阶段 3：回到存档记录的关卡（杀掉 APP 重开不丢进度）
    _game.startLevel(econ.currentLevel);
    _game.applySave(econ.layout);
    // 布局恢复后刷新一次金币显示
    _game.refreshCoinsFromEconomy();
    // 阶段 4A：恢复静音 / 震动设置
    setState(() => _muted = econ.muted);
    // 阶段 6：静音 + 两路音量一次性套用到音频层（缺字段的旧档走默认值）
    AudioManager.instance.applySettings(
      muted: econ.muted,
      bgmVolume: econ.bgmVolume,
      sfxVolume: econ.sfxVolume,
    );
    Haptics.enabled = econ.hapticsOn;
  }

  /// 家长设置：重置进度后回到初始状态
  Future<void> _onParentReset() async {
    // econ.reset 内部会调 SaveStore.reset（关卡/金币/错题一并清空）
    await widget.economy?.reset();
    if (!mounted) return;
    setState(() {
      _showResult = false;
      _paused = false;
      _muted = false;
      _selectedKind = null;
      _inspect = null;
    });
    // 阶段 6：重置后音频设置也回默认（静音关、音量回默认值）
    AudioManager.instance.applySettings(
      muted: false,
      bgmVolume: AudioManager.defaultBgmVolume,
      sfxVolume: AudioManager.defaultSfxVolume,
    );
    Haptics.enabled = true;
    _game.startLevel(1);
    _game.refreshCoinsFromEconomy();
    _game.uiPaused = false; // 家长重置：解除 UI 层冻结
    _forceEngineRunning(); // 重置后引擎必须继续跑
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _game.state.removeListener(_onStateChanged);
    _game.state.dispose();
    _levelEnter.dispose();
    // 退出前把防抖里的存档强制落盘
    widget.economy?.dispose();
    AudioManager.instance.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    final over = _game.status != BattleStatus.playing;
    if (over != _showResult) {
      setState(() => _showResult = over);
      if (over) {
        // 结算页盖上来时冻结战场，免得僵尸在弹窗背后继续走
        if (!_game.paused) _game.pauseEngine();
        AudioManager.instance.pauseBgm(); // 结算页：BGM 停，让过关音效站出来
      } else {
        // 修复「进新关画面静止」的配套保险：只要回到战斗态就恢复引擎
        // （重试 / 下一关 / 家长重置都会走到这里）
        _pausedByUs = false;
        _game.resumeEngine();
        _syncBgmForLevel(); // 重试/下一关：按当前关是否 BOSS 选曲
      }
    }
  }

  void _toggleMute() {
    final v = !_muted;
    setState(() => _muted = v);
    Sound.muted = v; // 静音：音效停，震动照常（阶段 4A）
    widget.economy?.setMuted(v); // 持久化
  }

  /// 阶段 4A：暂停菜单里的震动开关（持久化）
  void _toggleHaptics() {
    final v = !Haptics.enabled;
    Haptics.enabled = v;
    widget.economy?.setHaptics(v);
    setState(() {});
  }

  void _pause() {
    if (_paused || _showResult) return;
    setState(() => _paused = true);
    _game.uiPaused = true; // v0.16.1 双保险：引擎冻结之外再锁一层 UI 意图
    if (!_game.paused) _game.pauseEngine();
    // 暂停菜单不停 BGM，只压到 30%（孩子能听出「还在游戏里」）
    AudioManager.instance.setDucked(true);
  }

  void _resume() {
    if (!_paused) return;
    setState(() => _paused = false);
    _game.uiPaused = false; // v0.16.1：只有「继续」能解除 UI 层冻结
    _pausedByUs = false;
    _game.resumeEngine();
    AudioManager.instance.setDucked(false);
    _syncBgmForLevel();
    // 帧末再确认一次（GameWidget 重建期间可能被 Flame 内部暂停）
    WidgetsBinding.instance.addPostFrameCallback((_) => _forceEngineRunning());
  }

  /// 修复 Bug1（画面静止 / 切后台才恢复）：
  /// FlameGame.pauseEngine() 内部会先把「因切后台而暂停」的标记清零
  /// （见 flame_game.dart:288），所以只要我们自己调过一次 pauseEngine，
  /// 回前台时 Flame 就不会自动 resumeEngine —— 引擎永久冻结，
  /// 表现就是僵尸和子弹全都不动。这里自己记账：只有真的把引擎停掉
  /// 才置位 _pausedByUs，回前台按该标记恢复，绝不重复调 pauseEngine。
  bool _pausedByUs = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (!_game.paused) {
          _game.pauseEngine();
          _pausedByUs = true;
        }
        // 切后台：BGM 立刻停（不走淡出，避免后台还在响）
        AudioManager.instance.setBackgrounded(true);
      case AppLifecycleState.inactive:
        // inactive 在来电/下拉通知栏时会短暂触发，不停引擎，只压背景音乐
        AudioManager.instance.setBackgrounded(true);
      case AppLifecycleState.resumed:
        // 从后台回来：主动暂停/结算中的保持暂停，其余一律恢复引擎
        if (_pausedByUs) {
          _pausedByUs = false;
          if (!_showResult && !_paused) _game.resumeEngine();
        }
        // 回前台：先清后台标记，再按「结算页 / 暂停菜单」的口径决定是否恢复
        AudioManager.instance.setBackgrounded(false);
        if (_showResult) {
          AudioManager.instance.pauseBgm();
        } else {
          _syncBgmForLevel();
        }
    }
  }

  void _restart() {
    setState(() => _showResult = false);
    _game.uiPaused = false; // 重开新局：解除 UI 层冻结
    // 需求：重试也算新开一局 —— 清零植物和金币、重发开局金
    _game.restart(freshField: true);
    _levelEnter.forward(from: 0); // 新一关淡入上浮
    _forceEngineRunning();
    _syncBgmForLevel();
  }

  /// v0.17.3：开始试练指定关卡（家长入口「关卡调试」）。
  /// 进度隔离三保险：① 落盘挂起；② 过关不推进关卡；③ 退出时快照回滚。
  void _startDebugLevel(int level) {
    if (SaveStore.instance.debugLevelActive) return; // 已在试练中
    // 快照当前进度（试练结束后回滚）
    _debugSnapshot = jsonEncode(SaveStore.instance.toJson());
    SaveStore.instance.debugLevel = level; // v0.17.8：按所试关还原解锁条件
    SaveStore.instance.debugLevelActive = true;
    setState(() => _showResult = false);
    _game.uiPaused = false;
    _game.startLevel(level, freshStart: true);
    _levelEnter.forward(from: 0);
    _forceEngineRunning();
    _syncBgmForLevel();
  }

  /// v0.17.3：退出试练 —— 快照回滚全部进度（关卡 / 金币 / 植物布局），
  /// 恢复落盘，回到原关卡。
  Future<void> _exitDebugLevel() async {
    if (!SaveStore.instance.debugLevelActive) return;
    SaveStore.instance.debugLevelActive = false; // 先恢复落盘
    SaveStore.instance.debugLevel = 0; // v0.17.8：清掉试练关卡号
    final snap = _debugSnapshot;
    _debugSnapshot = null;
    if (snap != null && snap.isNotEmpty) {
      try {
        SaveStore.instance.applyJson(
            jsonDecode(snap) as Map<String, dynamic>);
      } catch (_) {}
    }
    await SaveStore.instance.save(); // 回滚后的进度立即落盘
    setState(() => _showResult = false);
    _game.uiPaused = false;
    _game.startLevel(SaveStore.instance.currentLevel, freshStart: true);
    _levelEnter.forward(from: 0);
    _forceEngineRunning();
    _syncBgmForLevel();
    setState(() {});
  }

  /// 双保险：只要当前不该暂停，就确保引擎在跑。
  /// 任何未知来源把引擎停住（例如组件重建触发 Flame 的 dispose 暂停），
  /// 下一帧都会被这里拉回来，不会再出现「画面静止只能切后台恢复」。
  void _forceEngineRunning() {
    if (_paused || _showResult) return;
    if (_practiceQs != null && _practiceQs!.isNotEmpty) return;
    _game.uiPaused = false; // v0.16.1：强制恢复时一并解除 UI 层冻结
    if (!_game.paused) return;
    _game.resumeEngine();
  }

  /// 阶段 3：过关后进入下一关（结算页的「下一关」按钮）
  void _goNextLevel() {
    setState(() => _showResult = false);
    _game.uiPaused = false; // 下一关：解除 UI 层冻结
    // 需求：新的一关清零植物和金币（freshStart 内部发开局金）
    _game.startLevel(_game.level + 1, freshStart: true); // 上限见 LevelCatalog，内部会 clamp
    _levelEnter.forward(from: 0); // 新一关淡入上浮
    _forceEngineRunning();
    _syncBgmForLevel();
  }

  /// v0.14.2：失败页「结束游戏」—— 战果已存档，直接退出到系统界面。
  /// 用 pop 而不是重回 GamePage：没有独立首页，pop 即回到桌面/上一页，
  /// 下次打开仍然从当前关卡继续（存档里的 currentLevel 不变）。
  void _quitGame() {
    // v0.17.3：试练模式下先回滚进度再退出（否则试练中的内存状态被丢弃，
    // 但落盘已被挂起所以磁盘上仍是原进度——回滚主要是保持内存一致）
    if (SaveStore.instance.debugLevelActive) {
      SaveStore.instance.debugLevelActive = false;
      SaveStore.instance.debugLevel = 0; // v0.17.8：清掉试练关卡号
      final snap = _debugSnapshot;
      _debugSnapshot = null;
      if (snap != null && snap.isNotEmpty) {
        try {
          SaveStore.instance
              .applyJson(jsonDecode(snap) as Map<String, dynamic>);
        } catch (_) {}
      }
      SaveStore.instance.save();
    }
    AudioManager.instance.pauseBgm();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      SystemNavigator.pop(); // 根页面：直接结束 App
    }
  }

  /// 阶段 6：按当前关卡选 BGM —— BOSS 关放 bgm_boss，其余 bgm_main。
  /// 同一首重复调用在 AudioManager 内部会直接 return，不会重头播。
  void _syncBgmForLevel() {
    if (_paused) AudioManager.instance.setDucked(true);
    final boss = LevelConfig(_game.level).isBoss;
    AudioManager.instance
        .playBgm(boss ? AudioAssets.bgmBoss : AudioAssets.bgmMain);
  }

  /// 阶段 4B：重练完成 —— 弹窗让家长/孩子选「清除错题」或「保留」
  void _onPracticeFinish(Set<String> clearedKeys) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L10n.I.t('🎉 全部练对啦！', '🎉 All correct!')),
        content: Text(L10n.I.t('要把这些错题从错题本里清掉吗？', 'Remove these from your wrong-answer book?')),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop(); // 关弹窗
              setState(() => _practiceQs = null); // 保留：只关重练面板
            },
            child: Text(L10n.I.t('保留', 'Keep')),
          ),
          FilledButton(
            onPressed: () {
              WrongBook.removeKeys(clearedKeys); // 答对了才允许清除
              Navigator.of(ctx).pop();
              setState(() => _practiceQs = null);
            },
            child: Text(L10n.I.t('清出错题本', 'Clear from book')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Android 返回键：先弹暂停菜单，再按一次才退出（儿童误触保护）
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_paused) {
          SystemNavigator.pop();
        } else {
          _pause();
        }
      },
      child: _buildBody(),
    );
  }

  /// 战场本体（Flame 画布 + 天空色垫底，防止圆角外露黑边）。
  /// 阶段 2：包一层手势识别，把「点草坪格子」翻译成种植 / 查看升级。
  Widget _buildField() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: _onFieldTap,
      child: GameWidget<KousuanBattleGame>(
        game: _game,
        backgroundBuilder: (context) => const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFCFF0FF), Color(0xFFEAF8E2)],
            ),
          ),
        ),
      ),
    );
  }

  /// 草坪点击：有植物 → 弹升级面板；没植物且商店有选中 → 种植
  void _onFieldTap(TapUpDetails d) {
    final grid = _game.grid;
    final row = grid.rowAt(d.localPosition.dy);
    final col = grid.colAt(d.localPosition.dx);
    if (row < 0 || col < 0) return;

    final existing = _game.plantAt(row, col);
    if (existing != null) {
      setState(() {
        _inspect = existing;
        _selectedKind = null;
      });
      return;
    }

    final kind = _selectedKind;
    if (kind == null) return;
    final reason = _game.tryPlant(kind, row, col);
    if (reason == PlantFailReason.occupied) return;
    if (reason != PlantFailReason.none) {
      // 冷却中 / 金币不够 / 战斗已结束：温和提示，不打断孩子
      final msg = switch (reason) {
        PlantFailReason.cooling => L10n.I.t('小铲子还在歇会儿，马上就能种啦～', 'The shovel is resting, ready soon～'),
        PlantFailReason.noCoins => L10n.I.t('金币不够啦，先答对几道题吧～', 'Not enough coins — answer a few correct!'),
        _ => L10n.I.t('现在不能种哦', 'Can not plant now'),
      };
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 18)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1200),
        ));
    }
    // 种植成功后取消选中，避免连点误种
    if (reason == PlantFailReason.none) {
      setState(() => _selectedKind = null);
    }
  }

  Widget _buildBody() {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFBDEBFF), Color(0xFFE8F7E0)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              // ── 主布局 ──────────────────────────────────────────
              LayoutBuilder(
                builder: (context, c) {
                  final h = c.maxHeight;
                  // 其余区块尽量压扁，把高度全部让给战场。
                  // 题干不再单独占一条，而是画在草坪左上角的格子里。
                  final topH =
                      (h * 0.095).clamp(46.0, 58.0); // 阶段 5：加高顶栏，题干 ≥48sp
                  final choiceH = (h * 0.175).clamp(64.0, 100.0);
                  final shopH = (h * 0.082).clamp(38.0, 54.0);

                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 1, 8, 0),
                        child: TopBar(
                          game: _game,
                          height: topH,
                          muted: _muted,
                          onToggleMute: _toggleMute,
                          onPause: _pause,
                        ),
                      ),
                      // 战场：吃掉所有剩余高度（约 74%）。
                      // 题干已经搬到顶栏中间的方框里，草坪整块留给战斗。
                      // 阶段 5：关卡切换时战场 260ms 淡入 + 上浮（新关卡不突兀）
                      // 修复 Bug：动画包在 GameWidget 外层，child 不带 key，
                      // 关卡切换不再重建 GameWidget（重建会连带停掉引擎）
                      Expanded(
                        child: AnimatedBuilder(
                          animation: _levelEnter,
                          builder: (context, child) {
                            final t =
                                Curves.easeOut.transform(_levelEnter.value);
                            return Opacity(
                              opacity: 0.35 + 0.65 * t,
                              child: Transform.translate(
                                offset: Offset(0, 22 * (1 - t)),
                                child: child,
                              ),
                            );
                          },
                          child: _buildField(),
                        ),
                      ),
                      ChoicePad(game: _game, height: choiceH),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 2),
                        child: ValueListenableBuilder<BattleState>(
                          valueListenable: _game.state,
                          builder: (context, s, _) => PlantShopBar(
                            height: shopH,
                            coins: s.coins,
                            // 阶段 6：植物解锁随最高通关数（每 3 关 +1 种）
                            maxBeaten: SaveStore.instance.effectiveMaxBeaten, // v0.17.8：按所试关卡还原解锁条件
                            selected: _selectedKind,
                            cooldown: _game.plantCooldownProgress,
                            onSelect: (kind) =>
                                setState(() => _selectedKind = kind),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),

              // ── v0.17.3：试练模式横幅（顶栏下方，提示不影响进度） ──
              if (SaveStore.instance.debugLevelActive && !_showResult)
                Positioned(
                  top: 58,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF3E7A3A).withOpacity(0.92),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.bug_report,
                                size: 16, color: Colors.white),
                            const SizedBox(width: 6),
                            Text(
                              L10n.I.t('试练模式 · 第${_game.level}关 · 不影响进度', 'Practice · Level ${_game.level} · No progress saved'),
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _exitDebugLevel,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white24,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(L10n.I.t('退出试练', 'Exit Practice'),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // ── 暂停菜单：根级浮层，永远盖住答题区且可点击 ─────────
              if (_paused && !_showResult)
                Positioned.fill(
                  child: _PauseOverlay(
                    onResume: _resume,
                    muted: _muted,
                    onToggleMute: _toggleMute,
                    // 阶段 4A：震动开关
                    hapticsOn: Haptics.enabled,
                    onToggleHaptics: _toggleHaptics,
                    // 阶段 4B：长按 3 秒进入家长设置
                    onParentUnlock: () {
                      Navigator.of(context)
                          .push(MaterialPageRoute(
                            builder: (_) => ParentSettingsPage(
                              onReset: _onParentReset,
                              onStartDebugLevel: _startDebugLevel,
                            ),
                          ))
                          .then((_) => setState(() {}));
                    },
                    // 优化 2：图鉴页（游戏暂停状态下打开，回来仍是暂停菜单）
                    onCodex: () {
                      Navigator.of(context)
                          .push(MaterialPageRoute(
                            builder: (_) => CodexPage(
                              maxBeaten: SaveStore.instance.effectiveMaxBeaten, // v0.17.8：按所试关卡还原解锁条件
                            ),
                          ))
                          .then((_) => setState(() {}));
                    },
                  ),
                ),

              // ── 结算页（过关 / 失败共用一套版式） ────────────────
              if (_showResult)
                Positioned.fill(
                  child: _ResultOverlay(
                    status: _game.status,
                    state: _game.state.value,
                    isLastLevel: _game.level >= LevelCatalog.totalLevels, // v0.16.0：20 关封顶
                    onRetry: _restart,
                    onNext: _goNextLevel,
                    onQuit: _quitGame, // v0.14.2：失败页结束游戏
                    // 阶段 4B：本关错题 → 「再练一练」
                    onPractice: () {
                      final qs = WrongBook.questionsOf(_game.levelWrongKeys);
                      if (qs.isEmpty) return;
                      setState(() => _practiceQs = qs);
                    },
                  ),
                ),

              // ── 阶段 4B：错题重练（结算页「再练一练」弹出） ────────
              // 修复：必须排在结算页之后，否则会被过关对话框盖住点不到
              if (_practiceQs != null && _practiceQs!.isNotEmpty)
                Positioned.fill(
                  child: PracticeOverlay(
                    questions: _practiceQs!,
                    onFinish: _onPracticeFinish,
                  ),
                ),

              // ── 阶段 3：BOSS 入场横幅（顶栏下方，3 秒自动消失） ──
              // v0.17.9：原来固定在屏幕最顶部（top: 6），正好压住顶栏中间的
              // 题干「19 - 10 = ?」。下移到顶栏下方；试练模式下再让过绿色横幅。
              ValueListenableBuilder<String?>(
                valueListenable: _game.bossBanner,
                builder: (context, msg, _) {
                  if (msg == null) return const SizedBox.shrink();
                  return Positioned(
                    top: SaveStore.instance.debugLevelActive ? 94 : 62,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (child, anim) =>
                            ScaleTransition(scale: anim, child: child),
                        child: Container(
                          key: const ValueKey('boss_banner'),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF3B2F2F).withOpacity(0.92),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: const Color(0xFFFFC93C), width: 2.5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.25),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Text(
                            msg,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFFFD54F),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),

              // ── 阶段 2：植物升级小面板（点已种的植物弹出） ─────────
              if (_inspect != null && !_showResult)
                Positioned.fill(
                  child: _PlantInspectOverlay(
                    plant: _inspect!,
                    coins: _game.economy.coins.value,
                    onUpgrade: () {
                      final p = _inspect!;
                      final ok = _game.upgradePlantAt(p.row, p.col);
                      setState(() {
                        // v0.16.3：点「升级」后直接关掉面板，不用再点一次「先不升」
                        if (ok) _inspect = null;
                      });
                    },
                    // 需求 4：点植物可以移除，空出放置位置（返还一半金币）
                    onRemove: () {
                      final p = _inspect!;
                      setState(() => _inspect = null);
                      _game.removePlant(p);
                    },
                    onClose: () => setState(() => _inspect = null),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 暂停菜单（覆盖全屏，含答题区；点击「继续」立即恢复）
/// 阶段 4A：增加震动开关；阶段 4B：底部家长入口（长按 3 秒）
class _PauseOverlay extends StatelessWidget {
  const _PauseOverlay({
    required this.onResume,
    required this.muted,
    required this.onToggleMute,
    required this.hapticsOn,
    required this.onToggleHaptics,
    required this.onParentUnlock,
    required this.onCodex, // 优化 2：图鉴入口
  });

  final VoidCallback onResume;
  final bool muted;
  final VoidCallback onToggleMute;
  final bool hapticsOn;
  final VoidCallback onToggleHaptics;
  final VoidCallback onParentUnlock;
  final VoidCallback onCodex;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Container(
        color: Colors.black.withOpacity(0.32),
        alignment: Alignment.center,
        child: SoftPanel(
          radius: 28,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(L10n.I.t('⏸ 休息一下', '⏸ Take a break'),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
              const SizedBox(height: 14),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BigButton(
                    label: L10n.I.t('继续', 'Resume'),
                    fontSize: 24,
                    minSize: 64,
                    onPressed: onResume,
                  ),
                  const SizedBox(width: 12),
                  BigButton(
                    label: muted ? L10n.I.t('打开音效', 'Turn on sound') : L10n.I.t('静音', 'Mute'),
                    fontSize: 22,
                    minSize: 64,
                    color: AppColors.creamDeep,
                    textColor: AppColors.text,
                    onPressed: onToggleMute,
                  ),
                  const SizedBox(width: 12),
                  // 阶段 4A：震动开关（状态持久化）
                  BigButton(
                    label: hapticsOn ? L10n.I.t('关震动', 'Vibration off') : L10n.I.t('开震动', 'Vibration on'),
                    fontSize: 22,
                    minSize: 64,
                    color: AppColors.creamDeep,
                    textColor: AppColors.text,
                    onPressed: onToggleHaptics,
                  ),
                  const SizedBox(width: 12),
                  // 优化 2：植物 / 僵尸图鉴（孩子随时可查，不占主界面）
                  BigButton(
                    label: L10n.I.t('📖 图鉴', '📖 Codex'),
                    fontSize: 22,
                    minSize: 64,
                    color: AppColors.creamDeep,
                    textColor: AppColors.text,
                    onPressed: onCodex,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // 阶段 4B：家长入口 —— 长按 3 秒才能进，防止孩子误触
              ParentGateButton(onUnlocked: onParentUnlock),
            ],
          ),
        ),
      ),
    );
  }
}

/// 结算页（过关 / 失败共用一套版式，只换文案与颜色）
/// 阶段 3：过关显示「下一关」进入下一关；失败显示「再试一次」原地重试
class _ResultOverlay extends StatefulWidget {
  const _ResultOverlay({
    required this.status,
    required this.state,
    required this.isLastLevel,
    required this.onRetry,
    required this.onNext,
    required this.onPractice, // 阶段 4B：再练一练
    required this.onQuit, // v0.14.2：失败页「结束游戏」
  });

  final BattleStatus status;
  final BattleState state;
  final bool isLastLevel;
  final VoidCallback onRetry;
  final VoidCallback onNext;
  final VoidCallback onPractice; // 阶段 4B：再练一练
  final VoidCallback onQuit; // v0.14.2：失败页「结束游戏」

  @override
  State<_ResultOverlay> createState() => _ResultOverlayState();
}

class _ResultOverlayState extends State<_ResultOverlay>
    with SingleTickerProviderStateMixin {
  // 阶段 5：结算页出现动画 —— 280ms 淡入 + 上滑 42dp
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final state = widget.state;
    final isLastLevel = widget.isLastLevel;
    final won = status == BattleStatus.won; // 阶段 5：widget 化改写
    // 失败分两种说法：心漏光了 / 心还在但有僵尸溜过去
    final title = won
        ? L10n.I.t('🎉 第 ${state.level} 关 过关啦！', '🎉 Level ${state.level} cleared!')
        : state.hearts <= 0
            ? L10n.I.t('😮 爱心用完了', '😮 Out of hearts')
            : L10n.I.t('🧟 僵尸闯过去了', '🧟 Zombies got through');
    // 阶段 4B：无错题显示「全对」夸夸文案
    final tip = won
        ? (state.levelWrongCount == 0 ? L10n.I.t('太棒了，全对！防线守得稳稳的 ✨', 'Awesome, all correct! Defense held strong ✨') : L10n.I.t('防线守得稳稳的，错题再练一练吧！', 'Defense held — practice the wrong ones again!'))
        : L10n.I.t('漏过去 ${state.leakedCount} 只僵尸，再来一次吧！', '${state.leakedCount} zombies got through — try again!');
    final coinGain = state.coins; // 结算页展示当前余额（阶段 2 金币全程保留）

    return Material(
      type: MaterialType.transparency,
      child: Container(
        color: Colors.black.withOpacity(0.32),
        alignment: Alignment.center,
        // 阶段 5：结算页出现 —— 280ms 淡入 + 上滑 42dp（儿童友好、不突兀）
        child: AnimatedBuilder(
          animation: _enter,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_enter.value);
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 42 * (1 - t)),
                child: child,
              ),
            );
          },
          child: SoftPanel(
            radius: 30,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: won ? AppColors.text : const Color(0xFF8A5A2B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tip,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF6B7A63),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _stat(L10n.I.t('答对', 'Correct'), L10n.I.t('${state.correctCount} 题', '${state.correctCount} Q')),
                    const SizedBox(width: 18),
                    _stat(L10n.I.t('正确率', 'Accuracy'), '${state.correctRate}%'),
                    const SizedBox(width: 18),
                    _stat(L10n.I.t('金币', 'Coins'), '🪙 $coinGain'),
                    const SizedBox(width: 18),
                    // 阶段 4B：本关错题数
                    _stat(L10n.I.t('错题', 'Wrong'), L10n.I.t('${state.levelWrongCount} 题', '${state.levelWrongCount} Q')),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 阶段 3：过关 → 下一关（最后一关显示通关）；失败 → 原地重试
                    BigButton(
                      label:
                          won ? (isLastLevel ? L10n.I.t('🏆 全部通关！', '🏆 All levels cleared!') : L10n.I.t('下一关 ▶', 'Next level ▶')) : L10n.I.t('再试一次', 'Try again'),
                      fontSize: 24,
                      minSize: 60,
                      onPressed: won ? widget.onNext : widget.onRetry,
                    ),
                    // v0.14.2：失败时除了重来，也可以结束游戏（回系统界面）
                    if (!won) ...[
                      const SizedBox(width: 12),
                      BigButton(
                        label: L10n.I.t('结束游戏', 'End game'),
                        fontSize: 22,
                        minSize: 60,
                        color: const Color(0xFFE9E4D6),
                        textColor: const Color(0xFF6B6153),
                        onPressed: widget.onQuit,
                      ),
                    ],
                    // 阶段 4B：有错题时显示「再练一练」
                    if (state.levelWrongCount > 0) ...[
                      const SizedBox(width: 12),
                      BigButton(
                        label: L10n.I.t('再练一练 📝', 'Practice again 📝'),
                        fontSize: 22,
                        minSize: 60,
                        color: AppColors.creamDeep,
                        textColor: AppColors.text,
                        onPressed: widget.onPractice,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat(String k, String v) => Column(
        children: [
          Text(k,
              style: const TextStyle(fontSize: 18, color: Color(0xFF6B7A63))),
          Text(v,
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        ],
      );
}

/// 植物升级小面板：显示种类 / 等级 / 当前伤害，花金币升到下一级
class _PlantInspectOverlay extends StatelessWidget {
  const _PlantInspectOverlay({
    required this.plant,
    required this.coins,
    required this.onUpgrade,
    required this.onRemove,
    required this.onClose,
  });

  final Plant plant;
  final int coins;
  final VoidCallback onUpgrade;

  /// 需求 4：移除这株植物（空出格子，返还一半金币）
  final VoidCallback onRemove;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final canUp = plant.canUpgrade && coins >= plant.upgradeCost;
    // 区分两种「不能升」：已满级 / 这个植物升级本来就不变强（不给花币）
    final maxed = plant.level >= PlantInfo.maxLevel;
    final noGain = !PlantInfo.hasLevelGain(plant.kind);

    return Material(
      type: MaterialType.transparency,
      // v0.16.3：取消「先不升」后，点面板外的空白处即可关闭
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: Container(
          color: Colors.black.withOpacity(0.24),
          alignment: Alignment.center,
          child: GestureDetector(
            // 吞掉面板内部的点击，避免冒泡到遮罩把自己关掉
            onTap: () {},
            child: SoftPanel(
          radius: 26,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(PlantInfo.emoji[plant.kind]!,
                      style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PlantInfo.nameOf(plant.kind),
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        noGain
                            ? L10n.I.t('Lv${plant.level} · 不能升级', 'Lv${plant.level} · Cannot upgrade')
                            : (maxed ? L10n.I.t('已满级 Lv3', 'Max level Lv3') : 'Lv${plant.level}'),
                        style: const TextStyle(
                            fontSize: 16, color: Color(0xFF6B7A63)),
                      ),
                      Text(
                        // 扩展包 A：面板里直接写清这株植物在干什么
                        PlantInfo.traitOf(plant.kind, level: plant.level),
                        style: const TextStyle(
                            fontSize: 14, color: Color(0xFF8A8578)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // v0.16.3：取消「先不升」——能升级时只留「升级」一个按钮，
                  // 点完自动关面板；不能升级（满级 / 无成长）时才给关闭按钮。
                  if (!maxed && !noGain)
                    BigButton(
                      label: L10n.I.t('升级 🪙${plant.upgradeCost}', 'Upgrade 🪙${plant.upgradeCost}'),
                      fontSize: 20,
                      minSize: 56,
                      enabled: canUp,
                      onPressed: onUpgrade,
                    )
                  else
                    BigButton(
                      label: noGain ? L10n.I.t('知道啦', 'Got it') : L10n.I.t('最厉害啦！', 'The best!'),
                      fontSize: 20,
                      minSize: 56,
                      color: AppColors.creamDeep,
                      textColor: AppColors.text,
                      onPressed: onClose,
                    ),
                ],
              ),
              // 升级不变强的植物：不给升级按钮，一句话说明原因
              if (noGain)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    L10n.I.t('这株升级不会变强，金币留给别的植物吧', 'Upgrading this one adds no power — save coins for others'),
                    style: const TextStyle(fontSize: 14, color: Color(0xFF8A8578)),
                  ),
                ),
              if (!noGain && !maxed && !canUp)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    L10n.I.t('金币还差 ${plant.upgradeCost - coins} 枚～', '${plant.upgradeCost - coins} more coins needed～'),
                    style:
                        const TextStyle(fontSize: 15, color: Color(0xFF8A5A2B)),
                  ),
                ),
              // 需求 4：移除按钮（退一半金币，格子空出来可以重新种）
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline,
                      size: 20, color: Color(0xFFB4532B)),
                  label: Text(
                    L10n.I.t('移除（退 🪙${PlantInfo.costOf(plant.kind) ~/ 2}）', 'Remove (refund 🪙${PlantInfo.costOf(plant.kind) ~/ 2})'),
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFB4532B)),
                  ),
                ),
              ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
