import 'package:flame/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/strings.dart'; // 图鉴竖屏：进出页面切方向

import '../data/level.dart';
import '../game/plant.dart';
import '../game/zombie.dart';

/// ===================================================================
/// 优化 2：植物 / 僵尸图鉴
/// ===================================================================
///
/// 关键取向：**不复刻一套美术**。
/// 卡片里的形象直接 new 出真实的 [Plant] / [Zombie] 组件，
/// 套一个 [ComponentGame] 让它们按自己的 render() 画出来——
/// 图鉴里看到的形象，和战斗里看到的必然是同一个（改一处两边同步）。
///
/// 静态展示不跑游戏逻辑：传空回调、关掉血条，宝宝怪/巨人按满血画。
///
/// 竖屏版（需求）：一屏两列、竖向滚动；植物卡片额外列出 Lv1~Lv3 的属性，
/// 让家长知道「这一级升上去到底强多少」。
class CodexPage extends StatefulWidget {
  const CodexPage({super.key, this.maxBeaten = 0});

  /// 已通过关卡数（用来显示植物锁定状态）
  final int maxBeaten;

  @override
  State<CodexPage> createState() => _CodexPageState();
}

class _CodexPageState extends State<CodexPage> {
  /// 0 = 植物，1 = 僵尸
  int _tab = 0;

