import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart' hide Feedback;

import '../data/save.dart'; // 需求 5：难度系数
import 'feedback.dart'; // 扩展包 D：盾牌破碎粒子
import 'plant.dart'; // 扩展包 E：蹦极僵尸要引用 Plant 类型（不互相引用内部实现）

/// ===================================================================
/// 阶段 3：僵尸模块（基类 + 四种子类）
/// ===================================================================
///
/// · 🧟      普通僵尸   血 3   速度 1
/// · 🧟‍♂️     路障僵尸   血 6   速度 1（多一顶路障帽子）
/// · 🧟‍♀️     撑杆僵尸   血 4   速度 1.8，遇到第一株植物直接跳过去
/// · 👑      巨人僵尸   血 30  速度 0.6（BOSS，每 5 关出 1 只）
///
/// 公共行为集中在基类：头顶细血条、受击闪白、走路摇摆、寒冰减速；
/// 外观差异由子类覆写 [drawAccessory] 实现，行为差异由 [canVault] 等开关控制。

/// 扩展包 B：新增 bucket（铁桶）/ newspaper（报纸）/ balloon（气球）/ wizard（巫师）
/// 扩展包 D：新增 runner（疾跑）/ shield（盾牌）/ frost（冰霜）/ spider（蜘蛛）
enum ZombieKind {
  normal,
  cone,
  poleVault,
  giant,
  bucket,
  newspaper,
  balloon,
  wizard,
  runner, // 🏃 疾跑：极快，不啃食，被命中减速 50% 1 秒
  shield, // 🛡️ 盾牌：正面减伤，吸收满 4 点破碎
  frost, // 🧊 冰霜：死亡冻结同行最近植物 3 秒
  spider, // 🕷️ 蜘蛛：爬过高坚果，不啃防御植物
  // —— 扩展包 E：4 种「新机制型」僵尸（机制与 B/D 全不重复）——
  catapult, // 🚗 投石车：停在最右侧，每 6 秒砸同行最靠左的植物
  digger, // 🧟‍♂️ 挖掘：从第 4 列钻出，钻出期间不可被攻击
  ghost, // 👻 幽灵：周期性进入幽灵态，免疫普通伤害
  bungee, // 🎪 蹦极：从天而降偷走一株植物
}

/// 扩展包 E：伤害来源。幽灵态只免疫普通系伤害（闪电无视），
/// 蹦极只吃追踪弹（导向蓟）与闪电。
enum DamageSource { normal, poison, lightning, homing, splash }

class ZombieConfig {
  const ZombieConfig({
    required this.hp,
    required this.speed,
    required this.scale,
    required this.tint,
    this.accessory,
  });

  final int hp;
  final double speed; // 速度系数（乘基准速度）
  final double scale; // 体型缩放
  final Color tint;
  final String? accessory; // 子类装饰：cone / pole / crown

  /// 同款配置的派生副本（图鉴等场景要「关血条 / 调体型」时用）
  ZombieConfig copyWith({int? hp, double? speed, double? scale, Color? tint}) =>
      ZombieConfig(
        hp: hp ?? this.hp,
        speed: speed ?? this.speed,
        scale: scale ?? this.scale,
        tint: tint ?? this.tint,
        accessory: accessory,
      );

  // 阶段 6：血量全面 ×2（对齐双倍题量，难度曲线保持平缓）
  static const normal = ZombieConfig(
    hp: 6,
    speed: 1,
    scale: 1,
    tint: Color(0xFF9BB58F),
  );
  static const cone = ZombieConfig(
    hp: 12,
    speed: 1,
    scale: 1.05,
    tint: Color(0xFF93AC87),
    accessory: 'cone',
  );
  static const poleVault = ZombieConfig(
    hp: 8,
    speed: 1.8,
    scale: 1,
    tint: Color(0xFFA8B890),
    accessory: 'pole',
  );
  static const giant = ZombieConfig(
    hp: 60,
    speed: 0.6,
    scale: 1.6,
    tint: Color(0xFF87986F),
    accessory: 'crown',
  );

  // —— 扩展包 B：新僵尸 ——
  // 血量沿用阶段 6 的「原始数值 ×2」口径（10/5/3/6 → 20/10/6/12），
  // 与普通 6、路障 12 同一把尺子，否则铁桶会比路障还脆。
  /// 🪣 铁桶：血厚、微慢，纯肉盾
  static const bucket = ZombieConfig(
    hp: 20,
    speed: 0.9,
    scale: 1.02,
    tint: Color(0xFF9CAF92),
    accessory: 'bucket',
  );

  /// 📰 报纸：残血后暴走（速度由子类动态提供）
  static const newspaper = ZombieConfig(
    hp: 10,
    speed: 1,
    scale: 1,
    tint: Color(0xFFB0BC9A),
    accessory: 'newspaper',
  );

  /// 🎈 气球：飞行不啃食，3 次命中破裂落地
  static const balloon = ZombieConfig(
    hp: 6,
    speed: 1.2,
    scale: 1,
    tint: Color(0xFFA9C1A0),
    accessory: 'balloon',
  );

  /// 按种类取配置（图鉴 / 调试用）
  // —— 扩展包 E：新僵尸（血量沿用「原始数值」直接作为最终值，与 D 同口径）——
  /// 🚗 投石车：血厚走得极慢，永远停在右侧原地砸植物
  static const catapult = ZombieConfig(
    hp: 6,
    speed: 0.7,
    scale: 1.12,
    tint: Color(0xFF9B8E76),
    accessory: 'catapult',
  );

  /// 🧟‍♂️ 挖掘：从地下钻出，越过了前几列防线
  static const digger = ZombieConfig(
    hp: 5,
    speed: 1,
    scale: 1,
    tint: Color(0xFF8F7B5E),
    accessory: 'digger',
  );

  /// 👻 幽灵：飘忽，周期性免伤
  static const ghost = ZombieConfig(
    hp: 4,
    speed: 1,
    scale: 1,
    tint: Color(0xFFBFC9D8),
    accessory: 'ghost',
  );

  /// 🎪 蹦极：轻脆，从天而降偷植物
  static const bungee = ZombieConfig(
    hp: 3,
    speed: 2,
    scale: 1,
    tint: Color(0xFF9C86B8),
    accessory: 'bungee',
  );

  static ZombieConfig of(ZombieKind kind) => switch (kind) {
        ZombieKind.normal => normal,
        ZombieKind.cone => cone,
        ZombieKind.poleVault => poleVault,
        ZombieKind.giant => giant,
        ZombieKind.bucket => bucket,
        ZombieKind.newspaper => newspaper,
        ZombieKind.balloon => balloon,
        ZombieKind.wizard => wizard,
        ZombieKind.runner => _RunnerConfig.cfg,
        ZombieKind.shield => _ShieldConfig.cfg,
        ZombieKind.frost => _FrostConfig.cfg,
        ZombieKind.spider => _SpiderConfig.cfg,
        ZombieKind.catapult => catapult,
        ZombieKind.digger => digger,
        ZombieKind.ghost => ghost,
        ZombieKind.bungee => bungee,
      };

