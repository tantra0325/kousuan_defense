import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/game.dart';

import 'package:flutter/material.dart' hide Feedback;

import '../data/economy.dart';
import '../data/level.dart';
import 'art_assets.dart'; // v0.19.0：外部美术素材（背景/子弹）
import '../data/save.dart';
import '../math/question_generator.dart';
import '../math/wrong_book.dart';
import 'attack_fx.dart'; // v0.18.0：植物专属攻击特效
import 'battle_grid.dart';
import 'e_projectiles.dart'; // 扩展包 E：回旋镖 / 追踪弹 / 石块
import 'bullet.dart';
import 'combo.dart';
import 'feedback.dart';
import 'lawn_background.dart';
import 'particle.dart';
import 'particles.dart';
import 'plant.dart';
import 'zombie.dart';
import '../l10n/strings.dart';

/// 战场状态
///
/// [lost] 是必须的：僵尸越过防线却弹「过关」，是本项目被玩家实测抓到的
/// 真 bug（只要场上僵尸清空就判赢，完全没看「有没有漏怪」）。
enum BattleStatus { playing, won, lost }

/// ===================================================================
/// 战场主控（FlameGame）
/// ===================================================================
///
/// 职责：
///  · 管理 5×9 网格与所有实体（植物 / 僵尸 / 子弹 / 粒子）
///  · 接收 UI 层的「答对 / 答错」事件并结算战斗
///  · 持有题库生成器——UI 只负责显示与输入，不关心题目从哪来
///  · 通过 [state]（ValueNotifier）把变化推给 UI，避免整棵 Widget 树重建
///
/// 阶段 1 的数值集中在类顶部的常量里，阶段 3 会改成按关卡计算。
class KousuanBattleGame extends FlameGame with HasCollisionDetection {
  KousuanBattleGame({
    math.Random? random,
    EconomyStore? economy,
    // 阶段 3：初始关卡（读档后由 UI 调 startLevel 精确对齐）
    this.level = 1,
  })  : _rnd = random ?? math.Random(),
        // 测试不传 economy 时用内存模式，不落盘
        economy = economy ?? EconomyStore.inMemory();

  final math.Random _rnd;

  /// 阶段 2：金币与布局存档（UI 与战场共用同一份）
  final EconomyStore economy;

  // ---------------------------------------------------------------
  // 阶段 2 可调参数
  // ---------------------------------------------------------------

  /// 金币经济（阶段 2 新公式）：
  ///  · 每答对 1 题 +1
  ///  · 连对满 3 题（combo 每到 3 的倍数）额外 +2
  ///  · 场上每株向日葵再额外 +2（可叠加）
  static const int coinPerCorrect = 1;
  static const int streakBonusCoins = 2;

  /// 向日葵 Lv1 的每株金币加成（Lv2=+3、Lv3=+4，见 PlantInfo.sunflowerBonus）
  static const int sunflowerBonusCoins = 2;

  // —— 出怪节奏改为按关卡配置（阶段 3）；基础延迟保留 ——
  static const int maxHearts = 3;

  /// 阶段 3：当前关卡号（1~12），BOSS 关为第 5 / 10 关
  int level;
  LevelConfig get cfg => LevelConfig(level);

  /// 种植冷却：一次种植后 2 秒内不能再种（商店卡片有进度遮罩）
  static const double plantCooldown = 2.0;

  /// 首次进入（无存档）的默认布局：每行一株豌豆，保证 5 条行线都有火力。
  /// 存档恢复后以存档布局为准（见 [applySave]）。
  static const List<List<int>> defaultLayout = [
    [0, 1],
    [1, 1],
    [2, 1],
    [3, 1],
    [4, 1],
  ];

  // ---------------------------------------------------------------
  // 状态
  // ---------------------------------------------------------------
  final ValueNotifier<BattleState> state = ValueNotifier(BattleState.initial());

  // ---------------------------------------------------------------
  // 世界
  // ---------------------------------------------------------------
  late BattleGrid grid;
  late LawnBackground lawn;
  final ScreenShake shake = ScreenShake();

  final List<Plant> plants = [];
  final List<Bullet> bullets = [];

  // —— 扩展包 E：特殊投射物（回旋镖 / 追踪弹 / 投石车石块）——
  final List<BoomerangProjectile> _boomerangs = [];
  final List<ThistleBullet> _thistleBullets = [];
  final List<CatapultRock> _rocks = [];

  /// 阶段 2：种植冷却进度（0 = 可种，1 = 刚种完）；商店遮罩订阅它
  final ValueNotifier<double> plantCooldownProgress = ValueNotifier<double>(0);
  double _cooldownLeft = 0;

  /// 存档待应用：GamePage 在 Flame 加载完成前拿到存档时先暂存
  List<PlantSave>? _pendingSave;

  /// 场上僵尸（只读视图）；内部用 [_actors] 维护引用，
  /// 战斗判定只读这个集合，任何增删都走延迟队列，彻底避开遍历冲突。
  final List<Zombie> _actors = [];
  List<Zombie> get zombies => List.unmodifiable(_actors);

  final QuestionGenerator generator = QuestionGenerator();

  /// 战场根分组：所有战斗实体挂在它的子分组 [_layer] 下。
  /// 用普通 PositionComponent 而不是 Flame 的 World ——
  /// World 只在被 CameraComponent 渲染时才遍历子树，本项目用简单坐标即可。
  final PositionComponent _world = PositionComponent(priority: 0);

  /// 震动层：屏幕抖动只平移这一层，不影响 UI
  final PositionComponent _layer = PositionComponent();

  double _time = 0;
  int _spawned = 0;
  double _nextSpawnAt = LevelConfig.firstSpawnDelay;
  bool _finished = false;
  bool _fieldReady = false;

  /// v0.16.1：UI 层暂停意图（暂停菜单打开时为 true）。
  /// 与 Flame 引擎的 [paused] 双保险：即使引擎被任何未知路径恢复，
  /// 只要 UI 还在暂停菜单里，[update] 就会在帧首短路、战场完全冻结。
  /// 只允许 game_page 在「继续 / 重开 / 下一关 / 家长重置」时清除。
  bool uiPaused = false;
  BattleStatus _status = BattleStatus.playing;

  /// 阶段 3：上一次刷怪的行（同一行不连续刷两只，避免叠怪）
  int _lastSpawnRow = -1;

  /// 阶段 3：BOSS 是否已经登场
  /// 优化：一场可有多只巨人（bossCount），这里记已登场的波次数与下一波时间
  int _bossWavesSent = 0;

  /// v0.18.6：巨人登场计划表（定时模式存秒数，不限时存普通怪比例点），
  /// 由 LevelConfig.bossSchedule 生成，restart 时重建。
  final List<double> _bossSchedule = [];

  /// v0.18.6：结束前 1 分钟的加场巨人是否已放（仅定时模式）
  bool _finalWaveSent = false;
  double _nextBossAt = 0;

  /// 阶段 3：BOSS 入场横幅（UI 订阅；null = 不显示）
  final ValueNotifier<String?> bossBanner = ValueNotifier<String?>(null);
  double _bannerLeft = 0;

  // —— 阶段 4A：连击 / 射速翻倍 / 粒子池 ——
  final ComboSystem _combo = ComboSystem();

  /// doubleFire 奖励剩余时间（>0 时每次答对每株多射一发）
  double _doubleFireLeft = 0;

  /// 粒子预算池（全场粒子上限 60，超限复用最旧的）
  final ParticlePool particlePool = ParticlePool();

  // —— 阶段 4B：错题 / 答题限时 ——
  /// 本关答错的题 key（结算页「再练一练」用，按首次答错顺序去重）
  final List<String> _levelWrongKeys = [];
  List<String> get levelWrongKeys => List.unmodifiable(_levelWrongKeys);
  int get levelWrongCount => _levelWrongKeys.length;

  /// 当前题已用时（秒）；家长开启限时后每题 30 秒，超时算答错换题但不扣心
  double _questionElapsed = 0;

  // —— 需求：每关时长（默认 5 分钟，家长可调，0 = 不限时）——
  /// 本关已进行秒数
  double _levelElapsed = 0;

  /// 关卡时长上限（秒）；0 = 不限时。
  /// v0.18.6：家长设置的时长是**第 1 关的基础时长**，
  /// 后续每关按 4% 递增：base × 1.04^(level-1)
  /// （5 分钟基础 → 第 20 关约 10.5 分钟）。
  int get levelTimeLimitSeconds {
    final base = SaveStore.instance.levelTimeLimitMinutes * 60;
    if (base <= 0) return 0;
    return (base * math.pow(1.04, level - 1)).round();
  }

  /// v0.14.3：定时模式 = 这关固定打满时限才结束（撑满即过关），
  /// 僵尸与题目不限量、持续刷新；心漏光才提前失败。
  /// 不限时（=0）保持老规则：清光全部僵尸过关。
  bool get isTimedLevel => levelTimeLimitSeconds > 0;

  /// v0.18.6：本关出怪进度（0~1）。定时按已进行时间占比，
  /// 不限时按普通僵尸已刷比例。用于出怪间隔收紧与批量出怪档位。
  double get _spawnProgress => isTimedLevel
      ? (_levelElapsed / levelTimeLimitSeconds).clamp(0.0, 1.0)
      : (_spawned / math.max(1, cfg.normalCount)).clamp(0.0, 1.0);

  /// v0.14.2：结算瞬间冻结的剩余秒数（null = 尚未结算，实时计算）
  int? _frozenSecondsLeft;

  /// 本关剩余秒数（不限时返回 -1）
  int get levelSecondsLeft {
    // 结算后固定显示冻结值（失败页不会继续倒数）
    if (_frozenSecondsLeft != null) return _frozenSecondsLeft!;
    final limit = levelTimeLimitSeconds;
    if (limit <= 0) return -1;
    return math.max(0, limit - _levelElapsed.floor());
  }

  /// 剩余时间比例（1 = 刚出题，0 = 超时）；题干条上的倒计时条订阅它
  final ValueNotifier<double> questionTimeProgress = ValueNotifier<double>(1.0);

  // —— v0.17.4：防乱答（连续答错 + 高速答题 → 冷却锁定） ——
  /// 当前连续答错次数（答对清零；触发冷静后清零重新计）
  int _wrongStreak = 0;
  DateTime? _streakStartAt;
  /// 冷却剩余秒数（>0 时答题区锁定）；ChoicePad 订阅它显示倒计时
  final ValueNotifier<int> answerLockSecondsLeft = ValueNotifier<int>(0);
  double _answerLockLeft = 0;

  /// 防乱答参数：连续答错 N 次、且答题节奏明显过快（平均间隔 < 1.5 秒）
  static const int _lockStreakThreshold = 3;
  static const double _lockFastInterval = 1.5;
  static const double _lockDurationSeconds = 5.0;

  /// 阶段 5：震屏偏移复用对象（每帧赋值，不 new）
  final Vector2 _shakeOffset = Vector2.zero();

  BattleStatus get status => _status;
  Question get question => state.value.question;

  /// 读档后把经济存档里的金币同步进 UI 状态
  void refreshCoinsFromEconomy() {
    state.value = state.value.copyWith(coins: economy.coins.value);
  }

  bool get isAwaitingAnswer =>
      _status == BattleStatus.playing && state.value.isAwaitingAnswer;

