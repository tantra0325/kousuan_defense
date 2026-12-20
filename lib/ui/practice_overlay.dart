import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../audio/haptic.dart';
import '../math/question_generator.dart';
import 'theme.dart';

/// ===================================================================
/// 阶段 4B：错题重练（结算页「再练一练」弹出的全屏面板）
/// ===================================================================
///
/// 把本关答错的题按顺序重做一遍（四选一）：
///  · 答错不记录新错题，只是温和提示 + 重新作答，直到答对才进下一题；
///  · 全部答对后弹出完成面板，可选「清出错题本」或「保留」。
class PracticeOverlay extends StatefulWidget {
  const PracticeOverlay({
    super.key,
    required this.questions,
    required this.onFinish, // 全部答对后回调（参数 = 本次答对题的 key）
  });

  final List<Question> questions;
  final void Function(Set<String> clearedKeys) onFinish;

  @override
  State<PracticeOverlay> createState() => _PracticeOverlayState();
}

class _PracticeOverlayState extends State<PracticeOverlay> {
  late final QuestionGenerator _gen = QuestionGenerator();
  late List<int> _options;
  int _index = 0;
  bool _answeredWrongThisRound = false;

  @override
  void initState() {
    super.initState();
    _nextOptions();
  }

  void _nextOptions() {
    final q = widget.questions[_index];
    _options = _gen.optionsFor(q);
    _answeredWrongThisRound = false;
  }

  void _choose(int value) {
    final q = widget.questions[_index];
    if (value != q.answer) {
      // 重练答错：温和提示，重新选（不记错题本、不扣任何东西）
      Haptics.selection();
      setState(() => _answeredWrongThisRound = true);
      return;
    }
    Haptics.light();
    if (_index < widget.questions.length - 1) {
      setState(() {
        _index++;
        _nextOptions();
      });
    } else {
      widget.onFinish(
        widget.questions.map((q) => q.key).toSet(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.questions[_index];
    return Material(
      type: MaterialType.transparency,
      child: Container(
        color: Colors.black.withOpacity(0.5),
        alignment: Alignment.center,
        child: Container(
          margin: const EdgeInsets.all(18),
          padding: const EdgeInsets.all(20),
          constraints: const BoxConstraints(maxWidth: 760),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                L10n.I.t('再练一练 · 第 ${_index + 1} / ${widget.questions.length} 题', 'Practice · ${_index + 1} / ${widget.questions.length}'),
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF6B7A63)),
              ),
              const SizedBox(height: 14),
              Text(
                '${q.text} = ?',
                style:
                    const TextStyle(fontSize: 42, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              // 答错提示（温和，不惩罚）
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: _answeredWrongThisRound ? 1 : 0,
                child: Text(
                  L10n.I.t('再想一想哦～', 'Think again～'),
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFE08B5A)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (int i = 0; i < _options.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 60,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: practiceTints[i],
                            foregroundColor: AppColors.text,
                          ),
                          onPressed: () => _choose(_options[i]),
                          child: Text('${_options[i]}',
                              style: const TextStyle(
                                  fontSize: 26, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 重练面板的四个选项底色（与 ChoicePad 同色系）
const practiceTints = <Color>[
  Color(0xFFFFF6DC),
  Color(0xFFE7F6E1),
  Color(0xFFE4F4FD),
  Color(0xFFFDEBE4),
];