  /// 🧙 巫师：慢、给同伴上盾
  static const wizard = ZombieConfig(
    hp: 12,
    speed: 0.8,
    scale: 1.04,
    tint: Color(0xFF9E9AC8),
    accessory: 'wizard',
  );
}

/// ===================================================================
/// 僵尸基类
/// ===================================================================
abstract class Zombie extends PositionComponent {
  Zombie({
    required this.kind,
    required this.row,
    required Vector2 spawnPosition,
    required double cellSize,
    this.config = ZombieConfig.normal,
    this.baseSpeed = 1.0,
    required this.onDeath,
    required this.onLeak,
    this.showBar = true,
  })  : _maxHp = config.hp * SaveStore.instance.zombieHpMul,
        super(
          position: spawnPosition.clone(),
          size: Vector2(cellSize * 0.9, cellSize * 1.05),
          anchor: Anchor.center,
          priority: 20,
        );

  final ZombieKind kind;

  /// 扩展包 E：改回可变 —— 大蒜会把啃它的僵尸换到相邻行
  int row;
  final ZombieConfig config;
  final double baseSpeed;

  final void Function(Zombie zombie) onDeath;
  final void Function(Zombie zombie) onLeak;

  /// 是否画头顶血条（图鉴预览里关掉，避免卡片上方多一条空血条）
  bool showBar;

  /// 基准速度：每秒跨过的格子比例（0.32 格/秒 ≈ 慢悠悠地走）
  static const double cellsPerSecond = 0.32;

  double _maxHp;
  late double _hp = _maxHp;
  double _hitFlash = 0;
  double _walkPhase = math.Random().nextDouble() * math.pi * 2;
  bool _dead = false;

  /// 扩展包 B：护盾（巫师施加）。只吸收伤害，不叠加、只刷新。
  double _shield = 0;
  bool get hasShield => _shield > 0;
  double get shieldLeft => _shield;

  /// 护盾值：取较大者 = 只刷新不叠加
  void applyShield(double amount) {
    if (_dead) return;
    _shield = math.max(_shield, amount);
  }

  /// 最近一次受击真正扣掉的血量（护盾吸收后），供飘字显示
  double lastDamageTaken = 0;

  /// 被寒冰子弹减速的剩余时间（阶段 2）
  double _slowTimer = 0;

  // —— 扩展包 A：中毒 ——
  /// 中毒剩余时间（秒）。命中只刷新时间、不叠加伤害。
  double _poisonTimer = 0;
  double _poisonDps = 0;
  bool get isPoisoned => _poisonTimer > 0;

  /// 添加中毒：只刷新持续时间与每秒伤害（不叠加层数）
  void applyPoison(double dps, double seconds) {
    if (_dead) return;
    _poisonDps = dps;
    _poisonTimer = math.max(_poisonTimer, seconds);
  }

  // —— 阶段 3：撑杆跳 ——
  /// 是否具备撑杆跳能力（只有撑杆僵尸 true）
  bool get canVault => false;
  bool _vaulted = false;
  bool get hasVaulted => _vaulted;

  // —— 扩展包 C：玉米投手定身 ——
  double _stunTimer = 0;
  bool get isStunned => _stunTimer > 0;

  /// 飞行僵尸免疫定身（气球飘在空中，黄油够不着）
  bool get canBeStunned => !isFlying;

  /// 定身时长倍率（疾跑速度太快，只吃到一半定身时间）
  double get stunMul => 1.0;

  /// 定身指定秒数（重复定身只刷新时间）
  void applyStun(double seconds) {
    if (_dead || !canBeStunned) return;
    _stunTimer = math.max(_stunTimer, seconds * stunMul);
  }

  // —— 扩展包 D：疾跑 / 蜘蛛的行为开关 ——
  /// 是否永不啃食（疾跑直接冲线扣心；气球飞行中另行处理）
  bool get neverChews => false;

  /// 是否会爬过防御型植物（只有蜘蛛 true）
  bool get climbsDefenses => false;

  /// 爬行剩余时间与目标位置（由主控启动，update 里推进）
  double climbT = 0;
  double? climbTargetX;
  bool get isClimbing => climbT > 0;

  /// 启动爬行：从当前位置快速平移越过防御植物
  void startClimb(double targetX) {
    if (!climbsDefenses || isClimbing || _dead) return;
    climbTargetX = targetX;
    climbT = 0.8;
  }

  /// 是否正在腾空（跳跃动画进行中）
  bool get isVaulting => _vaultT > 0;
  static const double vaultDuration = 0.5;
  double? _vaultTargetX;
  double _vaultFromX = 0;
  double _vaultT = 0;
  double _hop = 0; // 跳跃时向上的位移

  double get hp => _hp;
  bool get isDead => _dead;

  /// 血条比例：气球在飞行阶段覆写为「剩余气球次数」的进度
  double get hpRatio => (_hp / _maxHp).clamp(0.0, 1.0);

  /// 当前移动速度系数：报纸暴走 / 气球落地会动态改变
  double get speedValue => neverWalks ? 0 : config.speed;

  /// 是否飞行单位（气球未破裂）：不啃植物、免疫地面毒、地面 AoE
  bool get isFlying => false;

  /// 扩展包 E：是否处于「幽灵态」（幽灵僵尸周期性免伤，其余僵尸恒 false）
  bool get isGhostState => false;

  /// 是否永不移动（投石车：停在原地砸植物）
  bool get neverWalks => false;

  /// 扩展包 E：是否正在钻出地面（挖掘僵尸 0.8 秒，期间不可被攻击）
  bool get isEmerging => false;

  /// 是否免疫中毒（地面毒孢子打不到天上；幽灵态期间也免疫）
  bool get immuneToPoison => isFlying || isGhostState;

  /// 扩展包 B：受击前拦截。返回 true = 本次伤害已被子类接管（气球按次数计）。
  bool interceptDamage(double dmg) => false;

  /// 子类重置生命（气球破裂落地：血 2、上限 2）
  void resetHealth(double hp, {double? maxHp}) {
    _maxHp = maxHp ?? _maxHp;
    _hp = hp;
  }

  /// 扩展包 A：被植物挡住（正在啃食）→ 本帧不前进
  bool chewHold = false;

  /// 当前速度（像素/秒）
  double get pixelsPerSecond {
    final slow = _slowTimer > 0 ? 0.5 : 1.0;
    // 需求 5：家长可调移速系数（默认 1.0）
    final mul = SaveStore.instance.zombieSpeedMul;
    return baseSpeed * speedValue * cellsPerSecond * size.x * slow * mul;
  }

  /// 头顶 y 坐标（扩展包 A：伤害飘字从头顶冒出）
  double get topY => position.y - size.y * 0.42 - hoverOffset;

  /// 扩展包 B：离地高度（气球飞行时抬高，落地为 0）
  double get hoverOffset => 0;

  /// 命中判定矩形（略窄于视觉，手感更宽松）
  Rect get hitBox => Rect.fromCenter(
        center: Offset(position.x, position.y),
        width: size.x * 0.62,
        height: size.y * 0.8,
      );