  // =================================================================
  // 组件树安全规则（★ 本项目的核心工程约束）
  // =================================================================
  //
  // Flame 的帧循环：
  //   GameLoop → game.update(dt) → game.updateTree(dt)（遍历所有子组件）
  //            → game.render(canvas) → renderTree(canvas)
  //
  // 如果在「遍历 children」的过程中增删组件，会抛
  //   Concurrent modification error。
  // （本项目实测踩过：僵尸死亡、粒子生成、子弹回收同时发生时就崩了）
  //
  // 规则：
  //   · 判定阶段（_checkBulletHits / _checkLeaks / 生成）只「标记」，
  //     绝不碰组件树；
  //   · 真正的生 / 死 / 回收都登记进 [_pendingOps]，
  //     在下一帧 update() 的最开头统一执行 —— 那时没有遍历在进行；
  //   · 子弹飞出屏幕时的自我回收也只做标记（见 Bullet.update）。

  final List<void Function()> _pendingOps = [];

  // ── 阶段 5：子弹对象池 ─────────────────────────────────────────
  // 子弹飞行寿命短、发射频繁；命中/出界后不销毁，摘下树回池复用，
  // 避免高频构造/析构带来的 GC 卡顿。僵尸每关只创建几十只，不做池化。
  final List<Bullet> _bulletPool = [];
  static const int _bulletPoolMax = 48; // 池上限：超出直接丢弃引用

  /// v0.18.0：弹型 → 颜色（子弹本体与枪口闪光共用，保证视觉一致）
  static Color bulletColorFor(BulletEffect eff) => switch (eff) {
        BulletEffect.frozen => const Color(0xFF7CC4E8),
        BulletEffect.pierce => const Color(0xFFFFD34D),
        BulletEffect.poison => const Color(0xFF8BD450),
        BulletEffect.normal => const Color(0xFF8BE05F),
      };

  /// 从池里取一发子弹（没有就新建），并按本次发射参数重新配置
  Bullet _acquireBullet({
    required Vector2 from,
    required Plant p,
    required double limitX,
  }) {
    final Bullet b;
    // 扩展包 A：四种植物四种弹型（走植物自己的 bulletEffect() 钩子）
    final eff = p.bulletEffect();
    final color = bulletColorFor(eff);
    if (_bulletPool.isNotEmpty) {
      b = _bulletPool.removeLast();
      b.reconfigure(
        from: from,
        row: p.row,
        damage: p.damage,
        speed: grid.cellWidth * 4.6,
        limitX: limitX,
        color: color,
        isFrozen: p.slows,
        effect: eff,
      );
    } else {
      b = Bullet(
        from: from,
        row: p.row,
        damage: p.damage,
        speed: grid.cellWidth * 4.6,
        limitX: limitX,
        isFrozen: p.slows,
        color: color,
        effect: eff,
        onExpire: _removeBullet,
      );
    }
    return b;
  }

  final Set<Object> _scheduled = {};
  bool _inUpdate = false;

  /// 登记一个「下一帧开头执行」的增删操作
  void _schedule(void Function() action) => _pendingOps.add(action);

  /// 同一帧内同一对象只登记一次（防止重复击杀 / 重复回收）
  void _scheduleOnce(Object key, void Function() action) {
    if (!_scheduled.add(key)) return;
    _schedule(() {
      _scheduled.remove(key);
      action();
    });
  }

  /// UI 事件（帧与帧之间）触发的增删：可直接执行
  void _mutate(void Function() action) {
    if (_inUpdate) {
      _schedule(action);
    } else {
      action();
    }
  }

  /// 把一个组件从场景里彻底摘掉。
  /// 注意：只调 removeFromParent() 时，组件依然留在 parent.children 里，
  /// 会继续被 update/render（本项目实测：子弹"消失"后仍在飞）。
  /// 因此必须先从 children 移除引用，再让它脱离父级。
  void _detach(Component c) {
    // 阶段 5：子弹摘下树后回池复用（对象池）
    if (c is Bullet && _bulletPool.length < _bulletPoolMax) {
      _bulletPool.add(c);
    }
    // Flame 1.20 没有公开的「从 children 移除」API，而 removeFromParent()
    // 只会置空 parent 指针、不会从父级列表里摘除引用，导致组件继续被
    // update/render（本项目实测：子弹"消失"后仍在飞）。只能直接操作列表。
    // ignore: invalid_use_of_internal_member
    c.parent?.children.remove(c);
    c.removeFromParent();
  }

  /// 执行登记过的操作。执行过程中产生的新登记在同一轮内清空。
  void _flushPending() {
    while (_pendingOps.isNotEmpty) {
      final ops = List.of(_pendingOps);
      _pendingOps.clear();
      for (final op in ops) {
        op();
      }
    }
  }

  /// 测试 / 调试用：是否还有未执行的操作
  bool get hasPendingActions => _pendingOps.isNotEmpty;

