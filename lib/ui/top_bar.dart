import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../game/battle_game.dart';
import '../game/combo.dart';
import 'question_banner.dart';
import 'theme.dart';

/// ===================================================================
/// UI 模块：顶部状态栏（❤️ 心 / 第几关 / 金币 / 连击 / 音量）
/// ===================================================================
///
/// 只订阅 [BattleState]，不做任何游戏逻辑。
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.game,
    required this.height,
    required this.muted,
    required this.onToggleMute,
    required this.onPause,
    this.bannerKey, // 阶段 4B：新手引导要定位题干条
  });

  final KousuanBattleGame game;
  final double height;
  final bool muted;
  final VoidCallback onToggleMute;
  final VoidCallback onPause;
  final GlobalKey? bannerKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ValueListenableBuilder<BattleState>(
        valueListenable: game.state,
        builder: (context, s, _) {
          // v0.18.8：题干优先（这是上一版的核心错误）。
          //
          // v0.18.7 只做到「题干不与暂停键重叠」，但把它放在 Expanded 里
          // 去吃「剩余空间」—— 结果信息条（爱心/关卡/倒计时/金币/连击）
          // 一个都不肯让，题干被压成几十像素宽，QuestionBanner 内的
          // FittedBox 把 48sp 文字缩到肉眼看不见，屏幕上只剩一条白胶囊。
          //
          // 现在改成先划份额再分配：
          //   ① 题干先占 34%（下限 200px，上限 55%）——它是唯一不能缺的元素；
          //   ② 暂停键固定 52px（= IconChip 的实际宽度，之前写 44 会裁掉 8px）；
          //   ③ 剩下的才给信息条，且信息条整体用 FittedBox.scaleDown 兜底：
          //      极端窄屏下等比缩小，既不裁信息也不溢出，永远不会去抢题干。
          return LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final compact = w < 900;
              final gap = compact ? 5.0 : 6.0;
              const pauseW = 52.0;
              // 题干份额：34%，但不低于 200px（"12 + 13 = ?" 完整显示的下限），
              // 也不超过 55%（宽屏别把信息条压没了）
              final bannerW =
                  math.min(math.max(w * 0.34, 200.0), w * 0.55);

              return Row(
                children: [
                  // ── 信息条：只能用题干和暂停键剩下的宽度 ──
                  Expanded(
                    child: ClipRect(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _infoRow(s, compact: compact, gap: gap),
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  // ── 题干：固定份额，宽度由布局保证 ──
                  SizedBox(
                    width: bannerW,
                    child: QuestionBanner(
                      key: bannerKey,
                      game: game,
                      height: (height * 0.92).clamp(36.0, 54.0),
                    ),
                  ),
                  SizedBox(width: gap),
                  // ── 暂停键：固定宽度，永远完整可见 ──
                  SizedBox(
                    width: pauseW,
                    height: height,
                    child: Center(
                      child: _IconChip(
                          icon: '⏸', semanticLabel: L10n.I.t('暂停', 'Pause'), onTap: onPause),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// 顶栏左侧信息条：音量 / 爱心 / 关卡 / 倒计时 / 金币 / 连击。
  /// 按优先级从高到低排列，整体宽度由外层 FittedBox 兜底。
  Widget _infoRow(BattleState s,
      {required bool compact, required double gap}) {
    final fs = compact ? 16.0 : 20.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _IconChip(
          icon: muted ? '🔇' : '🔊',
          semanticLabel: muted ? L10n.I.t('打开音效', 'Turn on sound') : L10n.I.t('关闭音效', 'Turn off sound'),
          onTap: onToggleMute,
        ),
        SizedBox(width: gap),
        HeartsRow(
          hearts: s.hearts,
          max: KousuanBattleGame.maxHearts,
          emojiSize: compact ? 14 : 16,
        ),
        SizedBox(width: gap),
        _Chip(
          icon: '🏆',
          label: L10n.I.t('第 ${s.level} 关', 'Level ${s.level}'),
          color: AppColors.creamDeep,
          fontSize: fs,
        ),
        // 倒计时：有时间限制才显示
        if (s.levelSecondsLeft >= 0) ...[
          SizedBox(width: gap),
          _Chip(
            icon: '⏱',
            label:
                '${s.levelSecondsLeft ~/ 60}:${(s.levelSecondsLeft % 60).toString().padLeft(2, '0')}',
            color: s.levelSecondsLeft <= 30
                ? const Color(0xFFFFB3A7) // 最后 30 秒变红提醒
                : AppColors.creamDeep,
            textColor:
                s.levelSecondsLeft <= 30 ? const Color(0xFF8F1F10) : AppColors.text,
            fontSize: fs,
          ),
        ],
        SizedBox(width: gap),
        _CoinChip(game: game, fontSize: fs),
        // 连击：优先级最低，紧凑屏直接不显示（避免把整条信息条缩太小）
        if (!compact && s.combo >= 2) ...[
          SizedBox(width: gap),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) =>
                ScaleTransition(scale: anim, child: child),
            child: _Chip(
              key: ValueKey(s.combo),
              icon: '⚡',
              label: L10n.I.t('连击 ×${s.combo}', 'Combo ×${s.combo}'),
              fontSize: fs,
              color: ComboConfig.isHighlight(s.combo)
                  ? const Color(0xFFFFC93C)
                  : AppColors.skyDeep,
              textColor: ComboConfig.isHighlight(s.combo)
                  ? const Color(0xFF6B4B00)
                  : AppColors.text,
            ),
          ),
        ],
      ],
    );
  }
}

/// 爱心显示
class HeartsRow extends StatelessWidget {
  const HeartsRow({
    super.key,
    required this.hearts,
    required this.max,
    this.emojiSize = 16,
  });

  final int hearts;
  final int max;
  final double emojiSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.72),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < max; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: AnimatedScale(
                duration: const Duration(milliseconds: 250),
                scale: i < hearts ? 1 : 0.85,
                child: Opacity(
                  opacity: i < hearts ? 1 : 0.28,
                  child: Text('❤️', style: TextStyle(fontSize: emojiSize)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    this.textColor = AppColors.text,
    this.fontSize = 20,
  });

  final String icon;
  final String label;
  final Color color;
  final Color textColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40, // 阶段 5：顶栏字号加大后同步增高
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(icon, style: TextStyle(fontSize: fontSize * 0.82)),
          const SizedBox(width: 4),
          // 阶段 5：数字变化滚动动画（新数字从下滑入、旧数字向上滑出）
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => ClipRect(
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.9),
                  end: Offset.zero,
                ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
                child: FadeTransition(opacity: anim, child: child),
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.centerRight,
              children: [
                ...previous, // 阶段 5：旧数字垫底，新数字滑入盖住它
                if (current != null) current,
              ],
            ),
            child: Text(
              label,
              // 数字变化时给 AnimatedSwitcher 一个身份变化信号
              key: ValueKey(label),
              style: TextStyle(
                fontSize: fontSize, // 大屏 ≥22sp（儿童易读），小屏自动紧凑
                fontWeight: FontWeight.w900,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconChip extends StatelessWidget {
  const _IconChip({
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
  });

  final String icon;
  final VoidCallback onTap;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          // 命中区域 ≥ 60×60dp（儿童手指容错）
          constraints: const BoxConstraints(minWidth: 52, minHeight: 40),
          width: 52,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.78),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: Text(icon, style: const TextStyle(fontSize: 16)),
        ),
      ),
    );
  }
}

