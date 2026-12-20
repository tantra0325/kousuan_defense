import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../game/plant.dart';
import 'theme.dart';

/// ===================================================================
/// UI 模块：植物商店（阶段 2 正式版）
/// ===================================================================
///
/// 三种植物：🌱 豌豆射手 20 · 🌻 向日葵 30 · ❄️ 寒冰射手 50
///
/// 交互：
///  · 点卡片 → 选中（金色高亮），再点一次取消；然后点草坪格子种植
///  · 金币不足的卡片置灰，点了给一句温和提示（「再答对几题就有啦～」）
///  · 种植冷却 2 秒：冷却中所有卡片盖一层从左往右退去的遮罩进度
class PlantShopBar extends StatelessWidget {
  const PlantShopBar({
    super.key,
    required this.height,
    required this.coins,
    required this.selected,
    required this.cooldown,
    required this.onSelect,
    this.maxBeaten = 0, // 阶段 6：植物解锁判断
  });

  final double height;
  final int coins;
  final PlantKind? selected;

  /// 种植冷却进度（0 = 可种；1 = 刚种完）
  final ValueListenable<double> cooldown;
  final void Function(PlantKind? kind) onSelect;

  /// 阶段 6：已通过的最高关卡数（用于植物解锁判断）
  final int maxBeaten;

  static const kinds = PlantKind.values;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ValueListenableBuilder<double>(
        valueListenable: cooldown,
        builder: (context, progress, _) {
          final cooling = progress > 0;
          return LayoutBuilder(
            builder: (context, c) {
              // 卡片固定宽度，别让 3 张卡摊满整条屏幕（看起来像三个大块）
              final cardW = (c.maxWidth * 0.15).clamp(88.0, 158.0);
              // 阶段 5：小屏手机（5.5 寸）3 张卡 + 提示可能放不下 →
              // 商店栏整行可横向滚动，按钮永远不重叠
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  // 卡片撑满商店栏高度，冷却遮罩才盖得住整张卡
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < kinds.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      SizedBox(
                        width: cardW,
                        child: _ShopCard(
                          kind: kinds[i],
                          coins: coins,
                          selected: selected == kinds[i],
                          cooling: cooling,
                          progress: progress,
                          onSelect: onSelect,
                          // 阶段 6：每通过 3 关解锁一种新植物
                          locked: !PlantInfo.isUnlocked(kinds[i], maxBeaten),
                          unlockAt: PlantInfo.unlockAfterBeating[kinds[i]] ?? 0,
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    // 操作提示：孩子第一次不知道怎么用
                    // 阶段 5：外层已可横向滚动，提示改为固定单行（去 Flexible 撑挤）
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        L10n.I.t('① 点植物   ② 点草地种下', '① Pick a plant   ② Tap the lawn to plant'),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6B7A63),
                        ),
                      ),
                    ),
                    // 冷却进度小沙漏：只在冷却时出现，不占常驻空间
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      child: cooling
                          ? Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: SizedBox(
                                width: 34,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Text('⏳',
                                        style: TextStyle(fontSize: 15)),
                                    const SizedBox(height: 3),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: 1 - progress,
                                        minHeight: 5,
                                        backgroundColor:
                                            Colors.white.withOpacity(0.6),
                                        valueColor:
                                            const AlwaysStoppedAnimation(
                                                AppColors.grassDeep),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ShopCard extends StatelessWidget {
  const _ShopCard({
    required this.kind,
    required this.coins,
    required this.selected,
    required this.cooling,
    required this.progress,
    required this.onSelect,
    this.locked = false,
    this.unlockAt = 0,
  });

  final PlantKind kind;
  final int coins;
  final bool selected;
  final bool cooling;

  /// 剩余冷却比例（0~1），遮罩宽度跟着它缩
  final double progress;
  final void Function(PlantKind? kind) onSelect;

  /// 阶段 6：尚未解锁（灰卡 + 🔒，点击提示解锁条件）
  final bool locked;
  final int unlockAt; // 解锁所需通过的关卡数

  @override
  Widget build(BuildContext context) {
    final cost = PlantInfo.costOf(kind);
    final affordable = coins >= cost && !locked;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (locked) {
          // 阶段 6：未解锁提示
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(SnackBar(
              content: Text(
                unlockAt == 0 ? L10n.I.t('还没解锁哦', 'Not unlocked yet') : L10n.I.t('通过第 $unlockAt 关就能解锁啦，加油！💪', 'Pass level $unlockAt to unlock it. Go! 💪'),
                style: const TextStyle(fontSize: 18),
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1500),
            ));
          return;
        }
        if (!affordable) {
          // 金币不足：温和提示，不发刺耳音效
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(SnackBar(
              content: Text(
                L10n.I.t('还差 ${cost - coins} 枚金币，再答对几题就有啦～', '${cost - coins} more coins — answer a few correct!'),
                style: const TextStyle(fontSize: 18),
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1500),
            ));
          return;
        }
        onSelect(selected ? null : kind); // 再点一次取消选择
      },
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: affordable ? 1 : 0.5,
        child: Stack(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: affordable ? AppColors.panel : const Color(0xFFE7E7E0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  // 选中态：金色粗边，一眼看清「接下来点哪块草地」
                  color: selected ? const Color(0xFFF2A03D) : Colors.white,
                  width: selected ? 3 : 2,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: const Color(0xFFF2A03D).withOpacity(0.35),
                          offset: const Offset(0, 2),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(PlantInfo.emoji[kind]!,
                      style: const TextStyle(fontSize: 15)),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$cost',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: affordable
                              ? const Color(0xFF6B4B00)
                              : Colors.black38,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 阶段 6：未解锁徽章（灰纱 + 🔒 + 解锁条件）
            if (locked)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: Colors.black.withOpacity(0.35),
                    alignment: Alignment.center,
                    child: Column(
                      // 阶段 6：min 高度防溢出（商店卡片高度较矮）
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('🔒',
                            style: TextStyle(fontSize: 14, height: 1.0)),
                        const SizedBox(height: 1),
                        Text(
                          L10n.I.t('通关$unlockAt', 'Clear $unlockAt'),
                          style: const TextStyle(
                            fontSize: 10,
                            height: 1.0,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            // 冷却遮罩：黑纱从左往右退去，让孩子知道「还要等多久」
            if (cooling)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      // 遮罩宽度 = 剩余冷却比例：随倒计时从 1 缩到 0
                      widthFactor: progress.clamp(0.0, 1.0),
                      child: Container(
                        // 加深一点：太淡的话孩子看不出「这张卡暂时不能点」
                        color: Colors.black38,
                        alignment: Alignment.center,
                        child: Text(
                          PlantInfo.emoji[kind]!,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