  // =================================================================
  // 生命周期
  // =================================================================
  /// FlameGame 默认把画布刷成黑色；本作把天空渐变交给 UI 层的
  /// backgroundBuilder 绘制，所以这里返回全透明，避免出现黑边。
  @override
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    // v0.19.0：异步加载外部美术素材（背景图 + 子弹图），不阻塞 onLoad 时序。
    // 加载完成前渲染层用 Canvas 回退，加载完自动切换为贴图；纯渲染资源，不涉及游戏逻辑。
    ArtAssets.load(this);
    add(_world);
    _world.add(_layer);
    _layer.add(particlePool); // 阶段 4A：粒子统一走预算池
    Feedback.attach(
      pool: particlePool,
      overlay: _layer,
      screenSize: () => size.clone(),
    );
    _buildField(size);
    _resetState();
    // 首帧 build 结束后再派发初始状态
    Future<void>.microtask(() {
      _inBuild = false;
      final d = _deferredState;
      if (d != null) {
        _deferredState = null;
        state.value = d;
      }
    });
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    if (!isLoaded || !_fieldReady) return;
    final next = BattleGrid.fit(Size(size.x, size.y));
    if ((next.cellWidth - grid.cellWidth).abs() < 0.5) return;
    _rebuildForResize(next);
  }

  /// v0.16.2 单帧最大步长（1/30 秒）。
  ///
  /// 真机 bug：暂停 → 进图鉴 → 返回继续，会「凭空冒出僵尸并越过植物防线」。
  /// 根因是图鉴作为新路由盖住 GamePage 后，Flame 的 Ticker 被 TickerMode
  /// 静音，返回时 Ticker 把静音期间累积的时长一次性喂给 update()——
  /// 一帧 dt 可能长达数秒：僵尸瞬移一大段（直接穿过植物）、倒计时猛跳、
  /// 出怪计时被这一大 dt 顶过。这里把 dt 硬性截断，任何来源的大跳帧
  /// （切后台、进图鉴、系统卡顿）都只会推进最多 33ms。
  static const double maxFrameStep = 1 / 30;

  @override
  void update(double dt) {
    // v0.16.2：先截断异常大帧，再做暂停判定与结算
    if (!dt.isFinite || dt <= 0) return;
    if (dt > maxFrameStep) dt = maxFrameStep;

    // 修复 Bug1：FlameGame 被 pauseEngine 停住后 update 根本不会被调用，
    // 暂停期间累计的 _pendingOps（开火、出怪、召回）就会一直滞留；
    // 若暂停指令与某次答对交错，恢复时可能表现为「场上没有子弹/僵尸」。
    // 引擎暂停时也照常把队列排空，保证恢复后状态一致。
    //
    // v0.16.1 双保险：uiPaused 是 UI 层的暂停意图（只有暂停菜单的
    // 「继续」/重开/进新关能清除）。真机上出现过未知路径把引擎
    // resumeEngine 的情况（暂停菜单盖着僵尸却在走）——只要 uiPaused
    // 还在，无论引擎是否被谁恢复，update 都在这里短路：
    // 僵尸 / 子弹 / 计时 / 出怪全部冻结，只有队列排空照常进行。
    if (paused || uiPaused) {
      _flushPending();
      return;
    }
    _inUpdate = true;
    try {
      // ① 帧首：结算上一帧登记的增删（此刻没有遍历，绝对安全）
      _flushPending();

      // v0.14.2 修复「挑战失败后游戏仍在继续」：
      // 一旦判定失败/胜利，计时、出怪、僵尸行走全部冻结；
      // 只保留 shake / 特效回收，让画面定住在结算那一刻。
      if (_status == BattleStatus.playing) {
        // ② 生成（按关卡节奏：前期慢后期快）
        // v0.14.3：定时模式不限量——按已进行时间占时限的比例推进节奏，
        // 整关一直出怪直到时间走完；不限时保持「固定总量清光过关」。
        _time += dt;
        // v0.18.6：同关出怪数量逐步增加——出怪间隔按 1.6 次幂收紧，
        // 中后期每次同时出 2~3 只（burstCountAt），后期压迫感明显增强
        if (isTimedLevel) {
          if (_time >= _nextSpawnAt) {
            final p = _spawnProgress;
            _nextSpawnAt = _time + cfg.intervalAt(p);
            for (int i = 0; i < cfg.burstCountAt(p); i++) {
              _spawnZombie();
            }
          }
        } else if (_spawned < cfg.totalCount && _time >= _nextSpawnAt) {
          final p = _spawnProgress;
          _nextSpawnAt = _time + cfg.intervalAt(p);
          final burst =
              math.min(cfg.burstCountAt(p), cfg.totalCount - _spawned);
          for (int i = 0; i < burst; i++) {
            _spawnZombie();
          }
        }
        // ②b 巨人 BOSS（v0.18.6：每关都有，按计划表依次登场 + 入场横幅）
        if (_bossWavesSent < _bossSchedule.length && _time >= _nextBossAt) {
          final t = _bossSchedule[_bossWavesSent];
          final ready = isTimedLevel
              ? _levelElapsed >= t
              : _spawned >= cfg.normalCount * t;
          if (ready) _spawnBoss();
        }
        // ②b-2 结束前 1 分钟再加一波巨人（仅定时模式且时长 > 90 秒）
        if (isTimedLevel &&
            !_finalWaveSent &&
            cfg.hasFinalWave(levelTimeLimitSeconds.toDouble()) &&
            _levelElapsed >= levelTimeLimitSeconds - 60) {
          _finalWaveSent = true;
          _spawnBoss();
        }
        // ②c BOSS 横幅倒计时
        if (bossBanner.value != null && _bannerLeft > 0) {
          _bannerLeft -= dt;
          if (_bannerLeft <= 0) bossBanner.value = null;
        }
        // ③ 阶段 2：种植冷却倒计时
        if (_cooldownLeft > 0) {
          _cooldownLeft -= dt;
          plantCooldownProgress.value =
              (_cooldownLeft / plantCooldown).clamp(0.0, 1.0);
        }
        // ③b 阶段 4A：doubleFire 奖励倒计时
        if (_doubleFireLeft > 0) {
          _doubleFireLeft = math.max(0, _doubleFireLeft - dt);
        }
        // ③b2 需求（v0.14.3 澄清）：每关固定打满时限才结束——
        // 撑满时间 = 守住了 = 过关；中途心漏光才判失败。不限时不走这里。
        _levelElapsed += dt;
        final limit = levelTimeLimitSeconds;
        if (limit > 0 && _levelElapsed >= limit) {
          _finish(BattleStatus.won);
        } else if (limit > 0 &&
            levelSecondsLeft != state.value.levelSecondsLeft) {
          // 整秒变化才通知 UI，避免每帧重建状态对象
          state.value =
              state.value.copyWith(levelSecondsLeft: levelSecondsLeft);
        }
        // ③c 阶段 4B：答题限时（家长设置开启后生效；超时算答错但不扣心）
        if (isAwaitingAnswer && SaveStore.instance.timerEnabled) {
          _questionElapsed += dt;
          final limit = SaveStore.questionTimeLimitSeconds.toDouble();
          questionTimeProgress.value =
              (1 - _questionElapsed / limit).clamp(0.0, 1.0);
          if (_questionElapsed >= limit) {
            // 超时算答错：不扣心。注意必须在帧内复位计时并延后到下一帧执行
            // （Feedback 会往组件树加粒子，update 阶段禁止改树）。
            _questionElapsed = 0;
            questionTimeProgress.value = 1.0;
            _schedule(_onQuestionTimeout);
          }
        }
        // ③d v0.17.4：防乱答冷静倒计时（锁定答题区）
        if (_answerLockLeft > 0) {
          _answerLockLeft = (_answerLockLeft - dt).clamp(0.0, _lockDurationSeconds);
          final secs = _answerLockLeft.ceil();
          if (secs != answerLockSecondsLeft.value) {
            answerLockSecondsLeft.value = secs;
          }
        }
        // ④ 判定（只标记，不改组件树）
        _checkBulletHits();
        _checkEProjectileHits(); // 扩展包 E：回旋镖 / 追踪弹命中
        _checkChewing(dt); // 扩展包 A：僵尸啃植物（高坚果扛 15 秒）
        _checkWizardShields(dt); // 扩展包 B：巫师每 8 秒上盾
        _checkCatapults(dt); // 扩展包 E：投石车每 6 秒砸一株植物
        _checkLeaks();
        _checkVaults();
        _checkBungees(); // 扩展包 E：蹦极偷植物 / 飞离结算
      }

      shake.update(dt);
      // 阶段 5：预分配的 Vector2 复用（update 循环里禁止 new 对象）
      _shakeOffset.setValues(shake.offset.dx, shake.offset.dy);
      _layer.position = _shakeOffset;

      // ④ 最后再交给 Flame 遍历子树：
      //    super.update 会同步调用 updateTree() 遍历所有子组件，
      //    因此它必须是本轮 update 的最后一步，任何增删都排在它之前。
      // v0.14.2：结算后不再推进子树（僵尸停步、子弹停飞、计时停走），
      // 画面定住在失败那一刻，由玩家选择「重来」或「结束」。
      if (_status == BattleStatus.playing) super.update(dt);

      // ⑤ 阶段 4B：特效到期统一回收。特效组件在自身 update 里只把
      //    fxExpired 置位（绝不能在 updateTree 遍历中 removeFromParent：
      //    headless 时 Flame 会退化为同步 children.remove，打断遍历），
      //    此刻整棵树已遍历完，摘除绝对安全。
      for (final c in _layer.children.toList()) {
        if (c is! ExpiringFx) continue;
        final fx = c as ExpiringFx; // 显式取用（部分 Dart 版本不做 mixin 提升推断）
        if (fx.fxExpired) _detach(c);
      }

      // 扩展包 E：特殊投射物到期回收（回旋镖飞回 / 追踪弹命中或消散 / 石块落地）
      _boomerangs.removeWhere((b) {
        if (!b.expired) return false;
        _detach(b);
        return true;
      });
      _thistleBullets.removeWhere((b) {
        // 命中未结算的弹要留给下一帧判定阶段结算（hitReached 在
        // super.update 里置位，本帧判定阶段已经跑完），不能现在摘
        if (b.hitReached) return false;
        if (!b.expired) return false;
        _detach(b);
        return true;
      });
      _rocks.removeWhere((r) {
        if (!r.landed) return false;
        _detach(r);
        return true;
      });
    } finally {
      _inUpdate = false;
    }
  }

  // =================================================================
  // 战场构建
  // =================================================================
  void _resetState() {
    // v0.18.6：按当前关卡与时长重建巨人计划表（onLoad / restart 都会经过这里）
    _bossSchedule
      ..clear()
      ..addAll(cfg.bossSchedule(
        durationSeconds:
            isTimedLevel ? levelTimeLimitSeconds.toDouble() : null,
      ));
    // 阶段 3：题目难度随关卡变化；阶段 4B：再叠加家长设置的题型开关
    generator.difficulty = cfg.effectiveDifficulty;
    // 阶段 6：家长导入了自定义题库 → 全关卡优先从题库抽题
    generator.customBank = SaveStore.instance.customBank;
    // v0.17：三科题库 + 学科多选混合出题（出题优先级：题库 > 内置口算）
    _syncQuestionSource();
    final q = generator.next();
    final fresh = BattleState.initial().copyWith(
      level: level,
      question: q,
      options: generator.optionsFor(q),
      isAwaitingAnswer: true,
      // 阶段 2：金币以经济存档为准（杀掉 APP 重开也能接上）
      coins: economy.coins.value,
      // 阶段 4B：新关卡清零本关错题数与计时
      levelWrongCount: 0,
    );
    _levelWrongKeys.clear();
    _questionElapsed = 0;
    questionTimeProgress.value = 1.0;
    // onLoad 发生在 GameWidget 首次 build 期间，此时同步写 ValueNotifier
    // 会让下层 ValueListenableBuilder 在 build 中 markNeedsBuild，
    // 真机上会报 "setState() called during build"。延后一帧再通知即可。
    if (_inBuild) {
      _deferredState = fresh;
    } else {
      state.value = fresh;
    }
  }

  /// 是否处于首帧 build 期间（见 [_resetState]）
  bool _inBuild = true;
  BattleState? _deferredState;

  void _buildField(Vector2 size) {
    grid = BattleGrid.fit(Size(size.x, size.y));
    _fieldReady = true;
    _clearWorld();

    lawn = LawnBackground(grid)..size = Vector2(size.x, size.y);
    _layer.add(lawn);

    // 布局来源优先级：存档 > 默认布局（首次进入）；
    // 需求：新关卡清零后空场开局，金币发到手里让玩家自己种
    final saved = _pendingSave;
    if (saved != null && saved.isNotEmpty) {
      _pendingSave = null;
      for (final p in saved) {
        _addPlant(p.kind, p.row, p.col, level: p.level);
      }
    } else if (!_freshFieldStart) {
      for (final slot in defaultLayout) {
        _addPlant(PlantKind.pea, slot[0], slot[1]);
      }
    }
  }

  void _clearWorld() {
    _layer.removeAll(_layer.children.toList());
    plants.clear();
    bullets.clear();
    _boomerangs.clear();
    _thistleBullets.clear();
    _rocks.clear();
    _actors.clear();
    _pendingOps.clear();
    _scheduled.clear();
    // 阶段 4A：粒子池是常驻组件，清场后被上面 removeAll 一并摘掉了，
    // 必须重新挂回来（里面的登记列表也一并清空）。
    particlePool.reset();
    if (particlePool.parent == null) _layer.add(particlePool);
  }

  /// 屏幕尺寸变化：重建网格并按行/列重新摆位，保留战斗进度
  void _rebuildForResize(BattleGrid next) {
    // 植物连种类、等级一起保留
    final plantSlots = [
      for (final p in plants) (p.kind, p.row, p.col, p.level),
    ];
    // v0.16.3 修复「图鉴返回后僵尸出现在防守线前」：
    // 旧实现用 grid.colAt(x) 求列号，但 colAt 对网格外的坐标返回 -1（越界哨兵），
    // -1 + 0.5 = -0.5 被 clamp 成 0 → 刚生成在右侧出生点（网格外）的僵尸
    // 会被搬到第 0 列，视觉上就是「凭空出现在防守线前」。
    // 现改为连续列坐标换算：网格外也能保持正确比例（负值 = 还在出生区）。
    final zombieSlots = [
      for (final z in _actors)
        (
          z,
          ((z.position.x - grid.origin.x) / grid.cellWidth).clamp(-1.0, 10.0),
        ),
    ];

    grid = next;
    _clearWorld();
    lawn = LawnBackground(grid)..size = size;
    _layer.add(lawn);

    for (final (kind, row, col, lv) in plantSlots) {
      _addPlant(kind, row, col, level: lv);
    }
    for (final entry in zombieSlots) {
      final z = entry.$1;
      z.position = Vector2(
        grid.origin.x + entry.$2 * grid.cellWidth,
        grid.rowCenterY(z.row),
      );
      _actors.add(z);
      _layer.add(z);
    }
  }

  // =================================================================
  // 种植 / 升级 / 生成（阶段 2）
  // =================================================================

  void _addPlant(PlantKind kind, int row, int col, {int level = 1}) {
    final p = PlantFactory.create(
      kind: kind,
      level: level,
      row: row,
      col: col,
      cellCenter: grid.cellCenter(row, col),
      cellSize: math.min(grid.cellWidth, grid.cellHeight),
    );
    // 扩展包 E：按种类初始化植物血量（投石车的石块会砸血）
    p.plantHp = PlantInfo.plantHpOf(kind);
    plants.add(p);
    _layer.add(p);
  }

  /// 按 (行,列) 找植物；没有返回 null
  Plant? plantAt(int row, int col) {
    for (final p in plants) {
      if (p.row == row && p.col == col) return p;
    }
    return null;
  }

  bool get isCoolingDown => _cooldownLeft > 0;

  /// 场上向日葵数量（答对结算加金币用，可叠加）
  int get sunflowerCount => plants.where((p) => p.kind == PlantKind.sun).length;

  /// 场上向日葵的总加成：每株按自己的等级给金币（Lv1=2、Lv2=3、Lv3=4）
  int get sunflowerBonusTotal {
    int sum = 0;
    for (final p in plants) {
      if (p.kind == PlantKind.sun) sum += PlantInfo.sunflowerBonus(p.level);
    }
    return sum;
  }

  /// 商店点卡片选中植物后，玩家点草坪格子 → 走到这里。
  /// 返回失败原因（[PlantFailReason.none] 表示种植成功）。
  PlantFailReason tryPlant(PlantKind kind, int row, int col) {
    PlantFailReason reason = PlantFailReason.none;
    if (_status != BattleStatus.playing) {
      reason = PlantFailReason.busy;
    } else if (!PlantInfo.isUnlocked(
        kind, SaveStore.instance.effectiveMaxBeaten)) {
      // 阶段 6：尚未解锁的植物（每通过 3 关解锁一种）拒绝种植
      // v0.17.8：按所试关卡（effectiveMaxBeaten）还原解锁条件
      reason = PlantFailReason.locked;
    } else if (isCoolingDown) {
      reason = PlantFailReason.cooling;
    } else if (plantAt(row, col) != null) {
      reason = PlantFailReason.occupied;
    } else if (!economy.canAfford(PlantInfo.costOf(kind))) {
      reason = PlantFailReason.noCoins;
    }
    if (reason != PlantFailReason.none) return reason;

    economy.spend(PlantInfo.costOf(kind));
    _addPlant(kind, row, col);
    _cooldownLeft = plantCooldown;
    plantCooldownProgress.value = 1.0;
    _syncCoinsToUi(); // ★ 扣币后必须立刻推给顶栏，否则金币数字不刷新
    Feedback.tap(); // 阶段 4A：种植成功
    _syncLayoutToSave();
    return PlantFailReason.none;
  }

  /// 给 (row,col) 的植物升 1 级（花金币），成功返回 true
  bool upgradePlantAt(int row, int col) {
    final p = plantAt(row, col);
    if (p == null || !p.canUpgrade) return false;
    if (!economy.spend(p.upgradeCost)) return false;
    p.level++;
    // 高坚果：升级时如果正在被啃，剩余耐久同步 +3 秒（不然升级当场白给）
    if (p.chewLeft > 0 && p.kind == PlantKind.wallnut) p.chewLeft += 3;
    _syncCoinsToUi(); // ★ 同上
    Feedback.tap(); // 阶段 4A：升级成功轻点反馈
    _syncLayoutToSave();
    return true;
  }

  /// 金币（经济存档）→ UI 状态快照
  void _syncCoinsToUi() {
    state.value = state.value.copyWith(coins: economy.coins.value);
  }

  /// 当前布局写进存档（种植 / 升级 / 重开都会调用）
  void _syncLayoutToSave() {
    economy.syncLayout([
      for (final p in plants)
        PlantSave(kind: p.kind, row: p.row, col: p.col, level: p.level),
    ]);
  }

  /// 存档恢复入口：GamePage 读档后调用。
  /// Flame 还没加载完时先暂存，[_buildField] 会优先用它。
  void applySave(List<PlantSave> saved) {
    // ★ 空存档 = 首次进入的新档，必须保留默认布局；
    //   否则这里会把 5 株初始植物全部清掉（实测踩过）。
    if (saved.isEmpty) return;
    if (!_fieldReady) {
      _pendingSave = List.of(saved);
      return;
    }
    _clearWorld();
    lawn = LawnBackground(grid)..size = size;
    _layer.add(lawn);
    for (final p in saved) {
      _addPlant(p.kind, p.row, p.col, level: p.level);
    }
  }

  /// 阶段 3：按关卡权重抽种类刷一只普通僵尸；同一行不连续刷两只
  void _spawnZombie() {
    _schedule(() {
      // 排除上一只的行，避免叠怪
      final rows = [
        for (int r = 0; r < BattleGrid.rows; r++)
          if (r != _lastSpawnRow) r
      ];
      final row = rows[_rnd.nextInt(rows.length)];
      _lastSpawnRow = row;

      // 扩展包 B：BOSS 关收尾的 1~2 只强制从新僵尸池里抽，保证「混入」真的发生
      final remaining = cfg.totalCount - _spawned;
      final kind = (cfg.bossMinionCount > 0 && remaining <= cfg.bossMinionCount)
          ? cfg.rollNewKind(_rnd)
          : cfg.rollKind(_rnd);

      // 扩展包 E：三种新僵尸的特殊出生位置
      Vector2 spawnPos = Vector2(grid.spawnX, grid.rowCenterY(row));
      int spawnRow = row;
      Plant? bungeeTarget;
      if (kind == ZombieKind.catapult) {
        // 投石车：停在最右侧一格（neverWalks，从此不再移动）
        spawnPos = Vector2(
            grid.rightEdge - grid.cellWidth * 0.55, grid.rowCenterY(row));
      } else if (kind == ZombieKind.digger) {
        // 挖掘：从第 4 列地下钻出，越过前 3 列植物
        spawnPos = Vector2(
            grid.origin.x + (4 + 0.5) * grid.cellWidth, grid.rowCenterY(row));
      } else if (kind == ZombieKind.bungee) {
        // 蹦极：从屏幕顶部飞入，随机锁定场上 1 株植物
        if (plants.isNotEmpty) {
          bungeeTarget = plants[_rnd.nextInt(plants.length)];
          spawnRow = bungeeTarget.row;
          spawnPos = Vector2(bungeeTarget.position.x, -60);
        } else {
          spawnPos = Vector2(grid.spawnX, -60); // 没植物：走过场
        }
      }

      final z = ZombieFactory.create(
        kind: kind,
        row: spawnRow,
        spawnPosition: spawnPos,
        cellSize: math.min(grid.cellWidth, grid.cellHeight),
        onDeath: _handleZombieDeath,
        onLeak: _handleZombieLeak,
        bungeeTargetPlant: bungeeTarget, // 扩展包 E：蹦极的偷取目标
        onStealPlant: _stealPlant, // 扩展包 E：偷植物结算（不扣心不返币）
      );
      _actors.add(z);
      _layer.add(z);
      _spawned++;
    });
  }

  /// 阶段 3：BOSS 单独登场——挑一个当前没有僵尸的行，顶部弹出入场横幅
  void _spawnBoss() {
    _bossWavesSent++;
    // 下一只巨人等 3 个出怪间隔（避免两只巨人贴在一起走成「人墙」）
    _nextBossAt = _time + cfg.spawnIntervalStart * LevelConfig.bossWaveGap;
    _schedule(() {
      // 找空行；全都有僵尸时随便挑一个最右边还没人的
      var row = -1;
      for (int r = 0; r < BattleGrid.rows; r++) {
        if (!_actors.any((z) => z.row == r)) {
          row = r;
          break;
        }
      }
      if (row < 0) row = _rnd.nextInt(BattleGrid.rows);

      final z = ZombieFactory.create(
        kind: ZombieKind.giant,
        row: row,
        spawnPosition: Vector2(grid.spawnX, grid.rowCenterY(row)),
        cellSize: math.min(grid.cellWidth, grid.cellHeight),
        onDeath: _handleZombieDeath,
        onLeak: _handleZombieLeak,
      );
      _actors.add(z);
      _layer.add(z);
      _spawned++;
      shake.shake(14); // BOSS 登场全场震一下
      Feedback.boss(); // 阶段 4A：中强度震动
      // 多只巨人时横幅带序号，避免「怎么又来一次」的困惑
      // v0.18.6：总数 = 计划表数量 + 定时模式结束前 1 分钟的加场 1 只
      final total = _bossSchedule.length +
          ((isTimedLevel &&
                  cfg.hasFinalWave(levelTimeLimitSeconds.toDouble()))
              ? 1
              : 0);
      bossBanner.value =
          total > 1 ? L10n.I.t('👑 巨人僵尸来了！（$_bossWavesSent/$total）', '👑 Giant Zombie incoming! ($_bossWavesSent/$total)') : L10n.I.t('👑 巨人僵尸来了！', '👑 Giant Zombie incoming!');
      _bannerLeft = 3.0;
    });
  }

  // =================================================================
  // 扩展包 A：僵尸啃食植物 / 电击 / 移除
  // =================================================================

  /// 僵尸撞上本行最靠右的植物 → 停下啃食。
  /// 耐久按「秒」算（普通 5 秒、高坚果 15 秒），吃完植物消失、僵尸继续走。
  /// 用「最靠右」是因为僵尸从右侧来，先遇到的一定是右边那株。
  void _checkChewing(double dt) {
    for (final z in _actors) {
      if (z.isDead || _scheduled.contains(z)) continue;
      // 扩展包 D：蜘蛛正在爬行越过防御植物 → 不参与啃食判定
      if (z.isClimbing) {
        z.chewHold = false;
        continue;
      }
      // 扩展包 C：被玉米黄油定身的僵尸 → 停止移动与啃食
      if (z.isStunned) {
        z.chewHold = false;
        continue;
      }
      // 扩展包 B：气球飞行时不啃植物，直接飘过去
      if (z.isFlying) {
        z.chewHold = false;
        continue;
      }
      // 扩展包 D：疾跑僵尸不啃食，直接冲线扣心
      if (z.neverChews) {
        z.chewHold = false;
        continue;
      }
      // 撑杆跳僵尸不啃：走出去起跳、跳在半空时都不该被"啃食"卡住
      if (z.canVault && (!z.hasVaulted || z.isVaulting)) {
        z.chewHold = false;
        continue;
      }

      Plant? target;
      for (final p in plants) {
        if (p.row != z.row) continue;
        // 僵尸只在「植物右侧」且身体贴住时才啃（跳过去落在左侧不算）
        final dx = z.position.x - p.position.x;
        if (dx <= 0 || dx > (z.size.x + p.size.x) * 0.38) continue;
        if (target == null || p.position.x > target.position.x) target = p;
      }

      if (target == null) {
        z.chewHold = false;
        continue;
      }
      // 扩展包 D：蜘蛛无视防御型植物（高坚果），启动爬行直接越过
      if (z.climbsDefenses && target.kind == PlantKind.wallnut) {
        z.startClimb(target.position.x - grid.cellWidth * 0.7);
        z.chewHold = false;
        continue;
      }
      // 扩展包 E：蜘蛛的猎物是攻击型植物，但大蒜例外（蜘蛛会啃大蒜）
      // —— climbsDefenses 只对高坚果生效，大蒜在这里照常被啃 ✓

      z.chewHold = true; // 被挡住：这一帧不走
      if (target.chewLeft <= 0) target.chewLeft = target.chewSeconds;
      target.chewLeft -= dt;
      if (target.chewLeft <= 0) {
        // —— 扩展包 E：大蒜 ——
        // 啃完一轮不消失，而是把僵尸换到相邻行（优先向上，顶行则向下）；
        // 大蒜被啃满 [PlantInfo.garlicMaxChews] 次后才被啃烂消失。
        if (target.kind == PlantKind.garlic) {
          target.chewsTaken++;
          if (target.chewsTaken >= PlantInfo.garlicMaxChews(target.level)) {
            _destroyPlant(target, chewed: true); // 被啃烂：正常死亡结算
          } else {
            final newRow = z.row > 0 ? z.row - 1 : z.row + 1;
            _scheduleOnce(z, () {
              if (z.isDead) return;
              z.row = newRow; // 换行后不回头，继续向左走
              z.position = Vector2(z.position.x, grid.rowCenterY(newRow));
            });
          }
          z.chewHold = false; // 换行 / 啃烂后都不再被这株卡住
        } else {
          final eaten = target;
          _scheduleOnce(eaten, () {
            _destroyPlant(eaten, chewed: true);
          });
          // 吃完这一株，僵尸下一帧继续前进
          z.chewHold = false;
        }
      }
    }
  }

  /// 扩展包 E：植物死亡统一入口（被啃烂 / 被石块砸毁）。
  /// 孢子蘑菇死亡时向 3×3 格释放孢子（冻结期间死亡同样触发）。
  void _destroyPlant(Plant p, {required bool chewed}) {
    if (!plants.contains(p) || p.deathHandled) return;
    p.deathHandled = true;
    if (p.kind == PlantKind.spore) _sporeBlast(p);
    plants.remove(p);
    economy.removePlant(p.row, p.col); // 存档里也删
    _detach(p);
  }

  /// 🍄‍🟫 孢子蘑菇死亡溅射：以自身格为中心的 3×3 格内所有僵尸受伤。
  /// 幽灵态免疫（acceptsDamage 内判定）；盾牌僵尸减半走它自己的 takeDamage。
  void _sporeBlast(Plant p) {
    final dmg = PlantInfo.sporeDamage(p.level);
    const r = PlantInfo.sporeRadius;
    for (final z in List.of(_actors)) {
      if (z.isDead || _scheduled.contains(z)) continue;
      if ((z.row - p.row).abs() > r) continue;
      final col = grid.colAt(z.position.x);
      if (col < 0 || (col - p.col).abs() > r) continue;
      final died = z.takeDamage(dmg, source: DamageSource.splash);
      Feedback.hit(z.position.clone(), const Color(0xFF9C8A5E)); // 土黄孢子
      if (z.lastDamageTaken > 0) {
        Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
      }
      if (died) _handleZombieDeath(z);
    }
    // 孢子扩散的视觉反馈
    Feedback.hit(p.position.clone(), const Color(0xFFB59B6B));
  }

  /// 扩展包 B：巫师每 8 秒给同行最近的 1 只同伴上护盾（吸收 2 点伤害）。
  /// 计时与选目标都放在战场里做，僵尸自身不需要知道世界的存在。
  void _checkWizardShields(double dt) {
    for (final w in _actors) {
      if (w is! WizardZombie) continue;
      if (w.isDead || _scheduled.contains(w)) continue;
      w.castCooldown -= dt;
      if (w.castCooldown > 0) continue;
      w.castCooldown = WizardZombie.castInterval;

      Zombie? target;
      var best = double.infinity;
      for (final z in _actors) {
        if (identical(z, w) || z.isDead || _scheduled.contains(z)) continue;
        if (z.row != w.row) continue;
        final d = (z.position.x - w.position.x).abs();
        if (d < best) {
          best = d;
          target = z;
        }
      }
      if (target == null) continue;
      // 只刷新不叠加（applyShield 内部取较大值）
      target.applyShield(WizardZombie.shieldAmount);
    }
  }

  /// 闪电芦苇：电击全场随机 [count] 只僵尸（跨行跨列，无视行列）
  void _zapRandom(int count, {int level = 1}) {
    final alive = [
      for (final z in _actors)
        if (!z.isDead && !_scheduled.contains(z)) z,
    ];
    if (alive.isEmpty) return;
    alive.shuffle(economy.random); // 复用全局 Random，避免新建
    final n = math.min(count, alive.length);
    for (int i = 0; i < n; i++) {
      final z = alive[i];
      // 修复：电击伤害走植物等级（原来硬编码 1，升级只加只数不加伤害）
      final died = z.takeDamage(PlantInfo.getDamage(PlantKind.lightning, level),
          source: DamageSource.lightning); // 闪电无视幽灵态、可命中蹦极
      // 闪电：从屏幕最上方随机一点劈到僵尸
      Feedback.zap(
        Vector2(z.position.x + (i.isEven ? -40 : 40), -20),
        Vector2(z.position.x, z.topY),
      );
      Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
      if (died) _handleZombieDeath(z);
    }
  }

  // =================================================================
  // 扩展包 C：新植物的答对结算
  // =================================================================

  /// 🌽 玉米投手：向同行**最近**的僵尸投黄油，定身 [PlantInfo.stunSeconds] 秒。
  /// 飞行僵尸（气球）免疫定身；同行没有僵尸时不投。
  /// v0.18.4：修正目标选择 —— 原来取的是 x 最大（最靠右 = 离植物最远），
  /// 与面板「定身同行最近僵尸」不符；现在按与玉米的横向距离取最近。
  void _applyCornButter(Plant p) {
    Zombie? target;
    double best = double.infinity;
    for (final z in _actors) {
      if (z.isDead || _scheduled.contains(z) || z.isFlying) continue;
      if (z.row != p.row) continue;
      final dist = (z.position.x - p.position.x).abs();
      if (dist < best) {
        best = dist;
        target = z;
      }
    }
    if (target == null) return;
    // v0.18.0：黄油块从玉米飞向目标头顶，落下后头顶绕星星（定身可读）
    Feedback.attackFx(
      FxStyle.pin,
      p.position,
      Vector2(target.position.x, target.position.y),
      color: const Color(0xFFFFD24A),
      secondary: const Color(0xFFFFA726),
      width: 1.1,
      life: 0.75,
    );
    Feedback.impactSpark(target.position.clone(), const Color(0xFFFFE082));
    target.applyStun(PlantInfo.stunSeconds(p.level));
    target.chewHold = false; // 定身立即停止啃食
    // 黄油命中特效（黄色迸溅）
    Feedback.hit(target.position.clone(), const Color(0xFFFFD24A));
  }

  /// 🌶️ 火爆辣椒：辣椒自己累计答对数（独立于全局连击），
  /// 每满 3 次引爆一次：烧毁整行所有地面僵尸；引爆后冷却 10 秒（冷却中不计）。
  void _tickPepper(Plant p) {
    if (p.blastCooldownLeft > 0) return; // 冷却中
    p.correctStreak++;
    if (p.correctStreak < PlantInfo.pepperInterval) return;
    p.correctStreak = 0;
    p.blastCooldownLeft = PlantInfo.pepperCooldown;
    p.glowFx = 1; // 全身红光（视觉）
    final dmg = PlantInfo.blastDamage(p.level);
    // v0.18.0：整行火墙 —— 从辣椒处向右横扫的光刃（面板写的「烧整行」）
    Feedback.attackFx(
      FxStyle.slash,
      p.position,
      Vector2(grid.rightEdge, p.position.y),
      color: const Color(0xFFFF6B3D),
      secondary: const Color(0xFFFFD54F),
      width: 1.35,
      life: 0.5,
      // v0.18.3：辣椒是爆发型攻击，按要求比其他特效再加深 30%
      strength: 1.3,
    );
    for (final z in List.of(_actors)) {
      if (z.isDead || _scheduled.contains(z)) continue;
      if (z.row != p.row) continue;
      // 火焰贴地烧：飞行中的气球烧不到，落地后才能烧
      if (z.isFlying) continue;
      final died = z.takeDamage(dmg);
      Feedback.hit(Vector2(z.position.x, z.position.y),
          const Color(0xFFFF9E5C)); // v0.18.0：火焰迸溅
      Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
      if (died) _handleZombieDeath(z);
    }
    shake.shake(10);
  }

  /// 🍇 葡萄弹：向随机 [PlantInfo.targetRows] 行（不重复）各空投一颗葡萄，
  /// 命中该行最靠右的僵尸并溅射 1 格内的所有同行僵尸（含飞行气球）。
  void _fireGrapes(Plant p) {
    final rows = [0, 1, 2, 3, 4]..shuffle(economy.random);
    final n = math.min(PlantInfo.targetRows(p.level), rows.length);
    final dmg = PlantInfo.getDamage(PlantKind.grape, p.level);
    final splash = grid.cellWidth * (PlantInfo.grapeSplashCols + 0.5);
    for (int i = 0; i < n; i++) {
      final row = rows[i];
      // 该行最靠右的僵尸作为命中点；整行没僵尸则本行落空
      Zombie? hit;
      for (final z in _actors) {
        if (z.isDead || _scheduled.contains(z) || z.row != row) continue;
        if (hit == null || z.position.x > hit.position.x) hit = z;
      }
      if (hit == null) continue;
      // v0.18.0：空投落点爆开 —— 紫色扩散圆环（每行一次，看得出砸到哪）
      Feedback.attackFx(
        FxStyle.burst,
        p.position,
        hit.position.clone(),
        color: const Color(0xFFB07AE8),
        secondary: const Color(0xFF7E3FC4),
        width: 1.15,
        ringRadius: splash,
        life: 0.5,
      );
      // 溅射：命中点 splash 半径内的所有同行僵尸
      for (final z in List.of(_actors)) {
        if (z.isDead || _scheduled.contains(z) || z.row != row) continue;
        if ((z.position.x - hit.position.x).abs() > splash) continue;
        final died = z.takeDamage(dmg);
        Feedback.hit(
            Vector2(z.position.x, z.position.y), const Color(0xFF9C6BD4));
        if (z.lastDamageTaken > 0) {
          Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
        }
        if (died) _handleZombieDeath(z);
      }
    }
  }

  /// 🍀 三叶草：吹飞全场所有飞行僵尸（直接消灭，不算漏怪不扣心）；
  /// Lv2/Lv3 附带「风压」：全场地面僵尸减速 1/2 秒。
  void _blowWind(Plant p) {
    p.glowFx = 1; // 风叶快摆（视觉）
    final wind = PlantInfo.windSlowSeconds(p.level);
    // v0.18.0：横向气流横扫全场（明显区别于其他植物的打击感）
    for (int r = 0; r < BattleGrid.rows; r++) {
      Feedback.attackFx(
        FxStyle.gust,
        Vector2(grid.origin.x, grid.rowCenterY(r)),
        Vector2(grid.rightEdge, grid.rowCenterY(r)),
        color: const Color(0xFF7FE3A0),
        secondary: const Color(0xFFDFFFF0),
        width: 1.0,
        life: 0.55 + r * 0.03,
      );
    }
    for (final z in List.of(_actors)) {
      if (z.isDead || _scheduled.contains(z)) continue;
      if (z.isFlying) {
        // 吹飞出屏 = 击杀（走正常死亡结算，不扣心）
        _handleZombieDeath(z);
        Feedback.hit(z.position.clone(), const Color(0xFF57C15C));
      } else if (wind > 0) {
        z.applySlow(wind); // 风压减速（与寒冰同口径：速度 ×0.5）
      }
    }
  }

  // =================================================================
  // 扩展包 E：新植物 / 新僵尸的结算逻辑
  // =================================================================

  /// 🍌 香蕉回旋镖：从植物处向右飞到屏幕右端再折返；
  /// 同一只僵尸去程 / 回程各吃 1 次（回程没目标就直接飞回消失）。
  void _fireBoomerang(Plant p) {
    final from = Vector2(p.position.x, p.position.y - p.size.y * 0.2);
    final b = BoomerangProjectile(
      from: from,
      row: p.row,
      damage: PlantInfo.getDamage(PlantKind.boomerang, p.level),
      speed: grid.cellWidth * 4.2,
      returnX: p.position.x,
      limitX: grid.rightEdge + grid.cellWidth,
    );
    _boomerangs.add(b);
    _layer.add(b);
    p.shoot(); // 只做后仰动画
    Feedback.shot();
  }

  /// 🎯 导向蓟：发射 [PlantInfo.thistleCount] 枚必中追踪弹，
  /// 各自锁定全场血量最高的不同僵尸；全场没僵尸则不发射。
  void _fireThistle(Plant p) {
    // 按 hp 从高到低排（一样高先打更靠右的）
    final alive = [
      for (final z in _actors)
        if (!z.isDead && !_scheduled.contains(z)) z,
    ]..sort((a, b) {
        final cmp = b.hp.compareTo(a.hp);
        return cmp != 0 ? cmp : b.position.x.compareTo(a.position.x);
      });
    if (alive.isEmpty) return; // 无目标不发射
    final n = math.min(PlantInfo.thistleCount(p.level), alive.length);
    // v0.18.0：发射时一条细瞄准线 → 命中处十字准星（「锁定最厚血」的感觉）
    Feedback.attackFx(
      FxStyle.pierce,
      p.position,
      alive[0].position.clone(),
      color: const Color(0xFFE884F0),
      secondary: const Color(0xFFFFF0FF),
      width: 0.7,
      ringRadius: 40,
      life: 0.45,
    );
    for (int i = 0; i < n; i++) {
      final b = ThistleBullet(
        from: p.position + Vector2(0, -p.size.y * 0.2),
        damage: PlantInfo.getDamage(PlantKind.thistle, p.level),
        target: alive[i], // 各锁不同目标
        findNearestTarget: _nearestZombieToBullet,
      );
      _thistleBullets.add(b);
      _layer.add(b);
    }
    p.shoot();
    Feedback.shot();
  }

  /// 追踪弹换目标：找离这颗弹最近且还没被其他弹锁死的活僵尸。
  Zombie? _nearestZombieToBullet(ThistleBullet bullet) {
    final taken = {
      for (final b in _thistleBullets)
        if (!identical(b, bullet) && b.target != null) b.target!,
    };
    Zombie? best;
    var bestD = double.infinity;
    for (final z in _actors) {
      if (z.isDead || _scheduled.contains(z) || taken.contains(z)) continue;
      final d = (z.position - bullet.position).length;
      if (d < bestD) {
        bestD = d;
        best = z;
      }
    }
    return best;
  }

  /// 扩展包 E：回旋镖 / 追踪弹的命中判定（每帧，主控统一结算）
  void _checkEProjectileHits() {
    // —— 回旋镖：同行 + 本帧 x 区间扫过受击框 → 结算一次 ——
    for (final b in List.of(_boomerangs)) {
      for (final z in _actors) {
        if (z.isDead || _scheduled.contains(z) || b.alreadyHit(z)) continue;
        if (z.row != b.row) continue;
        // 扩展包 E：幽灵态 / 蹦极不吃普通系伤害
        if (!z.acceptsDamage(DamageSource.normal)) continue;
        final box = z.hitBox;
        if (b.position.x < box.left || b.position.x > box.right) continue;
        b.markHit(z);
        final died = z.takeDamage(b.damage, source: DamageSource.normal);
        Feedback.hit(b.position.clone(), const Color(0xFFFFD24A));
        // v0.18.0：回旋镖划过的弧线冲击（去程黄色 / 回程橙色，看得出往返）
        Feedback.attackFx(
          FxStyle.burst,
          b.position.clone(),
          b.position.clone(),
          color: b.direction > 0
              ? const Color(0xFFFFD24A)
              : const Color(0xFFFFA733),
          secondary: const Color(0xFFFFF3C4),
          width: 0.85,
          ringRadius: 34,
          life: 0.3,
        );
        if (z.lastDamageTaken > 0) {
          Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
        }
        if (died) _handleZombieDeath(z);
      }
    }
    // —— 追踪弹：到达命中点 → 必中结算 ——
    // 注意：hitReached 是在上一帧 super.update 里置位的（判定阶段先于
    // 子树更新运行），所以这里结算是「上一帧的命中」。结算后必须清掉
    // 标记，否则回收阶段会把没结算的弹也一并摘除。
    for (final b in _thistleBullets) {
      if (!b.hitReached) continue;
      b.hitReached = false; // 一次性结算
      final t = b.target;
      if (t == null || t.isDead) continue;
      final died = t.takeDamage(b.damage, source: DamageSource.homing);
      Feedback.hit(t.position.clone(), const Color(0xFFD08BE0));
      // v0.18.0：追踪弹落点十字准星（必中的「锁定感」）
      Feedback.attackFx(
        FxStyle.pierce,
        b.position.clone(),
        Vector2(t.position.x, t.position.y),
        color: const Color(0xFFE884F0),
        secondary: const Color(0xFFFFF0FF),
        width: 0.8,
        ringRadius: 34,
        life: 0.36,
      );
      if (t.lastDamageTaken > 0) {
        Feedback.damage(Vector2(t.position.x, t.topY), t.lastDamageTaken);
      }
      if (died) _handleZombieDeath(t);
    }
  }

  /// 🚗 投石车：每 6 秒向同行最靠左的植物投一块石块（2 点植物伤害）；
  /// 该行没植物 → 继续等待。
  void _checkCatapults(double dt) {
    for (final z in _actors) {
      if (z is! CatapultZombie) continue;
      if (z.isDead || _scheduled.contains(z)) continue;
      z.rockCooldown -= dt;
      if (z.rockCooldown > 0) continue;

      // 同行最靠左的植物（石块从右往左砸）
      Plant? target;
      for (final p in plants) {
        if (p.row != z.row) continue;
        if (target == null || p.position.x < target.position.x) target = p;
      }
      if (target == null) {
        z.rockCooldown = 1.0; // 这行没植物：1 秒后再看
        continue;
      }
      z.rockCooldown = CatapultZombie.throwInterval;
      // 抛物线飞行 1.2 秒（跨大半个草坪，玩家看得见落点阴影）
      const flight = 1.2;
      final rock = CatapultRock(
        from: z.position + Vector2(-20, -z.size.y * 0.3),
        target: target.position.clone(),
        flightSeconds: flight,
        onLand: _onRockLand,
      );
      _rocks.add(rock);
      _layer.add(rock);
    }
  }

  /// 石块落地：对落点所在格的植物造成 2 点伤害；砸毁走统一死亡入口
  void _onRockLand(CatapultRock rock) {
    if (_status != BattleStatus.playing) return;
    // 找落点附近的植物（同行且横向距离半格内）
    Plant? hit;
    for (final p in plants) {
      if ((p.position - rock.target).length > grid.cellWidth * 0.6) continue;
      if (hit == null ||
          (p.position - rock.target).length <
              (hit.position - rock.target).length) {
        hit = p;
      }
    }
    if (hit == null) return;
    Feedback.hit(hit.position.clone(), const Color(0xFF8C8C8C));
    final destroyed = hit.takePlantDamage(CatapultZombie.rockDamage);
    if (destroyed) {
      _scheduleOnce(hit, () => _destroyPlant(hit!, chewed: false));
    }
  }

  /// 🎪 蹦极：偷走植物（不扣心、不返币）+ 飞离屏幕后无声移除
  void _stealPlant(Plant p) {
    if (!plants.contains(p)) return;
    _scheduleOnce(p, () {
      if (!plants.contains(p)) return;
      plants.remove(p);
      economy.removePlant(p.row, p.col); // 存档里也删（不返币）
      _detach(p);
      Feedback.hit(p.position.clone(), const Color(0xFF9C86B8));
    });
  }

  void _checkBungees() {
    for (final z in List.of(_actors)) {
      if (z is! BungeeZombie) continue;
      if (z.isDead || _scheduled.contains(z)) continue;
      // 被闪电 / 追踪弹 / 三叶草打死 → 走正常死亡结算（偷取失败）
      // 飞离屏幕顶部 → 无声移除（不算击杀不算漏怪不扣心）
      if (z.hasLeftScreen) {
        _scheduleOnce(z, () {
          if (_actors.remove(z)) _detach(z);
        });
      }
    }
  }

  /// 玩家主动移除植物（点植物 → 面板「移除」）：返还一半金币，格子空出
  /// 返回 true = 移除成功。
  bool removePlant(Plant p) {
    if (_status != BattleStatus.playing) return false;
    if (!plants.contains(p)) return false;
    _mutate(() {
      plants.remove(p);
      economy.removePlant(p.row, p.col);
      // 返还一半造价（四舍五入），让孩子敢试错
      economy.addCoins(PlantInfo.costOf(p.kind) ~/ 2);
      _detach(p);
    });
    Feedback.tap();
    return true;
  }

  /// 阶段 3：撑杆僵尸遇到第一株植物 → 直接跳过去（不啃食，越过一格）
  void _checkVaults() {
    for (final z in _actors) {
      if (z is! PoleVaultZombie) continue;
      if (z.hasVaulted || z.isDead || _scheduled.contains(z)) continue;

      for (final p in plants) {
        if (p.row != z.row) continue;
        // 撑杆尖即将碰到植物（距离小于半格）时起跳
        if (z.position.x - p.position.x < grid.cellWidth * 0.35 &&
            z.position.x > p.position.x) {
          z.startVault(p.position.x - grid.cellWidth);
          break;
        }
      }
    }
  }

  // =================================================================
  // 解题结算（由 UI 调用）
  // =================================================================

  /// v0.17.2 修复：每次出题前都从存档同步题库与学科选择。
  /// 之前只在开战时设置一次，玩家战斗中途改完家长设置回来，生成器
  /// 还拿着旧配置——表现为「改了学科选择无效，仍出旧学科的题」。
  void _syncQuestionSource() {
    generator.bankBySubject = SaveStore.instance.bankBySubject;
    generator.enabledSubjects = SaveStore.instance.practiceSubjects;
  }

  /// 答对：所有会开火的植物各发一发 + 金币结算 + 连击 + 换题
  void onCorrectAnswer() {
    if (!isAwaitingAnswer) return;

    // 所有植物「同时」开火（doubleFire 奖励期间每株多射一发）
    // 扩展包 A：闪电芦苇不开火，改走 onCorrectAnswer() 钩子放电
    _mutate(() {
      final bonus = _doubleFireLeft > 0 ? 2 : 1;
      int electric = 0;
      int electricLevel = 1; // 场上最高等级的闪电芦苇（伤害按它算）
      for (final p in List.of(plants)) {
        // 扩展包 D：被冰霜僵尸冻住的植物无法行动（不开火也不触发钩子）
        if (p.isFrozen) continue;
        if (p.shoots) {
          for (int i = 0; i < bonus; i++) {
            _fire(p);
          }
        }
        // 钩子：非电击植物返回 0，零开销
        final n = p.onCorrectAnswer();
        if (n > 0) {
          electric += n;
          electricLevel = math.max(electricLevel, p.level);
        }
        // —— 扩展包 C：4 种新植物的答对行为（见下方各 _apply* 方法）——
        switch (p.kind) {
          case PlantKind.corn:
            _applyCornButter(p);
          case PlantKind.pepper:
            _tickPepper(p);
          case PlantKind.grape:
            _fireGrapes(p);
          case PlantKind.clover:
            _blowWind(p);
          // —— 扩展包 E ——
          case PlantKind.boomerang:
            _fireBoomerang(p);
          case PlantKind.thistle:
            _fireThistle(p);
          default:
            break;
        }
      }
      if (electric > 0) _zapRandom(electric, level: electricLevel);
    });
    shake.shake(6);

    final s = state.value;

    // —— v0.17.4 修复：不放置植物答题不应有战斗收益 ——
    // 连击奖励（全屏伤害）依托植物战斗，空场不触发；
    // 答对金币同样要求场上至少有一株植物（空场刷金币 = 白嫖）。
    final hasPlants = plants.isNotEmpty;

    // —— 金币公式（阶段 2）+ 连击判定（阶段 4A）——
    // v0.17.9：空场答题连击也不涨（原来只在有植物时才发金币/奖励，但连击
    // 计数仍然一路上涨，家长看到「辣椒被吃完后答题仍有收益」）。
    final rewarded = hasPlants && _combo.onCorrect();
    if (!hasPlants) _combo.reset();
    int gain = coinPerCorrect;
    if (rewarded) gain += streakBonusCoins;
    // 向日葵按各自等级给加成（升级后每株更值钱）
    gain += sunflowerBonusTotal;
    if (hasPlants) {
      economy.addCoins(gain);
    }

    // 阶段 4B：累计答对题数 + 计时复位
    SaveStore.instance.totalCorrect++;
    // v0.17.4：答对清零防乱答计数
    _wrongStreak = 0;
    _streakStartAt = null;
    _questionElapsed = 0;
    questionTimeProgress.value = 1.0;

    // 阶段 4A：统一反馈入口（音效 + 震动 + 星星粒子 + 飘字）
    final at = Vector2(size.x * 0.5, size.y * 0.86);
    Feedback.correct(at, hasPlants ? gain : 0);

    // v0.18.3：向日葵收金币特效 —— 每株在自己花盘上方冒出几枚小金币，
    // 孩子能直接看到「钱是哪株向日葵给的」
    if (hasPlants) {
      // 最多同时演 4 株（向日葵铺满时每题 20+ 枚金币会糊满屏）
      var shown = 0;
      for (final p in plants) {
        if (p.kind != PlantKind.sun || shown >= 4) continue;
        shown++;
        Feedback.coinPop(
          p.position.clone() + Vector2(0, -p.cellSize * 0.3),
          count: 3,
        );
      }
    }

    if (rewarded && hasPlants) _applyComboReward();

    _syncQuestionSource();
    final next = generator.next();
    state.value = s.copyWith(
      coins: economy.coins.value,
      combo: _combo.combo,
      correctCount: s.correctCount + 1,
      answeredCount: s.answeredCount + 1,
      question: next,
      options: generator.optionsFor(next),
      softenHint: false,
    );
  }

  /// 阶段 4B：限时超时 —— 算答错换题，但不扣心（温和处理）
  void _onQuestionTimeout() {
    if (!isAwaitingAnswer) return;
    onWrongAnswer();
  }

  /// 阶段 4A：连击奖励（模式由 ComboConfig.rewardMode 常量控制）
  void _applyComboReward() {
    Feedback.comboReward();
    switch (ComboConfig.rewardMode) {
      case ComboRewardMode.aoeDamage:
        // 全屏伤害：场上所有僵尸各扣 1 点（含击杀结算）
        // 扩展包 B：地面冲击打不到飞行中的气球
        for (final z in List.of(_actors)) {
          if (_scheduled.contains(z) || z.isFlying) continue;
          final died = z.takeDamage(1);
          if (died) _handleZombieDeath(z);
        }
      case ComboRewardMode.doubleFire:
        _doubleFireLeft = ComboConfig.doubleFireSeconds;
    }
  }

  /// 答错：不扣心、不加速、不罚金币，直接换新题 + 温和提示
  void onWrongAnswer() {
    if (!isAwaitingAnswer) return;
    final s = state.value;
    // 阶段 4A：柔和音 + 极轻震 + 灰尘粒子；连击清零
    Feedback.wrong(Vector2(size.x * 0.5, size.y * 0.86));
    _combo.reset();
    // v0.17.4：防乱答判定（见下方冷静时间逻辑）
    // 阶段 4B：记入错题本 + 本关错题列表；计时复位
    // v0.17.4：错题本已扩展支持文字题/多选题，题库题答错同样入本
    final wrongQ = s.question;
    WrongBook.add(wrongQ);
    if (!_levelWrongKeys.contains(wrongQ.key)) {
      _levelWrongKeys.add(wrongQ.key);
    }
    _wrongStreak++;
    _streakStartAt ??= DateTime.now();
    final streakElapsed =
        DateTime.now().difference(_streakStartAt!).inMilliseconds / 1000.0;
    final avgInterval = streakElapsed / _wrongStreak;
    // v0.17.4：连续答错且节奏过快（乱答/乱点）→ 进入冷静时间，锁定答题区
    if (_wrongStreak >= _lockStreakThreshold &&
        avgInterval < _lockFastInterval) {
      _answerLockLeft = _lockDurationSeconds;
      answerLockSecondsLeft.value = _lockDurationSeconds.round();
      _wrongStreak = 0;
      _streakStartAt = null;
    }
    _questionElapsed = 0;
    questionTimeProgress.value = 1.0;
    _syncQuestionSource();
    final next = generator.next();
    state.value = s.copyWith(
      combo: 0,
      answeredCount: s.answeredCount + 1,
      question: next,
      options: generator.optionsFor(next),
      softenHint: true,
      levelWrongCount: _levelWrongKeys.length,
    );
    shake.shake(3);
  }

  /// 四选一作答：点中某个选项后立即判定（答错也只是温和提示 + 换题）
  void chooseOption(int value) {
    if (!isAwaitingAnswer) return;
    // v0.17.4：冷静时间锁定中，忽略作答
    if (answerLockSecondsLeft.value > 0) return;
    // v0.17.1：多选题不走单点判定（由 ChoicePad 勾选后 confirmMultiAnswer）
    if (state.value.question.isMultiChoice) return;
    Feedback.tap(); // 阶段 4A：选项轻点
    if (value == state.value.question.answer) {
      onCorrectAnswer();
    } else {
      onWrongAnswer();
    }
  }

  /// v0.17.1：多选题确认——勾选集合与正确集合完全一致才算对
  void confirmMultiAnswer(Set<int> selection) {
    if (!isAwaitingAnswer) return;
    if (answerLockSecondsLeft.value > 0) return; // v0.17.4：冷静时间锁定中
    final correct = state.value.question.multiAnswers?.toSet() ?? <int>{};
    Feedback.tap();
    if (selection.isNotEmpty &&
        selection.length == correct.length &&
        selection.containsAll(correct)) {
      onCorrectAnswer();
    } else {
      onWrongAnswer();
    }
  }

  void _fire(Plant p) {
    final from = p.shoot();
    if (from == null) return; // 向日葵没有枪口
    // 阶段 5：子弹改走对象池（新发/复用统一由 _acquireBullet 处理）
    final b = _acquireBullet(
      from: from,
      p: p,
      limitX: grid.rightEdge + grid.cellWidth,
    );
    bullets.add(b);
    _layer.add(b);
    Feedback.shot(); // 阶段 4A：发射音效走统一入口
    // v0.18.0：枪口闪光 + 弹道光柱 —— 每种射手颜色不同，
    // 答对时一眼看出「谁在开火、打向哪一行」。
    // v0.18.1：整体弱化（原来枪口光圈太大、光柱太粗，每题都刷显得很吵）
    final shotColor = bulletColorFor(p.bulletEffect());
    Feedback.attackFx(
      FxStyle.burst,
      from,
      from,
      color: shotColor,
      secondary: Colors.white,
      width: 0.32,
      ringRadius: 14,
      life: 0.18,
    );
    // 本行最近的僵尸作为弹道终点；本行没僵尸则画到屏幕右端
    var endX = grid.rightEdge;
    for (final z in _actors) {
      if (z.isDead || _scheduled.contains(z) || z.row != p.row) continue;
      if (z.position.x > from.x && z.position.x < endX) {
        endX = z.position.x;
      }
    }
    Feedback.attackFx(
      FxStyle.column,
      from,
      Vector2(endX, from.y),
      color: shotColor,
      secondary: Colors.white,
      width: 0.55,
      life: 0.2,
    );
  }

  /// 子弹生命周期结束（飞出屏幕）：立即从逻辑列表移除，组件树回收延后
  void _removeBullet(Bullet b) {
    if (!bullets.remove(b)) return;
    _scheduleOnce(b, () => _detach(b));
  }

  // =================================================================
  // 战斗判定（只读 + 标记）
  // =================================================================
  //
  // 为什么用「线段扫掠」而不是「点是否落在框内」？
  // 子弹速度约 6 像素/帧（cellWidth × 4.2 × dt，1280 宽屏下约 23），
  // 而僵尸受击框只有约 49 像素宽。若只看某一帧的采样点，子弹可能整帧
  // 跨过判定点，出现「视觉上明明打穿了却不掉血」。
  // 因此用「本帧位移线段是否与受击框相交」来判断（bullet.lastX 为上一帧位置）。
  void _checkBulletHits() {
    for (final b in List.of(bullets)) {
      if (b.consumed) continue;
      // 本帧扫过的横向线段 [fromX, toX]
      final fromX = math.min(b.lastX, b.position.x);
      final toX = math.max(b.lastX, b.position.x);

      for (final z in _actors) {
        if (_scheduled.contains(z)) continue; // 本帧已被击杀
        if (b.row != z.row) continue; // 只打同一行
        // 扩展包 E：幽灵态 / 蹦极不吃普通子弹 → 子弹直接穿过去
        if (!z.acceptsDamage(DamageSource.normal)) continue;

        final box = z.hitBox;
        // 线段与 [box.left, box.right] 有交集 → 本帧发生过穿越
        if (toX < box.left || fromX > box.right) continue;

        // 扩展包 A：穿透弹同一只僵尸只结算一次
        if (b.isPiercing && !b.pierced.add(z)) continue;

        final died = z.takeDamage(b.damage);
        // 阶段 2：寒冰子弹命中 → 僵尸速度 ×0.5 持续 2 秒
        if (b.isFrozen) z.applySlow(2.0);
        // 扩展包 A：毒蘑菇 → 每秒 0.5 血、持续 3 秒（只刷新不叠加）
        // 扩展包 B：气球飞行中免疫地面毒
        if (b.effect == BulletEffect.poison && !z.immuneToPoison) {
          z.applyPoison(PlantInfo.poisonDps, PlantInfo.poisonSeconds);
        }
        // 命中音 + 迸溅粒子走统一入口
        Feedback.hit(b.position.clone(), b.color);
        // 需求：每次击中在僵尸头上显示伤害数字
        // 扩展包 B：护盾吸收 / 气球计数时真实扣血为 0，不飘「-0」
        if (z.lastDamageTaken > 0) {
          Feedback.damage(Vector2(z.position.x, z.topY), z.lastDamageTaken);
        }
        if (b.isPiercing) {
          // 穿透：不消亡，继续向前打下一只（飞出边界才回收）
          if (died) _handleZombieDeath(z);
          continue;
        }
        b.consumed = true; // 立刻失效，避免同一颗子弹重复结算
        _scheduleOnce(b, () {
          _detach(b);
        });
        if (died) _handleZombieDeath(z);
        break;
      }
    }
  }

  void _handleZombieDeath(Zombie z) {
    _scheduleOnce(z, () {
      if (!_actors.remove(z)) return;
      // 阶段 4A：死亡消散（小方块）走统一入口，巨人的更壮观
      Feedback.zombieDeath(z.position.clone(),
          isGiant: z.kind == ZombieKind.giant);
      // 扩展包 D：冰霜僵尸死亡 → 冻结同行最近的 1 株植物 3 秒
      if (z is FrostZombie) _freezeNearestPlant(z.row);
      _detach(z);
      _checkVictory();
    });
  }

  /// 扩展包 D：冻结 [row] 行最靠右（离僵尸最近）的一株植物 3 秒。
  /// 冻结期间植物不能开火 / 放电 / 投掷（onCorrectAnswer 里跳过）。
  void _freezeNearestPlant(int row) {
    Plant? target;
    for (final p in plants) {
      if (p.row != row || p.isFrozen) continue;
      if (target == null || p.position.x > target.position.x) target = p;
    }
    target?.applyFreeze(3);
    if (target != null) {
      Feedback.hit(target.position.clone(), const Color(0xFF9ED8F5));
    }
  }

  void _checkLeaks() {
    for (final z in _actors) {
      if (_scheduled.contains(z)) continue;
      if (grid.isLeaked(z.position.x)) {
        _handleZombieLeak(z);
      }
    }
  }

  void _handleZombieLeak(Zombie z) {
    _scheduleOnce(z, () {
      if (!_actors.remove(z)) return;
      _detach(z);
      final s = state.value;
      final hearts = (s.hearts - 1).clamp(0, maxHearts);
      state.value = s.copyWith(
        hearts: hearts,
        leakedCount: s.leakedCount + 1,
      );
      shake.shake(10);
      // 阶段 4A：扣心 = 重震 + 失败音（统一入口）
      Feedback.fail();
      if (hearts <= 0) {
        // 心被漏光：立刻收场，不用等剩下的僵尸走完
        _finish(BattleStatus.lost);
      } else if (!isTimedLevel) {
        // v0.14.3：定时模式没有「清光过关」，漏怪只扣心不判负；
        // 不限时才检查「漏过怪就不能给通关」
        _checkVictory();
      }
    });
  }

  /// 结束判定。
  ///
  /// 胜利条件：全部僵尸解决 **且** 一只都没漏过去。
  /// 只要漏过僵尸（哪怕还剩心），本次也判「失败」——防守底线被突破，
  /// 不能再给「通关」的结算（这是玩家反馈的第 3 个问题）。
  void _checkVictory() {
    if (_finished) return;
    if (isTimedLevel) return; // 定时模式撑满时限才算赢，清光不出提前过关
    if (_spawned < cfg.totalCount || _actors.isNotEmpty) return;
    if (state.value.leakedCount > 0 || state.value.hearts <= 0) {
      _finish(BattleStatus.lost);
    } else {
      _finish(BattleStatus.won);
    }
  }

  void _finish(BattleStatus result) {
    if (_finished) return;
    _finished = true;
    _status = result;
    // v0.14.2：结算瞬间冻结倒计时（并把冻结值推给 UI，顶栏 ⏱ 停住不再走）
    _frozenSecondsLeft = levelSecondsLeft;
    // 阶段 4A：过关 / 失败反馈统一走 Feedback
    if (result == BattleStatus.won) {
      Feedback.victory();
      // v0.17.3：关卡调试（试练模式）不推进存档关卡，不影响进度
      if (!SaveStore.instance.debugLevelActive) {
        // 阶段 3：过关推进存档里的「当前关卡」（杀掉 APP 重开从下一关开始）；
        // 最后一关通关后停在最后一关，结算页显示「全部通关」。
        economy.setCurrentLevel(math.min(level + 1, LevelCatalog.totalLevels));
      }
    } else {
      Feedback.fail();
    }
    state.value = state.value.copyWith(
      isAwaitingAnswer: false,
      levelSecondsLeft: _frozenSecondsLeft,
    );
  }

  /// 阶段 3：进入指定关卡（过关「下一关」/ 读档恢复都走这里）。
  /// 需求：freshStart = true（过关进入新的一关）→ 清零植物和金币、
  /// 统一发 [EconomyStore.levelStartCoins] 开局金，空场重建防线；
  /// 读档恢复当前关（freshStart = false）→ 保留存档布局与金币。
  void startLevel(int n, {bool freshStart = false}) {
    level = n.clamp(1, LevelCatalog.totalLevels);
    if (freshStart) economy.prepareNewLevel();
    // 战场还没建好（如读档早于首帧）：只记关卡号，onLoad 会按它初始化。
    // 注意不能用 isLoaded 判断——直接 await onLoad() 的场景它仍是 false。
    if (!_fieldReady) {
      _resetState();
      return;
    }
    restart(freshField: freshStart);
  }

  /// 原地重开当前关。
  /// 需求：失败重试也算「新开一局」→ 清零植物和金币再发开局金。
  void restart({bool freshField = false}) {
    if (freshField) economy.prepareNewLevel();
    _finished = false;
    _status = BattleStatus.playing;
    _spawned = 0;
    _time = 0;
    _levelElapsed = 0; // 需求：每关时长计时复位
    _frozenSecondsLeft = null; // v0.14.2：解除结算冻结，倒计时重新开始
    _nextSpawnAt = LevelConfig.firstSpawnDelay;
    _lastSpawnRow = -1;
    _bossWavesSent = 0;
    _nextBossAt = 0;
    _finalWaveSent = false;
    bossBanner.value = null;
    _bannerLeft = 0;
    _cooldownLeft = 0;
    plantCooldownProgress.value = 0;
    // 阶段 4A：重开时连击与射速奖励一并复位
    _combo.reset();
    _doubleFireLeft = 0;
    // 需求：新关卡空场开局（不种默认防线，也不恢复存档布局）；
    // 读档恢复 / 普通重开仍回到存档布局
    if (freshField) {
      _pendingSave = null;
      _freshFieldStart = true;
    } else {
      _freshFieldStart = false;
      _pendingSave = economy.layout.isEmpty ? null : List.of(economy.layout);
    }
    _buildField(size);
    _resetState();
  }

  /// 本次是否「空场开局」（新关卡清零后：不种 defaultLayout 的 5 株豌豆）
  bool _freshFieldStart = false;

  // ---------------------------------------------------------------
  // 测试辅助：只调整出生位置 / 直接结算，不改变玩法规则
  // ---------------------------------------------------------------
  /// 测试辅助：直接摆一株植物（不走金币 / 冷却）
  @visibleForTesting
  void debugAddPlantForTest(PlantKind kind, int row, int col, {int level = 1}) {
    _addPlant(kind, row, col, level: level);
  }

  /// 测试辅助：清空场上所有植物（漏怪/穿透类测试用，避免被啃食挡住）
  @visibleForTesting
  void debugClearAllPlants() {
    for (final p in List.of(plants)) {
      plants.remove(p);
      _detach(p);
    }
  }

  /// 测试辅助：清空场上植物，只保留指定种类（阶段 6 多发测试用）
  @visibleForTesting
  void debugClearPlantsExceptCactus() {
    for (final p in List.of(plants)) {
      if (p.kind == PlantKind.cactus) continue;
      plants.remove(p);
      _detach(p);
    }
  }

  @visibleForTesting
  void debugSpawnZombieForTest(int row, int col,
      {ZombieKind kind = ZombieKind.normal, Plant? bungeeTarget}) {
    final z = ZombieFactory.create(
      kind: kind,
      row: row,
      spawnPosition: Vector2(
        grid.origin.x + (col + 0.5) * grid.cellWidth,
        grid.rowCenterY(row),
      ),
      cellSize: math.min(grid.cellWidth, grid.cellHeight),
      onDeath: _handleZombieDeath,
      onLeak: _handleZombieLeak,
      // 扩展包 E：蹦极测试可以直接指定偷取目标（走 _stealPlant 真实结算）
      bungeeTargetPlant: bungeeTarget,
      onStealPlant: _stealPlant,
    );
    _actors.add(z);
    _layer.add(z);
  }

  @visibleForTesting
  void debugKillZombieForTest(Zombie z) {
    z.takeDamage(999);
    _handleZombieDeath(z);
  }

  @visibleForTesting
  void answerFromUiForTest() {
    final q = state.value.question;
    chooseOption(q.answer);
  }

  /// v0.17.4 测试辅助：慢速答错（把连击起点前移，节奏间隔远超冷静判据）
  @visibleForTesting
  void debugAnswerWrongSlowForTest() {
    onWrongAnswer();
    _streakStartAt = DateTime.now().subtract(const Duration(minutes: 1));
  }

  /// v0.17.4 测试辅助：快速答错（保持真实时间戳，连续调用即高速乱答）
  @visibleForTesting
  void debugAnswerWrongFastForTest() => onWrongAnswer();

  @visibleForTesting
  void debugMarkAllSpawned() => _spawned = cfg.totalCount;

  /// v0.18.6 测试辅助：观察巨人计划表与已登场波数
  @visibleForTesting
  int get debugBossWavesSent => _bossWavesSent;
  @visibleForTesting
  List<double> get debugBossSchedule => List.unmodifiable(_bossSchedule);
  @visibleForTesting
  int get debugSpawnedCount => _spawned;
  @visibleForTesting
  double get debugBattleTime => _time;
  @visibleForTesting
  double get debugLevelElapsed => _levelElapsed;

  /// v0.14.2 测试辅助：直接判负（模拟超时 / 心漏光），验证结算后完全冻结
  @visibleForTesting
  void debugForceLoseForTest() => _finish(BattleStatus.lost);

  /// 阶段 4A 测试辅助：手动开启射速翻倍奖励
  @visibleForTesting
  void debugGrantDoubleFireForTest() =>
      _doubleFireLeft = ComboConfig.doubleFireSeconds;

  /// 阶段 3 测试辅助：模拟撑杆僵尸推进到植物跟前，触发跳跃判定
  @visibleForTesting
  PoleVaultZombie? debugPlacePoleVaultNearPlantForTest(int row, int col) {
    final p = plantAt(row, col);
    if (p == null) return null;
    final z = PoleVaultZombie(
      row: row,
      spawnPosition: Vector2(
        p.position.x + grid.cellWidth * 0.3,
        grid.rowCenterY(row),
      ),
      cellSize: math.min(grid.cellWidth, grid.cellHeight),
      onDeath: _handleZombieDeath,
      onLeak: _handleZombieLeak,
    );
    _actors.add(z);
    _layer.add(z);
    return z;
  }

  /// 推进 n 帧（每帧调用 update，模拟真实渲染循环）
  @visibleForTesting
  void debugAdvance(int frames, {double dt = 1 / 60}) {
    for (int i = 0; i < frames; i++) {
      // v0.16.2：与真实帧一致，超过 maxFrameStep 的时长拆成多帧推进，
      // 避免测试用大步长时被 update 的截断逻辑吞掉时间。
      var left = dt;
      while (left > 1e-9) {
        final step = math.min(left, maxFrameStep);
        update(step);
        left -= step;
      }
    }
  }
}