  /// 扩展包 E：本次伤害是否被接受（幽灵态免普通伤害 / 蹦极只吃电击追踪）
  bool acceptsDamage(DamageSource source) {
    if (isEmerging) return false; // 挖掘僵尸钻出期间不可被攻击
    if (isGhostState) return source == DamageSource.lightning;
    if (kind == ZombieKind.bungee) {
      return source == DamageSource.lightning || source == DamageSource.homing;
    }
    return true;
  }

  /// 受击：返回是否致死（[source] 供幽灵态 / 蹦极的免伤判定）
  bool takeDamage(double dmg, {DamageSource source = DamageSource.normal}) {
    if (_dead) return false;
    if (!acceptsDamage(source)) {
      lastDamageTaken = 0;
      return false; // 免疫：不掉血不闪白
    }
    _hitFlash = 1;
    // 扩展包 B：气球先吃掉这一击（按次数计数，不扣血）
    if (interceptDamage(dmg)) {
      lastDamageTaken = 0;
      return false;
    }
    // 扩展包 B：护盾优先吸收（巫师上的盾）
    final absorbed = math.min(_shield, dmg);
    _shield -= absorbed;
    final real = dmg - absorbed;
    lastDamageTaken = real;
    _hp -= real;
    if (_hp <= 0) {
      _hp = 0;
      _dead = true;
      return true;
    }
    return false;
  }

  /// 寒冰减速
  void applySlow(double seconds) {
    _slowTimer = math.max(_slowTimer, seconds);
  }

  /// ★ 撑杆跳：从当前位置跳到 [targetX]（植物左侧一格）。
  /// 跳跃期间不走普通步速，带一个向上的抛物线。
  void startVault(double targetX) {
    if (!canVault || _vaulted || _dead) return;
    _vaulted = true;
    _vaultTargetX = targetX;
    _vaultFromX = position.x;
    _vaultT = vaultDuration;
  }

  @override
  void update(double dt) {
    if (_dead) return;
    // 扩展包 A：中毒持续掉血（每帧按 dps × dt 扣，不产生新对象）
    // 扩展包 E：幽灵态期间毒素无效（血不掉，毒照样随时间过期）
    if (_poisonTimer > 0 && !isGhostState) {
      _poisonTimer = math.max(0, _poisonTimer - dt);
      _hp -= _poisonDps * dt;
      if (_hp <= 0) {
        _hp = 0;
        if (!_dead) {
          _dead = true;
          onDeath(this);
        }
        return;
      }
    }
    if (_slowTimer > 0) _slowTimer -= dt;
    _walkPhase += dt * 6;
    if (_hitFlash > 0) _hitFlash = math.max(0, _hitFlash - dt * 4);

    // —— 撑杆跳动画：横向插值 + 竖直抛物线 ——
    // 注意：必须排在 chewHold 之前，否则跳在半空会被"啃食停步"打断
    if (isVaulting) {
      _vaultT = math.max(0, _vaultT - dt);
      final t = 1 - _vaultT / vaultDuration;
      position.x = _vaultFromX + (_vaultTargetX! - _vaultFromX) * _easeOut(t);
      _hop = math.sin(t * math.pi) * size.y * 0.45;
      if (_vaultT <= 0) {
        _hop = 0;
        _vaultTargetX = null;
      }
      return; // 跳跃期间不做普通行走
    }

    // 扩展包 C：被黄油定身 → 停在原地（眩晕圈由 render 画出）
    if (isStunned) {
      _stunTimer = math.max(0, _stunTimer - dt);
      if (isStunned) return;
    }

    // —— 扩展包 D：蜘蛛爬行：快速平移越过防御植物，忽略啃食 ——
    if (isClimbing) {
      climbT = math.max(0, climbT - dt);
      if (climbTargetX != null) {
        position.x -= (pixelsPerSecond * 2.5) * dt;
        if (position.x <= climbTargetX!) {
          position.x = climbTargetX!;
          climbTargetX = null;
          climbT = 0;
        }
      }
      if (climbT <= 0) climbTargetX = null;
      return; // 爬行期间不啃食、不走普通步速
    }

    // 扩展包 A：正在啃植物 → 停在原地（啃食计时由战场统一结算）
    if (chewHold) return;

    position.x -= pixelsPerSecond * dt;
  }

  /// 先快后慢的缓动，跳得更有「蹬地—落地」的感觉
  double _easeOut(double t) => 1 - (1 - t) * (1 - t);