  // 需求：图鉴改为竖屏（一列能看更多字，属性表不被挤扁）；
  // 退出时切回横屏，与 main.dart / 家长页的口径一致。
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1E8),
      appBar: AppBar(
        title: Text(L10n.I.t('📖 图鉴', '📖 Codex'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF3E4A3D),
      ),
      body: Column(
        children: [
          const SizedBox(height: 10),
          // 大按钮分段：孩子自己也能看懂现在在看哪一类
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _tabButton(L10n.I.t('🌱 植物', '🌱 Plants'), 0),
              const SizedBox(width: 12),
              _tabButton(L10n.I.t('🧟 僵尸', '🧟 Zombies'), 1),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            // 竖屏：两列竖向滚动（宽屏平板自动变 3 列，卡片不会被拉成长条）
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 20),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 230,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.52,
              ),
              itemCount: _tab == 0
                  ? PlantKind.values.length
                  : CodexZombie.entries.length,
              itemBuilder: (context, i) => _tab == 0
                  ? _plantCard(PlantKind.values[i])
                  : _zombieCard(CodexZombie.entries[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index) {
    final on = _tab == index;
    return GestureDetector(
      onTap: () => setState(() => _tab = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
        decoration: BoxDecoration(
          color: on ? const Color(0xFF5EC25A) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: on ? const Color(0xFF5EC25A) : const Color(0xFFDDD8CA),
            width: 2.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            color: on ? Colors.white : const Color(0xFF5A6152),
          ),
        ),
      ),
    );
  }

  Widget _plantCard(PlantKind kind) {
    final unlocked = PlantInfo.isUnlocked(kind, widget.maxBeaten);
    final trait = PlantInfo.traitOf(kind);
    return _card(
      preview: PlantPreview(kind: kind),
      name: PlantInfo.nameOf(kind),
      emoji: PlantInfo.emoji[kind]!,
      badges: [
        // 需求：各级花费一起标出来 —— 本体价 / 升满总价，家长算账一眼看完
        L10n.I.t('🪙 本体 ${PlantInfo.costOf(kind)} · 升满共 ${PlantInfo.costToMax(kind)}', '🪙 Base ${PlantInfo.costOf(kind)} · Max total ${PlantInfo.costToMax(kind)}'),
        trait,
      ],
      // 需求：植物要展示不同级别的属性
      extra: _levelTable(kind),
      textH: 182,
      locked: !unlocked,
      lockText: L10n.I.t('通关 ${PlantInfo.unlockAfterBeating[kind]} 关解锁', 'Unlock after clearing level ${PlantInfo.unlockAfterBeating[kind]}'),
    );
  }

  /// Lv1~Lv3 属性表：数值全部走 PlantInfo，改公式图鉴自动同步。
  /// 升级无收益的植物（向日葵 / 高坚果）只给一行说明，不再列三行相同的数字。
  Widget _levelTable(PlantKind kind) {
    if (!plantHasLevelGain(kind)) {
      return Container(
        margin: const EdgeInsets.only(top: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F6EC),
          borderRadius: BorderRadius.circular(8),
        ),
        // 两行文案（窄屏也不会被省略号截断）
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L10n.I.t('⚠️ 不能升级', '⚠️ Cannot upgrade'),
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.2,
                fontWeight: FontWeight.w900,
                color: Color(0xFF8A6B3D),
              ),
            ),
            Text(
              L10n.I.t('升级不变强，别白花金币', 'Upgrading adds no power — do not waste coins'),
              style: const TextStyle(
                fontSize: 10.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: Color(0xFF8A8578),
              ),
            ),
          ],
        ),
      );
    }
    final rows = levelStatsOf(kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < rows.length; i++)
          Container(
            margin: const EdgeInsets.only(top: 3),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F6EC),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                // 等级徽章：Lv1 灰、Lv2 绿、Lv3 金，孩子一眼看出强弱
                Container(
                  width: 32,
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const [
                      Color(0xFFB9C0B0),
                      Color(0xFF5EC25A),
                      Color(0xFFE0A22C)
                    ][i],
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Lv${i + 1}',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                // 属性文案用 FittedBox 缩放：加了价格标签后窄屏也不会溢出/截断
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      rows[i],
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF4A5443),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // 需求：图鉴显示各级花费 —— Lv1 是本体价，Lv2/Lv3 是升到该级的费用
                _costChip(kind, i + 1),
              ],
            ),
          ),
      ],
    );
  }

  /// 等级花费小标签：Lv1 显示本体价，Lv2/Lv3 显示「+升级费」
  Widget _costChip(PlantKind kind, int level) {
    final c = PlantInfo.levelCost(kind, level);
    final label = level <= 1 ? '🪙$c' : '+$c';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: level <= 1 ? const Color(0xFFEAF3E2) : const Color(0xFFFFF4D6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.15,
          fontWeight: FontWeight.w900,
          color: level <= 1 ? const Color(0xFF4E7A3E) : const Color(0xFF9A6B12),
        ),
      ),
    );
  }

  Widget _zombieCard(CodexZombie z) {
    // v0.14.4：末尾追加「第 X 关起出现」，让家长知道新僵尸什么时候上桌
    final badges = [
      z.hpText,
      z.speedText,
      CodexZombie.traitOf(z.kind),
      if (z.appearText.isNotEmpty) z.appearText,
    ];
    return _card(
      preview: ZombiePreview(kind: z.kind),
      name: CodexZombie.nameOf(z.kind),
      emoji: z.emoji,
      badges: badges,
      locked: false,
      textH: 126, // 多一行出场关卡 → 文字区最小高度加大
    );
  }

  Widget _card({
    required Widget preview,
    required String name,
    required String emoji,
    required List<String> badges,
    required bool locked,
    String? lockText,
    Widget? extra, // 植物专属：等级属性表
    required double textH, // 文字区最小高度（保证同排舞台等高）
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // 形象区：真实组件渲染，草地色底当「舞台」
          // 高度 = 卡片高度 − 文字区固定高度（textH）→ 同排卡片舞台一样高
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFE8F6DC), Color(0xFFC9E9A8)],
                    ),
                  ),
                ),
                // 裁剪：花盆阴影/气球别越界压到下面的名字
                ClipRect(child: preview),
                if (locked)
                  Container(
                    color: Colors.white.withOpacity(0.72),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🔒', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 4),
                        Text(
                          lockText ?? L10n.I.t('还没解锁', 'Not unlocked yet'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // 最小高度而非固定高度：正常情况所有卡舞台一样高；
          // 极端窄屏文字变高时让文字区自己长，舞台让位，绝不会溢出
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: textH),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$emoji $name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 3),
                    for (final b in badges)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          b,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.22,
                            color: Color(0xFF6F7568),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (extra != null) extra,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 僵尸图鉴条目：把「显示用」的文案和真实的 [ZombieKind] 绑在一起
class CodexZombie {
  const CodexZombie(this.kind, this.emoji, this.name, this.trait);

  final ZombieKind kind;
  final String emoji;
  final String name;
  final String trait;

  /// v0.14.4：该僵尸**首次出现**的关卡。
  /// 不手写数字，直接扫 [LevelConfig] 权重表推导——以后调出怪节奏，
  /// 图鉴会自动跟着变，永远和实际战斗一致。
  int get firstLevel {
    for (int lv = 1; lv <= 30; lv++) {
      if (LevelConfig(lv).weights.containsKey(kind)) return lv;
    }
    return 0; // 不在常规权重表里（如巨人是 BOSS 专属）
  }

  /// 图鉴徽标文案：普通僵尸「第 X 关起出现」；巨人走 BOSS 专属说法
  String get appearText {
    if (kind == ZombieKind.giant) {
      return L10n.I.t('👑 BOSS 关登场：每逢第 5 关出现（5、10、15…）', '👑 BOSS level: appears every 5th level (5, 10, 15…)');
    }
    final lv = firstLevel;
    return lv > 0 ? L10n.I.t('📍 第 $lv 关起出现', '📍 From level $lv') : '';
  }

  /// 血量文案：气球按命中次数，其余按实际血量（含家长倍率，标注 ×2 口径）
  String get hpText {
    if (kind == ZombieKind.balloon) {
      return L10n.I.t('❤️ 命中 ${BalloonZombie.hitsToPop} 次破球', '❤️ ${BalloonZombie.hitsToPop} hits to pop');
    }
    return L10n.I.t('❤️ 血量 ${ZombieConfig.of(kind).hp}', '❤️ HP ${ZombieConfig.of(kind).hp}');
  }

  /// 速度文案：按实测行为写，别用「>=1.7 就叫暴走」的粗略映射
  /// （撑杆僵尸本来就是 1.8，报纸僵尸是挨打后 1→1.8）
  String get speedText {
    switch (kind) {
      case ZombieKind.newspaper:
        return L10n.I.t('👟 速度 1 → 暴走 1.8', '👟 Speed 1 → rage 1.8');
      case ZombieKind.balloon:
        return L10n.I.t('👟 速度 1.2（飞行）', '👟 Speed 1.2 (flying)');
      case ZombieKind.poleVault:
        return L10n.I.t('👟 速度 1.8（跑到植物前起跳）', '👟 Speed 1.8 (jumps before plants)');
      default:
        return L10n.I.t('👟 速度 ${ZombieConfig.of(kind).speed}', '👟 Speed ${ZombieConfig.of(kind).speed}');
    }
  }

  static const List<CodexZombie> entries = [
    CodexZombie(ZombieKind.normal, '🧟', '普通僵尸', '慢慢走，最基础的对手'),
    CodexZombie(ZombieKind.cone, '🧟‍♂️', '路障僵尸', '头顶路障，血更厚'),
    CodexZombie(ZombieKind.poleVault, '🧟‍♀️', '撑杆僵尸', '遇到第一株植物直接跳过'),
    CodexZombie(ZombieKind.bucket, '🪣', '铁桶僵尸', '桶会先裂开，半血时脱落'),
    CodexZombie(ZombieKind.newspaper, '📰', '报纸僵尸', '报纸被打掉会暴走加速'),
    CodexZombie(ZombieKind.balloon, '🎈', '气球僵尸', '飞着飘过来，不啃植物'),
    CodexZombie(ZombieKind.wizard, '🧙', '巫师僵尸', '每 8 秒给同伴套护盾'),
    CodexZombie(ZombieKind.giant, '👑', '巨人僵尸', 'BOSS：又大又慢，血最厚'),
    // —— 扩展包 D ——
    CodexZombie(ZombieKind.runner, '🏃', '疾跑僵尸', '不啃植物，一路冲向防线'),
    CodexZombie(ZombieKind.shield, '🛡️', '盾牌僵尸', '盾牌吸收一半伤害，4 点后破碎'),
    CodexZombie(ZombieKind.frost, '🥶', '冰霜僵尸', '死亡时冻住同行最近的植物 3 秒'),
    CodexZombie(ZombieKind.spider, '🕷️', '蜘蛛僵尸', '爬过高坚果，专啃攻击植物'),
    // —— 扩展包 E ——
    CodexZombie(ZombieKind.catapult, '🚗', '投石车僵尸', '停在右侧，每 6 秒砸同行最左的植物'),
    CodexZombie(ZombieKind.digger, '🧟‍♂️', '挖掘僵尸', '从第 4 列地下钻出，越过前 3 列防线'),
    CodexZombie(ZombieKind.ghost, '👻', '幽灵僵尸', '每 3 秒幽灵态 2 秒：免疫普通伤害'),
    CodexZombie(ZombieKind.bungee, '🎪', '蹦极僵尸', '空降偷走一株植物，只有闪电和追踪弹能打中'),
  ];

  /// v0.20.0：本地化僵尸名。常量数据保留中文供测试断言。
  static String nameOf(ZombieKind kind) {
    switch (kind) {
      case ZombieKind.normal: return L10n.I.t('普通僵尸', 'Zombie');
      case ZombieKind.cone: return L10n.I.t('路障僵尸', 'Conehead');
      case ZombieKind.poleVault: return L10n.I.t('撑杆僵尸', 'Pole Vault');
      case ZombieKind.bucket: return L10n.I.t('铁桶僵尸', 'Buckethead');
      case ZombieKind.newspaper: return L10n.I.t('报纸僵尸', 'Newspaper');
      case ZombieKind.balloon: return L10n.I.t('气球僵尸', 'Balloon');
      case ZombieKind.wizard: return L10n.I.t('巫师僵尸', 'Wizard');
      case ZombieKind.giant: return L10n.I.t('巨人僵尸', 'Giant Zombie');
      case ZombieKind.runner: return L10n.I.t('疾跑僵尸', 'Runner');
      case ZombieKind.shield: return L10n.I.t('盾牌僵尸', 'Shield');
      case ZombieKind.frost: return L10n.I.t('冰霜僵尸', 'Frost');
      case ZombieKind.spider: return L10n.I.t('蜘蛛僵尸', 'Spider');
      case ZombieKind.catapult: return L10n.I.t('投石车僵尸', 'Catapult');
      case ZombieKind.digger: return L10n.I.t('挖掘僵尸', 'Digger');
      case ZombieKind.ghost: return L10n.I.t('幽灵僵尸', 'Ghost');
      case ZombieKind.bungee: return L10n.I.t('蹦极僵尸', 'Bungee');
    }
  }

  /// v0.20.0：本地化僵尸特性描述。
  static String traitOf(ZombieKind kind) {
    switch (kind) {
      case ZombieKind.normal: return L10n.I.t('慢慢走，最基础的对手', 'Slow walker, the basic foe');
      case ZombieKind.cone: return L10n.I.t('头顶路障，血更厚', 'Cone on head, tougher');
      case ZombieKind.poleVault: return L10n.I.t('遇到第一株植物直接跳过', 'Jumps over the first plant');
      case ZombieKind.bucket: return L10n.I.t('桶会先裂开，半血时脱落', 'Bucket cracks, falls at half HP');
      case ZombieKind.newspaper: return L10n.I.t('报纸被打掉会暴走加速', 'Rages when newspaper is knocked off');
      case ZombieKind.balloon: return L10n.I.t('飞着飘过来，不啃植物', 'Floats in, does not chew plants');
      case ZombieKind.wizard: return L10n.I.t('每 8 秒给同伴套护盾', 'Shields allies every 8s');
      case ZombieKind.giant: return L10n.I.t('BOSS：又大又慢，血最厚', 'BOSS: huge, slow, most HP');
      case ZombieKind.runner: return L10n.I.t('不啃植物，一路冲向防线', 'Ignores plants, charges the defense');
      case ZombieKind.shield: return L10n.I.t('盾牌吸收一半伤害，4 点后破碎', 'Shield absorbs half damage, breaks after 4');
      case ZombieKind.frost: return L10n.I.t('死亡时冻住同行最近的植物 3 秒', 'Freezes nearest plant in row 3s on death');
      case ZombieKind.spider: return L10n.I.t('爬过高坚果，专啃攻击植物', 'Climbs over wallnut, chews attack plants');
      case ZombieKind.catapult: return L10n.I.t('停在右侧，每 6 秒砸同行最左的植物', 'Stays right, slams leftmost plant every 6s');
      case ZombieKind.digger: return L10n.I.t('从第 4 列地下钻出，越过前 3 列防线', 'Tunnels out at column 4, past the first 3');
      case ZombieKind.ghost: return L10n.I.t('每 3 秒幽灵态 2 秒：免疫普通伤害', 'Ghost form 2s every 3s: immune to normal damage');
      case ZombieKind.bungee: return L10n.I.t('空降偷走一株植物，只有闪电和追踪弹能打中', 'Drops in to steal a plant; only lightning and homing shots hit');
    }
  }
}

// ===================================================================
// 等级属性：Lv1~Lv3 的数值文案（图鉴需求）
// ===================================================================

/// 植物 Lv1~Lv3 的属性文案。数值全部取自 [PlantInfo]，
/// 以后调公式（每级 +50%、电击目标数等）图鉴自动跟着变。
List<String> levelStatsOf(PlantKind kind) => [
      for (int lv = 1; lv <= PlantInfo.maxLevel; lv++) _statOf(kind, lv),
    ];

/// 该植物升级后有没有成长（没有就隐藏等级属性区，并说明「不能升级」）
bool plantHasLevelGain(PlantKind kind) => PlantInfo.hasLevelGain(kind);

String _statOf(PlantKind kind, int lv) {
  final d = _num(PlantInfo.getDamage(kind, lv));
  // 只放「随等级变」的那个数（窄屏也放得下）；
  // 减速 / 中毒 / 穿透这些固定效果写在卡片的特性行里，不重复占位。
  switch (kind) {
    case PlantKind.pea:
    case PlantKind.snow:
      return L10n.I.t('伤害 $d', 'Damage $d');
    case PlantKind.cactus:
      return L10n.I.t('每只 $d', '$d each');
    case PlantKind.mushroom:
      return L10n.I.t('直伤 $d', 'Direct $d');
    case PlantKind.lightning:
      // 闪电芦苇：等级同时加「电击只数」和「每只伤害」，两条都要写
      return L10n.I.t('电击 ${PlantInfo.electricTargets(lv)} 只 × $d', 'Zaps ${PlantInfo.electricTargets(lv)} × $d');
    case PlantKind.sun:
      return L10n.I.t('金币 +${PlantInfo.sunflowerBonus(lv)}', 'Coins +${PlantInfo.sunflowerBonus(lv)}');
    case PlantKind.wallnut:
      return L10n.I.t('耐久 ${PlantInfo.chewSecondsAt(kind, lv).toInt()} 秒', 'Lasts ${PlantInfo.chewSecondsAt(kind, lv).toInt()}s');
    // —— 扩展包 C：新植物的等级属性（只放随等级变的数）——
    case PlantKind.corn:
      return L10n.I.t('定身 ${PlantInfo.stunSeconds(lv)} 秒', 'Freeze ${PlantInfo.stunSeconds(lv)}s');
    case PlantKind.pepper:
      return L10n.I.t('烧行 ${PlantInfo.blastDamage(lv).toStringAsFixed(0)}', 'Burn row ${PlantInfo.blastDamage(lv).toStringAsFixed(0)}');
    case PlantKind.grape:
      return L10n.I.t('${PlantInfo.targetRows(lv)} 行溅射', '${PlantInfo.targetRows(lv)} rows splash');
    case PlantKind.clover:
      return PlantInfo.windSlowSeconds(lv) > 0
          ? L10n.I.t('吹飞 + 风压 ${PlantInfo.windSlowSeconds(lv)} 秒', 'Blow + wind ${PlantInfo.windSlowSeconds(lv)}s')
          : L10n.I.t('吹飞飞行僵尸', 'Blow away flyers');
    // —— 扩展包 E：新植物的等级属性 ——
    case PlantKind.garlic:
      return L10n.I.t('耐啃 ${PlantInfo.garlicMaxChews(lv)} 次', 'Survives ${PlantInfo.garlicMaxChews(lv)} chews');
    case PlantKind.boomerang:
      return L10n.I.t('单次 $d（每只吃 2 次）', 'Single $d (2 hits per zombie)');
    case PlantKind.thistle:
      return L10n.I.t('${PlantInfo.thistleCount(lv)} 枚必中', '${PlantInfo.thistleCount(lv)} guaranteed hits');
    case PlantKind.spore:
      return L10n.I.t('溅射 ${PlantInfo.sporeDamage(lv).toStringAsFixed(0)}', 'Splash ${PlantInfo.sporeDamage(lv).toStringAsFixed(0)}');
  }
}

/// 1.0 → "1"、1.5 → "1.5"：孩子看不惯 ".0"
String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

// ===================================================================
// 预览容器：把真实的游戏组件塞进一个迷你 Flame 游戏
// ===================================================================

/// 单只植物的真实形象（Lv1，静置显示）
class PlantPreview extends StatelessWidget {
  const PlantPreview({super.key, required this.kind});

  final PlantKind kind;

  @override
  Widget build(BuildContext context) {
    return ComponentGame(
      makeChildren: (size) => [
        PlantFactory.create(
          kind: kind,
          row: 0,
          col: 0,
          cellCenter: Vector2(0, 0),
          cellSize: size,
        ),
      ],
      size: _size,
    );
  }

  static const double _size = 96;
}

/// 单只僵尸的真实形象（满血、不显示血条）
class ZombiePreview extends StatelessWidget {
  const ZombiePreview({super.key, required this.kind});

  final ZombieKind kind;

  @override
  Widget build(BuildContext context) {
    // 僵尸的 render 以 size.x 为基准：巨人按 scale 放大 1.6 倍、
    // 气球会往上飘且头顶还有气球——用 fill 留余量，避免被舞台裁掉
    final fill = switch (kind) {
      ZombieKind.giant => 0.5, // 1.6 倍体型，需要更多边距
      ZombieKind.balloon => 0.46, // 头顶气球 + 悬空高度
      _ => 0.86,
    };
    return ComponentGame(
      makeChildren: (size) => [
        ZombieFactory.create(
          kind: kind,
          row: 0,
          spawnPosition: Vector2(0, 0),
          cellSize: size,
          onDeath: (_) {},
          onLeak: (_) {},
        )..showBar = false,
      ],
      size: _size,
      fill: fill,
      dyFactor: kind == ZombieKind.balloon ? 0.19 : 0,
    );
  }

  static const double _size = 96;
}

/// 极简 Flame 容器：固定逻辑尺寸 + 组件始终居中、按容器大小缩放。
/// 不用 GameWidget.scale() 是为了绕开「逻辑分辨率 vs 实际像素」的换算坑。
class ComponentGame extends StatelessWidget {
  const ComponentGame({
    super.key,
    required this.makeChildren,
    required this.size,
    this.fill = 0.86, // 组件占舞台短边的比例（留边防裁切）
    this.dyFactor = 0, // 向下偏移（占短边比例）：给「往天上飘」的形象补落差
  });

  /// 按逻辑尺寸构造组件（尺寸变了要重建，免得僵尸血条等按旧尺寸算）
  final List<PositionComponent> Function(double size) makeChildren;
  final double size;
  final double fill;
  final double dyFactor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final side =
            box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : size;
        // 0.74：留出头顶血条/气球的余量，避免贴边被卡片裁掉
        final k = (side * fill) / size;
        return Center(
          child: Transform.translate(
            offset: Offset(0, side * dyFactor),
            child: Transform.scale(
              scale: k,
              child: SizedBox(
                width: size,
                height: size,
                child: FlameGameLike(
                    children: makeChildren(size), canvasSize: size),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 名字保留可读性：内部只做「居中坐标系 + 依次 render」
class FlameGameLike extends StatefulWidget {
  const FlameGameLike({
    super.key,
    required this.children,
    required this.canvasSize,
  });

  final List<PositionComponent> children;
  final double canvasSize;

  @override
  State<FlameGameLike> createState() => _FlameGameLikeState();
}

class _FlameGameLikeState extends State<FlameGameLike> {
  Widget? _built;

  @override
  Widget build(BuildContext context) {
    // 组件一次构建后不再变（图鉴是静态页，避免每帧重建）
    return _built ??= SizedBox(
      width: widget.canvasSize,
      height: widget.canvasSize,
      child: CustomPaint(
        painter: _ComponentPainter(widget.children, widget.canvasSize),
      ),
    );
  }
}

class _ComponentPainter extends CustomPainter {
  _ComponentPainter(this.children, this.canvasSize);

  final List<PositionComponent> children;
  final double canvasSize;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // 注意：组件的 render() 自己会 translate(size/2) 居中（anchor 由父级负责），
    // 这里**不能**再补一次画布中心偏移，否则整体右下移、花盆被裁掉。
    for (final c in children) {
      // PositionComponent 的 render 以自身 size 为局部坐标（anchor center）
      canvas.save();
      canvas.translate(c.position.x, c.position.y);
      c.render(canvas);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ComponentPainter old) => old.children != children;
}