/// 金币胶囊：余额实时刷新，金币增加时 "+N" 从胶囊上方飘起淡出
class _CoinChip extends StatefulWidget {
  const _CoinChip({required this.game, this.fontSize = 20});

  final KousuanBattleGame game;
  final double fontSize;

  @override
  State<_CoinChip> createState() => _CoinChipState();
}

class _CoinChipState extends State<_CoinChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );
  int _lastCoins = 0;
  int _gain = 0;

  @override
  void initState() {
    super.initState();
    _lastCoins = widget.game.state.value.coins;
    widget.game.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.game.state.removeListener(_onState);
    _fly.dispose();
    super.dispose();
  }

  void _onState() {
    final c = widget.game.state.value.coins;
    if (c > _lastCoins) {
      setState(() => _gain = c - _lastCoins);
      _fly.forward(from: 0);
    }
    _lastCoins = c;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.game.state.value;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _Chip(
          icon: '🪙',
          label: '${s.coins}',
          color: AppColors.gold,
          textColor: const Color(0xFF6B4B00),
          fontSize: widget.fontSize,
        ),
        // "+N" 飘字：向上飘 22dp、淡出
        Positioned(
          top: -6,
          left: 0,
          right: 0,
          child: AnimatedBuilder(
            animation: _fly,
            builder: (context, child) {
              final t = _fly.value;
              return Transform.translate(
                offset: Offset(0, -22 * t),
                child: Opacity(
                  opacity: t < 0.6 ? 1 : (1 - (t - 0.6) / 0.4),
                  child: child,
                ),
              );
            },
            child: Text(
              '+$_gain',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: Color(0xFFE9A21F),
                shadows: [Shadow(color: Colors.white, blurRadius: 3)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