  @override
  void render(Canvas canvas) {
    final w = size.x;
    final h = size.y;
    final s = w * config.scale;

    canvas.save();
    canvas.translate(size.x / 2, size.y / 2);
    canvas.translate(0, -_hop - hoverOffset); // 撑杆跳的腾空 / 气球升空
    // 扩展包 D：蜘蛛爬过防御植物时整体变半透明
    if (isClimbing) {
      canvas.saveLayer(
        Rect.fromCenter(
            center: Offset.zero, width: size.x * 2, height: size.y * 2),
        Paint()..color = Colors.white.withOpacity(0.55),
      );
    }
    // 阶段 5：idle 呼吸动画（缩放 0.98~1.02，与步伐节奏错开）
    canvas.scale(1 + math.sin(_walkPhase * 0.7) * 0.02);

    // 阴影（跳跃时影子留在地面且变小）
    final shadowScale = 1 - _hop / (size.y * 0.9);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, h * 0.4),
        width: s * 0.6 * shadowScale,
        height: s * 0.18 * shadowScale,
      ),
      Paint()..color = Colors.black.withOpacity(0.14),
    );

    // 扩展包 B：护盾光圈（巫师施加，任何僵尸都可能带着）
    if (_shield > 0) {
      final glow = Paint()
        ..color = const Color(0xFF6EC8FF).withOpacity(0.22)
        ..style = PaintingStyle.fill;
      final ring = Paint()
        ..color = const Color(0xFF6EC8FF).withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.035;
      final pulse = 1 + math.sin(_walkPhase * 1.4) * 0.04;
      final oval = Rect.fromCenter(
        center: Offset(0, -h * 0.06),
        width: s * 0.62 * pulse,
        height: h * 0.72 * pulse,
      );
      canvas.drawOval(oval, glow);
      canvas.drawOval(oval, ring);
    }

    // 走路时身体轻微摇摆
    final bob = math.sin(_walkPhase) * s * 0.02;
    canvas.rotate(math.sin(_walkPhase * 0.5) * 0.05);
    canvas.translate(0, bob);

    final skin = config.tint;
    final flash = Paint()..color = Colors.white.withOpacity(_hitFlash * 0.85);
    final bodyPaint = Paint()..color = skin;

    // 腿
    final legPaint = Paint()
      ..color = const Color(0xFF54606B)
      ..strokeWidth = s * 0.09
      ..strokeCap = StrokeCap.round;
    final legSwing = math.sin(_walkPhase) * s * 0.06;
    canvas.drawLine(Offset(-s * 0.08, h * 0.06),
        Offset(-s * 0.1 - legSwing, h * 0.34), legPaint);
    canvas.drawLine(Offset(s * 0.08, h * 0.06),
        Offset(s * 0.12 + legSwing, h * 0.34), legPaint);

    // 身体（破烂衣服）
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset(0, -h * 0.02), width: s * 0.42, height: h * 0.5),
      Radius.circular(s * 0.1),
    );
    canvas.drawRRect(bodyRect, Paint()..color = const Color(0xFF6B8EA8));
    canvas.drawRRect(bodyRect, flash);

    // 手臂（前伸）
    final armPaint = Paint()
      ..color = skin
      ..strokeWidth = s * 0.085
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        Offset(-s * 0.2, -h * 0.12), Offset(-s * 0.44, -h * 0.05), armPaint);

    // 头
    final headC = Offset(0, -h * 0.3);
    canvas.drawCircle(headC, s * 0.21, bodyPaint);
    canvas.drawCircle(headC, s * 0.21, flash);

    // 眼睛（有神但呆）
    canvas.drawCircle(headC.translate(-s * 0.07, -s * 0.02), s * 0.045,
        Paint()..color = Colors.white);
    canvas.drawCircle(headC.translate(s * 0.06, -s * 0.02), s * 0.045,
        Paint()..color = Colors.white);
    canvas.drawCircle(headC.translate(-s * 0.08, -s * 0.02), s * 0.022,
        Paint()..color = const Color(0xFF2B2B2B));
    canvas.drawCircle(headC.translate(s * 0.05, -s * 0.02), s * 0.022,
        Paint()..color = const Color(0xFF2B2B2B));

    // 嘴巴（一点点牙）
    canvas.drawRect(
      Rect.fromCenter(
          center: headC.translate(0, s * 0.1),
          width: s * 0.12,
          height: s * 0.035),
      Paint()..color = const Color(0xFF3B3B3B),
    );

    // 子类专属装饰（路障帽 / 撑杆 / 王冠）
    drawAccessory(canvas, s, headC);

    // 扩展包 D：爬行半透明结束（先于眩晕圈，眩晕圈要实色显示）
    if (isClimbing) canvas.restore();

    // 扩展包 C：被玉米黄油定身 → 头顶黄色眩晕圈（旋转的虚线环 + 小星星）
    if (isStunned) {
      final ringR = s * 0.26;
      final ringC = headC.translate(0, -s * 0.42);
      final ringPaint = Paint()
        ..color = const Color(0xFFFFD24A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.035;
      // 六段旋转虚线
      for (int i = 0; i < 6; i++) {
        final a0 = _walkPhase * 1.6 + i * math.pi / 3;
        canvas.drawArc(
          Rect.fromCenter(center: ringC, width: ringR * 2, height: ringR * 1.2),
          a0,
          math.pi / 5,
          false,
          ringPaint,
        );
      }
      // 中间一颗小星（代表「晕」）
      canvas.drawCircle(
          ringC, s * 0.05, Paint()..color = const Color(0xFFFFC93C));
    }

    // 扩展包 A：中毒时头顶飘绿色小气泡（只刷新时长，不叠加）
    if (_poisonTimer > 0) {
      final bubble = Paint()..color = const Color(0xFF7ED957).withOpacity(0.85);
      for (int i = 0; i < 3; i++) {
        final t = (_walkPhase * 0.12 + i * 0.33) % 1.0;
        canvas.drawCircle(
          headC.translate(s * (0.16 + 0.07 * i), -s * (0.26 + 0.34 * t)),
          s * (0.05 - 0.011 * i),
          bubble,
        );
      }
    }

    canvas.restore();

    // 头顶细血条（不随跳跃抬起太多，跟身体走即可）
    if (showBar && (showBarAlways || hpRatio < 1)) {
      final barW = s * 0.5;
      final barH = math.max(4.0, s * 0.05);
      final top = -h * 0.5 - barH * 1.6 - _hop - hoverOffset;
      final rect = Rect.fromLTWH(-barW / 2, top, barW, barH);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(barH)),
        Paint()..color = Colors.black.withOpacity(0.28),
      );
      final ratio = hpRatio;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.left, rect.top, barW * ratio, barH),
          Radius.circular(barH),
        ),
        Paint()
          ..color =
              ratio > 0.5 ? const Color(0xFF63D65F) : const Color(0xFFFFB13B),
      );
    }
  }

  /// 子类装饰绘制；默认无装饰
  void drawAccessory(Canvas canvas, double s, Offset headC) {}

  /// 满血时是否也显示血条（巨人常显，提示「这是 BOSS」）
  bool get showBarAlways => false;
}

/// 🧟 普通僵尸
class NormalZombie extends Zombie {
  NormalZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.normal, config: ZombieConfig.normal);
}

/// 🧟‍♂️ 路障僵尸：头顶橙色路障，血更厚
class ConeZombie extends Zombie {
  ConeZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.cone, config: ZombieConfig.cone);

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    final path = Path()
      ..moveTo(headC.dx - s * 0.16, headC.dy - s * 0.15)
      ..lineTo(headC.dx, headC.dy - s * 0.5)
      ..lineTo(headC.dx + s * 0.16, headC.dy - s * 0.15)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFF8A3C));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFD96B22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03,
    );
    // 路障上的白色反光条
    canvas.drawLine(
      Offset(headC.dx - s * 0.1, headC.dy - s * 0.26),
      Offset(headC.dx + s * 0.1, headC.dy - s * 0.26),
      Paint()
        ..color = Colors.white
        ..strokeWidth = s * 0.035,
    );
  }
}

/// 🧟‍♀️ 撑杆僵尸：跑得快，遇到第一株植物直接跳过去
class PoleVaultZombie extends Zombie {
  PoleVaultZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.poleVault, config: ZombieConfig.poleVault);

  @override
  bool get canVault => true;

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 跳过植物后撑杆丢弃
    if (hasVaulted) return;
    final pole = Paint()
      ..color = const Color(0xFF8A6A3B)
      ..strokeWidth = s * 0.05
      ..strokeCap = StrokeCap.round;
    // 斜握在身前的撑杆
    canvas.drawLine(
      Offset(-s * 0.5, headC.dy + s * 0.32),
      Offset(-s * 0.05, headC.dy - s * 0.34),
      pole,
    );
  }
}

/// 👑 巨人僵尸（BOSS）：又大又慢，血 30
class GiantZombie extends Zombie {
  GiantZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.giant, config: ZombieConfig.giant);

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 金色王冠
    final cy = headC.dy - s * 0.3;
    final path = Path()
      ..moveTo(headC.dx - s * 0.15, cy)
      ..lineTo(headC.dx - s * 0.15, cy - s * 0.1)
      ..lineTo(headC.dx - s * 0.06, cy - s * 0.04)
      ..lineTo(headC.dx, cy - s * 0.13)
      ..lineTo(headC.dx + s * 0.06, cy - s * 0.04)
      ..lineTo(headC.dx + s * 0.15, cy - s * 0.1)
      ..lineTo(headC.dx + s * 0.15, cy)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFC93C));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFD9A21B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.025,
    );
  }

  @override
  bool get showBarAlways => true;
}

