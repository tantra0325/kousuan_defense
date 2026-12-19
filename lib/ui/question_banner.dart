import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/save.dart';
import '../game/battle_game.dart';
import 'theme.dart';

/// ===================================================================
/// UI 模块：题干条（住在顶栏右侧的空位里）
/// ===================================================================
///
/// 位置由 TopBar 的 [Expanded] 决定 —— 正好是玩家截图里圈出来的那个方框：
/// 顶栏左侧是心/关卡/金币/连击，右侧是音量/暂停，中间那条空白就是题干。
///
/// 设计要点：
///  · 橙色描边 + 白底，和旁边的胶囊按钮同一套视觉语言；
///  · 字号跟着顶栏高度走，再用 FittedBox 兜底，长题干也不会溢出；
///  · 答错时整块轻轻摇一摇 + 底色转暖，作为「再想想」的温和提示；
///  · 纯展示，不加手势，绝不抢顶栏按钮的点击。
class QuestionBanner extends StatefulWidget {
  const QuestionBanner({
    super.key,
    required this.game,
    required this.height,
  });

  final KousuanBattleGame game;

  /// 题干条高度（顶栏给的高度）
  final double height;

  @override
  State<QuestionBanner> createState() => _QuestionBannerState();
}

class _QuestionBannerState extends State<QuestionBanner>
    with TickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  // 阶段 5：答对时题干条轻微弹跳（scale 1 → 1.08 → 1，300ms）
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  int _lastAnswered = 0;

  @override
  void initState() {
    super.initState();
    _lastAnswered = widget.game.state.value.answeredCount;
    widget.game.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.game.state.removeListener(_onState);
    _shake.dispose();
    _bounce.dispose();
    super.dispose();
  }

  void _onState() {
    final s = widget.game.state.value;
    if (s.answeredCount > _lastAnswered) {
      if (s.softenHint) {
        _shake.forward(from: 0); // 答错：温和左右摇（无红叉）
      } else {
        _bounce.forward(from: 0); // 阶段 5：答对：轻微弹跳
      }
    }
    _lastAnswered = s.answeredCount;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<BattleState>(
      valueListenable: widget.game.state,
      builder: (context, s, _) {
        final h = widget.height;
        return AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final t = _shake.value;
            // 衰减正弦：左右各摇两次后归位
            final dx = t == 0 ? 0.0 : 6 * (1 - t) * math.sin(t * math.pi * 4);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          // 阶段 5：答对弹跳包在最外层（先弹后摇互不干扰）
          child: AnimatedBuilder(
            animation: _bounce,
            builder: (context, child) {
              // easeOutBack 风格：1 → 1.08 → 1
              final t = _bounce.value;
              final sc = 1 + 0.08 * math.sin(t * math.pi);
              return Transform.scale(scale: sc, child: child);
            },
            child: Container(
              height: h,
              width: double.infinity,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: h * 0.3),
              decoration: BoxDecoration(
                color: s.softenHint
                    ? const Color(0xFFFFF4E4)
                    : Colors.white.withOpacity(0.95),
                borderRadius: BorderRadius.circular(h * 0.5),
                border: Border.all(
                  color: s.softenHint
                      ? const Color(0xFFE8A33D)
                      : const Color(0xFFF0954A),
                  width: 2.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF0954A).withOpacity(0.20),
                    offset: const Offset(0, 3),
                    blurRadius: 0,
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${s.question.text} = ?',
                      maxLines: 1,
                      style: TextStyle(
                        // 阶段 5：题目固定 48sp 起步（窄屏长题干由 FittedBox 缩放兜底）
                        fontSize: math.max(h * 0.9, 48.0),
                        height: 1.0,
                        fontWeight: FontWeight.w900,
                        color: s.softenHint
                            ? const Color(0xFFB06A12)
                            : AppColors.text,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  // 阶段 4B：答题限时倒计时（家长设置开启才显示）
                  if (SaveStore.instance.timerEnabled)
                    Positioned(
                      bottom: 3,
                      left: h * 0.3,
                      right: h * 0.3,
                      child: ValueListenableBuilder<double>(
                        valueListenable: widget.game.questionTimeProgress,
                        builder: (context, p, _) {
                          final urgent = p < 0.3;
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: p,
                              minHeight: 3.5,
                              backgroundColor: Colors.transparent,
                              valueColor: AlwaysStoppedAnimation(
                                urgent
                                    ? const Color(0xFFE06A4A)
                                    : const Color(0xFF5EC25A),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