/// ===================================================================
/// UI 可见的状态快照（不可变，配合 ValueNotifier 使用）
/// ===================================================================
@immutable
class BattleState {
  const BattleState({
    required this.level,
    required this.hearts,
    required this.coins,
    required this.combo,
    required this.correctCount,
    required this.answeredCount,
    required this.leakedCount,
    required this.question,
    required this.options,
    required this.isAwaitingAnswer,
    required this.softenHint,
    required this.levelWrongCount,
    required this.levelSecondsLeft, // 需求：每关剩余秒数（-1 = 不限时）
  });

  factory BattleState.initial() => const BattleState(
        level: 1,
        hearts: KousuanBattleGame.maxHearts,
        coins: 0,
        combo: 0,
        correctCount: 0,
        answeredCount: 0,
        leakedCount: 0,
        question: Question(7, 5, Op.add, 12),
        options: <int>[10, 12, 13, 15],
        isAwaitingAnswer: false,
        softenHint: false,
        levelWrongCount: 0,
        levelSecondsLeft: -1,
      );

  final int level;
  final int hearts;
  final int coins;
  final int combo;
  final int correctCount;
  final int answeredCount;
  final int leakedCount;
  final Question question;

  /// 四选一选项（已打乱，含正确答案）
  final List<int> options;
  final bool isAwaitingAnswer;
  final bool softenHint;