/// 🪣 铁桶僵尸（扩展包 B）：血最厚，铁桶随剩余血量出裂纹，半血脱落
class BucketZombie extends Zombie {
  BucketZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.bucket, config: ZombieConfig.bucket);

  /// 桶是否还在：血量掉到一半以下一次性脱落（不可逆）
  bool get bucketOn => hpRatio > 0.5;

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    if (!bucketOn) {
      // 桶掉了：头顶一道疤，告诉玩家「这货已经卸甲」
      canvas.drawLine(
        headC.translate(-s * 0.1, -s * 0.1),
        headC.translate(s * 0.06, s * 0.02),
        Paint()
          ..color = const Color(0xFF6E5A4A)
          ..strokeWidth = s * 0.035
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    // 铁桶：上宽下窄的梯形
    final top = headC.dy - s * 0.36;
    final bot = headC.dy - s * 0.06;
    final path = Path()
      ..moveTo(headC.dx - s * 0.2, top)
      ..lineTo(headC.dx + s * 0.2, top)
      ..lineTo(headC.dx + s * 0.16, bot)
      ..lineTo(headC.dx - s * 0.16, bot)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFB7BFC6));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF7C868F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.028,
    );
    // 桶箍 + 高光
    canvas.drawLine(
      Offset(headC.dx - s * 0.19, top + s * 0.075),
      Offset(headC.dx + s * 0.19, top + s * 0.075),
      Paint()
        ..color = const Color(0xFFDFE6EC)
        ..strokeWidth = s * 0.03,
    );
    canvas.drawLine(
      Offset(headC.dx - s * 0.1, top + s * 0.02),
      Offset(headC.dx - s * 0.1, bot - s * 0.06),
      Paint()
        ..color = Colors.white.withOpacity(0.55)
        ..strokeWidth = s * 0.03,
    );
    // 裂纹：血量 <75% 一道、<60% 两道
    final crack = Paint()
      ..color = const Color(0xFF5C666E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.022;
    if (hpRatio < 0.75) {
      canvas.drawPath(
        Path()
          ..moveTo(headC.dx + s * 0.04, top + s * 0.01)
          ..lineTo(headC.dx + s * 0.1, top + s * 0.07)
          ..lineTo(headC.dx + s * 0.05, top + s * 0.11)
          ..lineTo(headC.dx + s * 0.09, top + s * 0.17),
        crack,
      );
    }
    if (hpRatio < 0.6) {
      canvas.drawPath(
        Path()
          ..moveTo(headC.dx - s * 0.13, top + s * 0.04)
          ..lineTo(headC.dx - s * 0.07, top + s * 0.1)
          ..lineTo(headC.dx - s * 0.12, top + s * 0.16),
        crack,
      );
    }
  }
}

/// 📰 报纸僵尸（扩展包 B）：报纸挡脸慢走，掉到半血暴走（不可逆）
class NewspaperZombie extends Zombie {
  NewspaperZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.newspaper, config: ZombieConfig.newspaper);

  bool _enraged = false;
  bool get enraged => _enraged;

  /// 暴走：1.8 倍速（原始 speed 为 1）
  @override
  double get speedValue => _enraged ? 1.8 : 1.0;

  @override
  void update(double dt) {
    // 掉到半血 → 报纸被打烂 → 暴走，之后不再回头
    if (!_enraged && hpRatio <= 0.5) _enraged = true;
    super.update(dt);
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    if (!_enraged) {
      // 报纸：两手举在脸前，遮住半张脸
      final rect = Rect.fromCenter(
        center: headC.translate(s * 0.01, s * 0.03),
        width: s * 0.34,
        height: s * 0.30,
      );
      canvas.drawRect(rect, Paint()..color = const Color(0xFFF3F0E4));
      canvas.drawRect(
        rect,
        Paint()
          ..color = const Color(0xFFB9B4A2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.02,
      );
      // 报纸上的「铅字行」
      final line = Paint()
        ..color = const Color(0xFF9A9585)
        ..strokeWidth = s * 0.016;
      for (int i = 0; i < 3; i++) {
        final y = rect.top + s * 0.06 + i * s * 0.07;
        canvas.drawLine(Offset(rect.left + s * 0.03, y),
            Offset(rect.right - s * 0.05, y), line);
      }
      return;
    }
    // 暴走：红眼 + 头顶怒气符号
    final eye = Paint()..color = const Color(0xFFE0402E);
    canvas.drawCircle(headC.translate(-s * 0.07, -s * 0.02), s * 0.05, eye);
    canvas.drawCircle(headC.translate(s * 0.06, -s * 0.02), s * 0.05, eye);
    final anger = Paint()
      ..color = const Color(0xFFE0402E)
      ..strokeWidth = s * 0.026
      ..strokeCap = StrokeCap.round;
    final ay = headC.dy - s * 0.46;
    canvas.drawLine(Offset(headC.dx - s * 0.09, ay - s * 0.05),
        Offset(headC.dx - s * 0.02, ay), anger);
    canvas.drawLine(Offset(headC.dx - s * 0.02, ay),
        Offset(headC.dx - s * 0.09, ay + s * 0.05), anger);
  }
}

/// 🎈 气球僵尸（扩展包 B）：飞行、不啃植物，3 次命中破球落地
class BalloonZombie extends Zombie {
  BalloonZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.balloon, config: ZombieConfig.balloon);

  static const int hitsToPop = 3;
  int _hits = 0;
  bool _landed = false;
  double _drop = 1; // 1 = 悬空高度，0 = 已落地

  bool get landed => _landed;
  int get hitsLeft => (hitsToPop - _hits).clamp(0, hitsToPop);

  @override
  bool get isFlying => !_landed;

  /// 飞行高度：约 0.22 个身高，落地时平滑下降
  @override
  double get hoverOffset => _drop * size.y * 0.22;

  /// 飞行阶段血条 = 剩余气球次数
  @override
  double get hpRatio => _landed ? super.hpRatio : hitsLeft / hitsToPop;

  /// 落地后变普通速度（原始 1.0）
  @override
  double get speedValue => _landed ? 1.0 : 1.2;

  /// 气球阶段吃掉所有伤害，只累计次数；第 3 次破球落地
  @override
  bool interceptDamage(double dmg) {
    if (_landed) return false;
    _hits++;
    if (_hits >= hitsToPop) {
      _landed = true;
      resetHealth(2); // 落地血 1 × 阶段 6 的 ×2 口径
    }
    return true;
  }

  @override
  void update(double dt) {
    if (_landed && _drop > 0) _drop = math.max(0, _drop - dt * 4);
    super.update(dt);
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    if (_landed) return; // 破球后没有气球
    final c = headC.translate(s * 0.02, -s * 0.55);
    canvas.drawOval(
      Rect.fromCenter(center: c, width: s * 0.3, height: s * 0.36),
      Paint()..color = const Color(0xFFE8574C),
    );
    canvas.drawOval(
      Rect.fromCenter(center: c, width: s * 0.3, height: s * 0.36),
      Paint()
        ..color = const Color(0xFFB93A31)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.02,
    );
    // 高光 + 系绳
    canvas.drawOval(
      Rect.fromCenter(
          center: c.translate(-s * 0.05, -s * 0.07),
          width: s * 0.06,
          height: s * 0.09),
      Paint()..color = Colors.white.withOpacity(0.7),
    );
    canvas.drawLine(
      Offset(c.dx, c.dy + s * 0.18),
      Offset(headC.dx, headC.dy - s * 0.2),
      Paint()
        ..color = const Color(0xFF8C7A6B)
        ..strokeWidth = s * 0.014,
    );
  }
}

