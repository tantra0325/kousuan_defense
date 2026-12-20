import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../game/battle_game.dart';
import 'theme.dart';

/// ===================================================================
/// UI 模块：四选一答题区（取代数字键盘）
/// ===================================================================
///
/// 设计要点（儿童友好）：
///   · 四个选项**横向**排开，一眼看全，不用上下找；
///   · 每个按钮高度 ≥ 64dp、宽度均分，点击容错大；
///   · 字号 30sp —— 够看清，又不会把按钮挤爆；
///   · 点错不惩罚：只是温和提示 + 换题（逻辑在主控里）。
///
/// v0.17.1：多选题（wb-quiz-bank 的 multi_choice）改为「勾选 + 确认」：
///   点选项只切换勾选状态（绿框高亮），全勾对了再点「确认」判定。
class ChoicePad extends StatelessWidget {
  const ChoicePad({super.key, required this.game, required this.height});

  final KousuanBattleGame game;
  final double height;

  /// 四个选项的底色，让按钮之间有区分度但不刺眼
  static const _tints = <Color>[
    Color(0xFFFFF6DC), // 奶油黄
    Color(0xFFE7F6E1), // 浅草绿
    Color(0xFFE4F4FD), // 浅天蓝
    Color(0xFFFDEBE4), // 浅蜜桃
  ];
  static const _borders = <Color>[
    AppColors.goldDeep,
    Color(0xFF6CB24A),
    AppColors.skyDeep,
    Color(0xFFE08B5A),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        child: ValueListenableBuilder<BattleState>(
          valueListenable: game.state,
          builder: (context, s, _) {
            final options = s.options;
            // v0.17.4：防乱答冷静倒计时（锁定时禁用答题区并提示）
            return ValueListenableBuilder<int>(
              valueListenable: game.answerLockSecondsLeft,
              builder: (context, lockLeft, _) {
                final locked = lockLeft > 0;
                final body = s.question.isMultiChoice
                    ? _multiBody(s, options, locked)
                    : _singleBody(s, options, locked);
                if (!locked) return body;
                return Column(
                  children: [
                    Expanded(child: body),
                    Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3D6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFFE0B050), width: 2),
                      ),
                      child: Text(
                        L10n.I.t('😄 答太快啦，先想一想再选（$lockLeft 秒）', '😄 Too quick! Think first ($lockLeft s)'),
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF8A5A1A)),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  // ── 单选题主体 ──
  Widget _singleBody(BattleState s, List<int> options, bool locked) {
    return Row(
      children: [
        for (int i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _OptionButton(
              key: ValueKey('option_${s.question.customOptions != null ? s.question.customOptions![options[i]] : options[i]}'),
              value: options[i],
              label: s.question.customOptions != null
                  ? s.question.customOptions![options[i]]
                  : '${options[i]}',
              tint: _tints[i % _tints.length],
              border: _borders[i % _borders.length],
              enabled: s.isAwaitingAnswer && !locked,
              onTap: () => game.chooseOption(options[i]),
            ),
          ),
        ],
      ],
    );
  }

  // ── v0.17.1：多选题主体（按题 key 重建，勾选状态随换题清零） ──
  Widget _multiBody(BattleState s, List<int> options, bool locked) {
    return _MultiChoiceRow(
      key: ValueKey('multi_${s.question.key}'),
      game: game,
      options: options,
      labels: [
        for (final i in options)
          s.question.customOptions != null
              ? s.question.customOptions![i]
              : '$i',
      ],
      enabled: s.isAwaitingAnswer && !locked,
    );
  }
}

/// v0.17.1：多选题行——选项可勾选（高亮），点「确认」后判定
class _MultiChoiceRow extends StatefulWidget {
  const _MultiChoiceRow({
    super.key,
    required this.game,
    required this.options,
    required this.labels,
    required this.enabled,
  });

  final KousuanBattleGame game;
  final List<int> options;
  final List<String> labels;
  final bool enabled;

  @override
  State<_MultiChoiceRow> createState() => _MultiChoiceRowState();
}

class _MultiChoiceRowState extends State<_MultiChoiceRow> {
  final Set<int> _selected = <int>{};

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              for (int i = 0; i < widget.options.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _MultiOptionButton(
                    label: widget.labels[i],
                    selected: _selected.contains(widget.options[i]),
                    enabled: widget.enabled,
                    onTap: () => setState(() {
                      final v = widget.options[i];
                      _selected.contains(v)
                          ? _selected.remove(v)
                          : _selected.add(v);
                    }),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _selected.isEmpty
                  ? Colors.grey.shade400
                  : const Color(0xFF5EC25A),
            ),
            onPressed: _selected.isEmpty || !widget.enabled
                ? null
                : () => widget.game.confirmMultiAnswer(_selected.toSet()),
            icon: const Icon(Icons.check_circle_outline, size: 20),
            label: Text(
              _selected.isEmpty ? L10n.I.t('先勾选答案', 'Select an answer first') : L10n.I.t('确认（已选 ${_selected.length} 项）', 'Confirm (${_selected.length} selected)'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }
}

/// 多选题的勾选按钮：选中时绿框加粗 + 打勾角标
class _MultiOptionButton extends StatelessWidget {
  const _MultiOptionButton({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      checked: selected,
      label: L10n.I.t('选项 $label', 'Option $label'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 90),
          scale: selected ? 0.96 : 1.0,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: enabled ? 1 : 0.55,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xFFDCF2D2)
                    : const Color(0xFFF7F5EE),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected
                      ? const Color(0xFF3E7A3A)
                      : Colors.black12,
                  width: selected ? 3.5 : 2,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 26,
                        height: 1.0,
                        fontWeight: FontWeight.w900,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  if (selected)
                    const Positioned(
                      top: 2,
                      right: 4,
                      child: Icon(Icons.check_circle,
                          size: 20, color: Color(0xFF3E7A3A)),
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

class _OptionButton extends StatefulWidget {
  const _OptionButton({
    super.key,
    required this.value,
    required this.label,
    required this.tint,
    required this.border,
    required this.enabled,
    required this.onTap,
  });

  final int value;

  /// v0.17：按钮显示文本——口算题显示数值；文字题显示选项内容
  final String label;
  final Color tint;
  final Color border;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_OptionButton> createState() => _OptionButtonState();
}

class _OptionButtonState extends State<_OptionButton> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: L10n.I.t('选项 ${widget.label}', 'Option ${widget.label}'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _setDown(true) : null,
        onTapCancel: () => _setDown(false),
        onTapUp: (_) => _setDown(false),
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 90),
          scale: _down ? 0.96 : 1.0,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: widget.enabled ? 1 : 0.55,
            child: Container(
              // 儿童手指容错：高度至少 56dp
              constraints: const BoxConstraints(minHeight: 56),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.tint,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _down ? widget.border : Colors.white,
                  width: _down ? 3.5 : 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.border.withOpacity(0.20),
                    blurRadius: _down ? 2 : 8,
                    offset: Offset(0, _down ? 1 : 4),
                    blurStyle: BlurStyle.normal,
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.0,
                    fontWeight: FontWeight.w900,
                    color: AppColors.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