  /// 阶段 4B：本关答错的题数（结算页「再练一练」用）
  final int levelWrongCount;

  /// 需求：每关剩余秒数（-1 = 不限时）
  final int levelSecondsLeft;

  int get correctRate =>
      answeredCount == 0 ? 0 : ((correctCount / answeredCount) * 100).round();

  BattleState copyWith({
    int? level,
    int? hearts,
    int? coins,
    int? combo,
    int? correctCount,
    int? answeredCount,
    int? leakedCount,
    Question? question,
    List<int>? options,
    bool? isAwaitingAnswer,
    bool? softenHint,
    int? levelWrongCount,
    int? levelSecondsLeft,
  }) {
    return BattleState(
      level: level ?? this.level,
      hearts: hearts ?? this.hearts,
      coins: coins ?? this.coins,
      combo: combo ?? this.combo,
      correctCount: correctCount ?? this.correctCount,
      answeredCount: answeredCount ?? this.answeredCount,
      leakedCount: leakedCount ?? this.leakedCount,
      question: question ?? this.question,
      options: options ?? this.options,
      isAwaitingAnswer: isAwaitingAnswer ?? this.isAwaitingAnswer,
      softenHint: softenHint ?? this.softenHint,
      levelWrongCount: levelWrongCount ?? this.levelWrongCount,
      levelSecondsLeft: levelSecondsLeft ?? this.levelSecondsLeft,
    );
  }
}