/// 🧙 巫师僵尸（扩展包 B）：每 8 秒给同行最近同伴上护盾（战场驱动计时）
class WizardZombie extends Zombie {
  WizardZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.wizard, config: ZombieConfig.wizard);

  /// 施法间隔（秒）
  static const double castInterval = 8;

  /// 护盾可吸收的伤害
  static const double shieldAmount = 2;

  /// 剩余冷却，战场每帧递减后调用
  double castCooldown = castInterval;

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 紫色尖帽
    final path = Path()
      ..moveTo(headC.dx - s * 0.19, headC.dy - s * 0.12)
      ..lineTo(headC.dx + s * 0.02, headC.dy - s * 0.52)
      ..lineTo(headC.dx + s * 0.2, headC.dy - s * 0.12)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF6B4FA8));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF4A3579)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.025,
    );
    // 帽檐
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: headC.translate(0, -s * 0.11),
            width: s * 0.46,
            height: s * 0.06),
        Radius.circular(s * 0.03),
      ),
      Paint()..color = const Color(0xFF533D87),
    );
    // 法杖（右手举着，顶端一颗蓝晶）
    final staff = Paint()
      ..color = const Color(0xFF8A6A3B)
      ..strokeWidth = s * 0.04
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-s * 0.3, headC.dy + s * 0.42),
      Offset(-s * 0.36, headC.dy - s * 0.18),
      staff,
    );
    canvas.drawCircle(
      Offset(-s * 0.36, headC.dy - s * 0.24),
      s * 0.06,
      Paint()..color = const Color(0xFF7FE3FF),
    );
  }
}

// —— 扩展包 D：新僵尸配置 ——
// 血量沿用阶段 6 的「原始数值 ×2」口径：疾跑 2→4、盾牌 8→16、冰霜 5→10、蜘蛛 4→8
/// 🏃 疾跑：极快极脆，不啃植物直接冲线
class _RunnerConfig {
  static const cfg = ZombieConfig(
    hp: 4,
    speed: 2.2,
    scale: 0.98,
    tint: Color(0xFFC98A5B),
    accessory: 'runner',
  );
}

/// 🛡️ 盾牌：正面减伤，护盾吸收满 4 点后破碎
class _ShieldConfig {
  static const cfg = ZombieConfig(
    hp: 16,
    speed: 0.9,
    scale: 1.04,
    tint: Color(0xFF9AAB96),
    accessory: 'shield',
  );
}

/// 🧊 冰霜：死亡时冻结同行最近的 1 株植物 3 秒
class _FrostConfig {
  static const cfg = ZombieConfig(
    hp: 10,
    speed: 1,
    scale: 1,
    tint: Color(0xFFA6C4D8),
    accessory: 'frost',
  );
}

/// 🕷️ 蜘蛛：爬过防御植物，只啃攻击型植物
class _SpiderConfig {
  static const cfg = ZombieConfig(
    hp: 8,
    speed: 1.4,
    scale: 1,
    tint: Color(0xFF8E7FA8),
    accessory: 'spider',
  );
}

// ===================================================================
// 扩展包 D：4 种新僵尸
// ===================================================================

/// 🏃 疾跑僵尸：速度 2.2、血薄，不啃植物直接冲线；
/// 被任意子弹命中后减速 50% 持续 1 秒（残影用子类装饰画出）。
class RunnerZombie extends Zombie {
  RunnerZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.runner, config: _RunnerConfig.cfg);

  @override
  bool get neverChews => true;

  /// 疾跑太快，定身只生效一半时长
  @override
  double get stunMul => 0.5;

  @override
  bool takeDamage(double dmg, {DamageSource source = DamageSource.normal}) {
    // 需求：被任意子弹命中 → 减速 50% 持续 1 秒
    final died = super.takeDamage(dmg, source: source);
    if (!_dead) applySlow(1.0);
    return died;
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 冲刺残影：身后 2 个渐隐的椭圆
    for (int i = 1; i <= 2; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(s * 0.28 * i, headC.dy + s * 0.22),
          width: s * 0.34,
          height: s * 0.5,
        ),
        Paint()..color = const Color(0xFFC98A5B).withOpacity(0.16 / i),
      );
    }
    // 橙色头巾（在脑后飘）
    canvas.drawOval(
      Rect.fromCenter(
          center: headC.translate(-s * 0.2, -s * 0.06),
          width: s * 0.22,
          height: s * 0.08),
      Paint()..color = const Color(0xFFFF8A3C),
    );
    canvas.drawLine(
      Offset(headC.dx - s * 0.3, headC.dy - s * 0.04),
      Offset(headC.dx - s * 0.44, headC.dy + s * 0.02),
      Paint()
        ..color = const Color(0xFFFF8A3C)
        ..strokeWidth = s * 0.03,
    );
  }
}

/// 🛡️ 盾牌僵尸：正面持盾，每次受击伤害减半（向上取整）；
/// 护盾累计吸收 4 点后破碎（碎片粒子），之后正常受伤。
class ShieldZombie extends Zombie {
  ShieldZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.shield, config: _ShieldConfig.cfg);

  /// 护盾累计要吸收的伤害量（吸收满即破碎）
  static const double absorbToBreak = 4;

  double _absorbed = 0;
  bool _broken = false;
  bool get shieldBroken => _broken;

  @override
  bool takeDamage(double dmg, {DamageSource source = DamageSource.normal}) {
    if (_dead) return false;
    if (_broken) return super.takeDamage(dmg, source: source);
    _hitFlash = 1;
    // 减半向上取整：受 3 → 实扣 2、吸收 1；小伤害不足 1 点时全额实扣
    final real = math.min((dmg / 2).ceilToDouble(), dmg);
    final absorbed = dmg - real;
    _absorbed += absorbed;
    lastDamageTaken = real;
    _hp -= real;
    if (_absorbed >= absorbToBreak) {
      _broken = true;
      // 盾碎粒子：灰白色迸溅（走统一反馈入口）
      Feedback.shieldBreak(position.clone());
    }
    if (_hp <= 0) {
      _hp = 0;
      _dead = true;
      return true;
    }
    return false;
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    if (_broken) return; // 盾碎了：只画一条断带
    canvas.drawLine(
      Offset(headC.dx + s * 0.08, headC.dy - s * 0.3),
      Offset(headC.dx + s * 0.14, headC.dy + s * 0.16),
      Paint()
        ..color = const Color(0xFF6B5B45)
        ..strokeWidth = s * 0.045
        ..strokeCap = StrokeCap.round,
    );
    final shieldRect = Rect.fromCenter(
        center: headC.translate(s * 0.3, s * 0.0),
        width: s * 0.3,
        height: s * 0.56);
    // 盾面随吸收进度变暗：越接近破碎颜色越深
    final wear = (_absorbed / absorbToBreak).clamp(0.0, 1.0);
    final base =
        Color.lerp(const Color(0xFFC7D0D9), const Color(0xFF7C868F), wear)!;
    canvas.drawRRect(
      RRect.fromRectAndRadius(shieldRect, Radius.circular(s * 0.1)),
      Paint()..color = base,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(shieldRect, Radius.circular(s * 0.1)),
      Paint()
        ..color = const Color(0xFF5C666E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03,
    );
    // 盾徽
    canvas.drawCircle(headC.translate(s * 0.3, -s * 0.06), s * 0.06,
        Paint()..color = Colors.white.withOpacity(0.6));
  }
}

/// 🧊 冰霜僵尸：移动啃食与普通僵尸一致；
/// 死亡时冻结同行最近的 1 株植物 3 秒（冻结逻辑由主控在死亡结算里做）。
class FrostZombie extends Zombie {
  FrostZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.frost, config: _FrostConfig.cfg);

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 冰蓝围巾 + 头顶雪花
    canvas.drawLine(
      Offset(headC.dx - s * 0.2, headC.dy + s * 0.1),
      Offset(headC.dx + s * 0.2, headC.dy + s * 0.14),
      Paint()
        ..color = const Color(0xFF7FD4F0)
        ..strokeWidth = s * 0.07
        ..strokeCap = StrokeCap.round,
    );
    // 雪花：六向短线
    final snow = Paint()
      ..color = Colors.white
      ..strokeWidth = s * 0.022
      ..strokeCap = StrokeCap.round;
    final c = headC.translate(0, -s * 0.34);
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3 + _walkPhase * 0.3;
      canvas.drawLine(
        c,
        c.translate(math.cos(a) * s * 0.09, math.sin(a) * s * 0.09),
        snow,
      );
    }
    canvas.drawCircle(c, s * 0.03, snow);
  }
}

/// 🕷️ 蜘蛛僵尸：无视防御型植物（高坚果），直接爬过去；
/// 攻击型植物照常阻挡并啃食；爬行时整体半透明（见基类 render）。
class SpiderZombie extends Zombie {
  SpiderZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.spider, config: _SpiderConfig.cfg);

  @override
  bool get climbsDefenses => true;

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 四对细腿（上下摆动）
    final leg = Paint()
      ..color = const Color(0xFF5A4C78)
      ..strokeWidth = s * 0.03
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final dy = -0.12 + i * 0.09;
      final swing = math.sin(_walkPhase * 2 + i) * s * 0.04;
      canvas.drawLine(
        Offset(-s * 0.12, headC.dy + s * dy),
        Offset(-s * 0.34, headC.dy + s * dy - swing),
        leg,
      );
      canvas.drawLine(
        Offset(s * 0.12, headC.dy + s * dy),
        Offset(s * 0.34, headC.dy + s * dy + swing),
        leg,
      );
    }
    // 两只红眼（蜘蛛感）
    canvas.drawCircle(headC.translate(-s * 0.06, -s * 0.05), s * 0.035,
        Paint()..color = const Color(0xFFE0402E));
    canvas.drawCircle(headC.translate(s * 0.05, -s * 0.05), s * 0.035,
        Paint()..color = const Color(0xFFE0402E));
  }
}

// ===================================================================
// 扩展包 E：4 种「新机制型」僵尸
// ===================================================================

/// 🚗 投石车僵尸：永远停在右侧原地（neverWalks），每 6 秒向同行
/// 最靠左的植物投一块石头（抛物线 + 落点阴影，主控负责造石块）。
/// 石块投出前该行没植物 → 继续等待。
class CatapultZombie extends Zombie {
  CatapultZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.catapult, config: ZombieConfig.catapult);

  /// 投石间隔与石块伤害
  static const double throwInterval = 6;
  static const double rockDamage = 2;

  /// 距下次投石的秒数（主控每帧递减）
  double rockCooldown = 2.0; // 登场先等 2 秒，给玩家反应时间

  @override
  bool get neverChews => true;

  @override
  bool get neverWalks => true;

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 背上的投石车：两个轮子 + 投臂 + 石兜
    final wheel = Paint()..color = const Color(0xFF6B5B45);
    for (final dx in [-0.16, 0.1]) {
      canvas.drawCircle(headC.translate(s * dx, s * 0.3), s * 0.09, wheel);
      canvas.drawCircle(
        headC.translate(s * dx, s * 0.3),
        s * 0.09,
        Paint()
          ..color = const Color(0xFF4E4232)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.02,
      );
    }
    // 投臂（斜向上）
    canvas.drawLine(
      headC.translate(s * 0.02, s * 0.26),
      headC.translate(-s * 0.22, -s * 0.3),
      Paint()
        ..color = const Color(0xFF7A6647)
        ..strokeWidth = s * 0.05
        ..strokeCap = StrokeCap.round,
    );
    // 石兜里待投的石块
    canvas.drawCircle(headC.translate(-s * 0.24, -s * 0.32), s * 0.08,
        Paint()..color = const Color(0xFF8C8C8C));
  }
}

/// 🧟‍♂️ 挖掘僵尸：从第 4 列地下钻出（0.8 秒钻出动画，期间不可被攻击），
/// 钻出后与普通僵尸一致（啃食 / 前进 / 漏怪扣心）。
class DiggerZombie extends Zombie {
  DiggerZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.digger, config: ZombieConfig.digger);

  /// 钻出动画时长
  static const double emergeDuration = 0.8;

  /// 剩余钻出时间；> 0 = 正在钻出（不可被攻击、不移动、不啃食）
  double emergeT = emergeDuration;

  @override
  bool get isEmerging => emergeT > 0;

  @override
  void update(double dt) {
    if (isEmerging) {
      emergeT = math.max(0, emergeT - dt);
      return; // 钻出期间不走普通逻辑
    }
    super.update(dt);
  }

  @override
  void render(Canvas canvas) {
    if (isEmerging) {
      // 只露出「已钻出」比例的身体（从土里往上冒）
      final t = 1 - emergeT / emergeDuration;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.x, size.y * (0.12 + 0.88 * t)));
      super.render(canvas);
      canvas.restore();
      // 土堆（钻出点）
      final mound = Rect.fromCenter(
        center: Offset(size.x / 2, size.y * 0.92),
        width: size.x * 0.9,
        height: size.y * 0.18,
      );
      canvas.drawOval(mound, Paint()..color = const Color(0xFF8A6B43));
      return;
    }
    super.render(canvas);
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 安全帽
    canvas.drawArc(
      Rect.fromCenter(
          center: headC.translate(0, -s * 0.04),
          width: s * 0.5,
          height: s * 0.44),
      math.pi,
      math.pi,
      false,
      Paint()..color = const Color(0xFFFFC93C),
    );
    canvas.drawRect(
      Rect.fromCenter(
          center: headC.translate(0, -s * 0.26),
          width: s * 0.56,
          height: s * 0.05),
      Paint()..color = const Color(0xFFE0A81C),
    );
  }
}

/// 👻 幽灵僵尸：每 3 秒进入 2 秒幽灵态 —— 免疫普通系伤害（闪电无视）、
/// 毒无效、玉米定不中，半透明但移动啃食照常。
class GhostZombie extends Zombie {
  GhostZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
  }) : super(kind: ZombieKind.ghost, config: ZombieConfig.ghost);

  static const double solidSeconds = 3;
  static const double ghostSeconds = 2;

  /// 计时器：先实 3 秒，再虚 2 秒，循环
  double _clock = 0;

  @override
  bool get isGhostState {
    final phase = _clock % (solidSeconds + ghostSeconds);
    return phase >= solidSeconds;
  }

  /// 幽灵态免疫玉米黄油定身
  @override
  bool get canBeStunned => !isFlying && !isGhostState;

  @override
  void update(double dt) {
    _clock += dt; // 幽灵 / 实体周期推进
    super.update(dt);
  }

  @override
  void render(Canvas canvas) {
    if (isGhostState) {
      // 幽灵态整体半透明（血条也跟着淡）
      canvas.saveLayer(
        Rect.fromCenter(
            center: Offset(size.x / 2, size.y / 2),
            width: size.x * 2,
            height: size.y * 2),
        Paint()..color = Colors.white.withOpacity(0.42),
      );
      super.render(canvas);
      canvas.restore();
      return;
    }
    super.render(canvas);
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 飘荡的披风下摆（锯齿）
    final cloak = Path()..moveTo(headC.dx - s * 0.2, headC.dy + s * 0.34);
    for (int i = 0; i < 4; i++) {
      final dx = -s * 0.2 + (i + 0.5) * s * 0.1;
      final dy = headC.dy +
          s * (0.34 + (i.isEven ? 0.06 : 0.0)) +
          math.sin(_walkPhase * 2 + i) * s * 0.02;
      cloak.lineTo(dx, dy);
    }
    cloak.lineTo(headC.dx + s * 0.2, headC.dy + s * 0.34);
    canvas.drawPath(cloak, Paint()..color = Colors.white.withOpacity(0.35));
  }
}

/// 🎪 蹦极僵尸：从屏幕顶部飞入，锁定一株植物，悬停 3 秒后把它偷走
/// （不扣心、不返币），然后向上飞离。只有闪电与追踪弹（导向蓟）能命中。
class BungeeZombie extends Zombie {
  BungeeZombie({
    required super.row,
    required super.spawnPosition,
    required super.cellSize,
    required super.onDeath,
    required super.onLeak,
    this.targetPlant,
    this.onStealPlant,
  }) : super(kind: ZombieKind.bungee, config: ZombieConfig.bungee);

  /// 要偷的植物（主控在生成时锁定）
  Plant? targetPlant;

  /// 偷取成功时由主控移除植物（不扣心不返币）
  final void Function(Plant plant)? onStealPlant;

  /// 阶段：下降 → 悬停 3 秒 → 得手后上升离场
  bool hovering = false;
  bool leaving = false;
  double hoverLeft = 3;
  static const double flySpeed = 260; // px/s，下降与上升同速

  /// 已经飞离屏幕顶部（主控据此无声移除，不算击杀不算漏怪）
  bool get hasLeftScreen => leaving && position.y < -size.y * 1.2;

  @override
  bool get isFlying => true; // 空中单位：三叶草可吹飞、玉米定不中

  @override
  void update(double dt) {
    if (_dead) return;
    // 场上没植物可偷：直接向上飞离（走过场，不掉落不偷）
    if (targetPlant == null && !hovering && !leaving) {
      leaving = true;
      return;
    }
    final targetY = targetPlant == null
        ? 0.0
        : targetPlant!.position.y - targetPlant!.size.y * 0.85;
    if (!hovering && !leaving) {
      // 下降到目标植物头顶
      position.y += flySpeed * dt;
      if (position.y >= targetY) {
        position.y = targetY;
        hovering = true;
      }
      return;
    }
    if (hovering) {
      hoverLeft -= dt;
      if (hoverLeft <= 0) {
        hovering = false;
        leaving = true;
        // 得手：偷走植物（主控结算，不扣心不返币）
        final p = targetPlant;
        if (p != null) onStealPlant?.call(p);
      }
      return;
    }
    // 得手后向上飞离
    position.y -= flySpeed * dt;
  }

  @override
  void drawAccessory(Canvas canvas, double s, Offset headC) {
    // 头顶降落伞 + 连到身上的绳
    final canopy = Path()
      ..moveTo(headC.dx - s * 0.34, headC.dy - s * 0.5)
      ..quadraticBezierTo(headC.dx, headC.dy - s * 0.78, headC.dx + s * 0.34,
          headC.dy - s * 0.5)
      ..quadraticBezierTo(headC.dx, headC.dy - s * 0.58, headC.dx - s * 0.34,
          headC.dy - s * 0.5);
    canvas.drawPath(canopy, Paint()..color = const Color(0xFFE05A7E));
    canvas.drawLine(
        headC.translate(-s * 0.3, -s * 0.48),
        headC.translate(0, -s * 0.26),
        Paint()
          ..color = const Color(0xFF7A6647)
          ..strokeWidth = s * 0.02);
    canvas.drawLine(
        headC.translate(s * 0.3, -s * 0.48),
        headC.translate(0, -s * 0.26),
        Paint()
          ..color = const Color(0xFF7A6647)
          ..strokeWidth = s * 0.02);
    // 得手后背着植物袋（视觉提示）
    if (hovering || leaving) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(-s * 0.26, s * 0.2),
            width: s * 0.26,
            height: s * 0.34),
        Paint()..color = const Color(0xFF7A9E5F),
      );
    }
  }
}

class ZombieFactory {
  ZombieFactory._();

  static Zombie create({
    required ZombieKind kind,
    required int row,
    required Vector2 spawnPosition,
    required double cellSize,
    required void Function(Zombie) onDeath,
    required void Function(Zombie) onLeak,
    Plant? bungeeTargetPlant, // 扩展包 E：蹦极要偷的植物
    void Function(Plant)? onStealPlant, // 扩展包 E：偷取结算回调
  }) {
    switch (kind) {
      case ZombieKind.normal:
        return NormalZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.cone:
        return ConeZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.poleVault:
        return PoleVaultZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.giant:
        return GiantZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      // —— 扩展包 B ——
      case ZombieKind.bucket:
        return BucketZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.newspaper:
        return NewspaperZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.balloon:
        return BalloonZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.wizard:
        return WizardZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      // —— 扩展包 D ——
      case ZombieKind.runner:
        return RunnerZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.shield:
        return ShieldZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.frost:
        return FrostZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.spider:
        return SpiderZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      // —— 扩展包 E ——
      case ZombieKind.catapult:
        return CatapultZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.digger:
        return DiggerZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.ghost:
        return GhostZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak);
      case ZombieKind.bungee:
        return BungeeZombie(
            row: row,
            spawnPosition: spawnPosition,
            cellSize: cellSize,
            onDeath: onDeath,
            onLeak: onLeak,
            targetPlant: bungeeTargetPlant,
            onStealPlant: onStealPlant);
    }
  }
}
