import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // 需求 5：家长页切竖屏

import '../audio/audio_manager.dart';
import '../audio/haptic.dart';
import '../math/question_generator.dart';
import '../l10n/strings.dart';
import '../l10n/lang_store.dart'; // 阶段 6：题库解析
import 'theme.dart'; // BigButton（v0.17.2 统一导入按钮）
import '../data/save.dart';
import '../data/level.dart'; // v0.17.3：LevelCatalog.totalLevels（关卡调试）

/// ===================================================================
/// 阶段 4B：家长设置（需求指定文件 lib/ui/parent_settings.dart）
/// ===================================================================
///
/// 入口在暂停菜单的「家长入口」按钮上：**长按 3 秒**才能进入，
/// 防止孩子误入（长按过程中按钮上显示进度条）。
///
/// 可配置项（全部持久化到统一存档）：
///  · 题目类型开关：加减 / 乘法 / 混合
///  · 答题限时（30 秒/题，超时算答错但不扣心）
///  · 音效开关、震动开关（与 4A 状态实时同步）
///  · 重置进度（二次确认）
class ParentGateButton extends StatefulWidget {
  const ParentGateButton({super.key, required this.onUnlocked});

  /// 长按 3 秒成功后回调（GamePage 打开家长设置页）
  final VoidCallback onUnlocked;

  @override
  State<ParentGateButton> createState() => _ParentGateButtonState();
}

class _ParentGateButtonState extends State<ParentGateButton> {
  double _progress = 0; // 0~1
  bool _holding = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (_) => _startHold(),
      onLongPressEnd: (_) => _cancelHold(),
      onLongPressCancel: _cancelHold,
      child: Column(
        children: [
          Text(
            L10n.I.t('按住 3 秒进入家长设置', 'Hold 3s to open Parent Settings'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _holding ? const Color(0xFF5EC25A) : Colors.white70,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _holding ? _progress : 0,
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor:
                  const AlwaysStoppedAnimation(Color(0xFF5EC25A)),
            ),
          ),
        ],
      ),
    );
  }

  void _startHold() {
    setState(() => _holding = true);
    _progress = 0;
    _tick();
  }

  /// 用帧推进模拟进度（无需动画控制器，逻辑简单可靠）
  Future<void> _tick() async {
    const step = Duration(milliseconds: 100);
    while (_holding && _progress < 1.0) {
      await Future.delayed(step);
      if (!mounted || !_holding) return;
      setState(() => _progress += 0.1 / 3);
    }
    if (_holding && _progress >= 1.0 && mounted) {
      _holding = false;
      Haptics.medium();
      widget.onUnlocked();
    }
  }

  void _cancelHold() {
    if (!_holding) return;
    _holding = false;
    if (mounted) setState(() => _progress = 0);
  }
}

/// 家长设置页（模态全屏）
class ParentSettingsPage extends StatefulWidget {
  const ParentSettingsPage({
    super.key,
    required this.onReset,
    this.onStartDebugLevel,
  });

  /// 「重置进度」二次确认后的回调（GamePage 负责清档并回到初始状态）
  final Future<void> Function() onReset;

  /// v0.17.3：关卡调试——试练指定关卡（GamePage 负责快照/回滚，不影响进度）
  final void Function(int level)? onStartDebugLevel;

  @override
  State<ParentSettingsPage> createState() => _ParentSettingsPageState();
}

class _ParentSettingsPageState extends State<ParentSettingsPage> {
  /// v0.17.3：关卡调试选中的关卡号（1 ~ totalLevels）
  int _debugLevel = 1;

  /// 需求 5：家长入口是唯一允许竖屏的页面（手机横着拿看滑块很别扭，
  /// 竖屏一屏能看全三项系数）。退出时立刻切回横屏，游戏里不会闪。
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
    // 恢复横屏锁定（与 main.dart 保持一致）
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  /// v0.17.2：统一导入——一个输入框贴三科 JSON，软件按 subject 字段
  /// 自动分类存储；**叠加导入**（不覆盖已有题，按题目内容去重）。
  void _importBank(String raw) {
    final parsed = QuestionGenerator.parseBankForImport(raw);
    if (parsed == null) {
      _snack('${L10n.I.t('格式不对哦：', 'Wrong format: ')}单选 {"stem":"..","options":[..],"answer":索引}；'
          '${L10n.I.t('多选用 "answers":[索引,..]，文件头带 "subject":"english" 等字段。', 'Multi-choice uses "answers":[idx,..], header "subject":"english" etc.')}'
          '${L10n.I.t('可先点「复制导入模板」', 'You can tap Copy Template first')}');
      return;
    }
    final subject = parsed.subject;
    final (ok, added, total) =
        SaveStore.instance.mergeBankJson(subject, raw);
    if (!ok) {
      _snack(L10n.I.t('导入失败：题目条目没能解析出来', 'Import failed: could not parse questions'));
      return;
    }
    _save();
    final effective = total >= 3 ? '' : L10n.I.t('（该科累计 $total 题，满 3 题生效）', '($total questions total, needs 3 to take effect)');
    _snack(added == 0
        ? L10n.I.t('${subject.localizedLabel}题库没有新增（题目已存在），共 $total 题', 'No new ${subject.localizedLabel} questions (already exist), $total total')
        : L10n.I.t('✅ 并入${subject.localizedLabel}题库 $added 题，累计 $total 题$effective', '✅ Added $added to ${subject.localizedLabel} bank, $total total$effective'));
    setState(() {});
  }

  /// v0.17：把某科题库 JSON 复制到剪贴板（导出）
  Future<void> _exportBank(Subject subject) async {
    final raw = SaveStore.instance.bankJsonOf(subject);
    if (raw.isEmpty) {
      _snack(L10n.I.t('${subject.localizedLabel}还没有导入题库', 'No ${subject.localizedLabel} bank imported yet'));
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    _snack(L10n.I.t('✅ ${subject.localizedLabel}题库已复制到剪贴板，可粘贴保存为 JSON 文件', '✅ ${subject.localizedLabel} bank copied to clipboard, paste to save as JSON'));
  }

  /// v0.17：删除某科题库
  Future<void> _deleteBank(Subject subject) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L10n.I.t('删除${subject.localizedLabel}题库？', 'Delete ${subject.localizedLabel} bank?')),
        content: Text(L10n.I.t('删除后出题回到内置题，无法恢复。', 'Questions revert to built-in after deletion. Cannot undo.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(L10n.I.t('先不删', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(L10n.I.t('确定删除', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => SaveStore.instance.setBankJson(subject, ''));
    _save();
    _snack(L10n.I.t('已删除${subject.localizedLabel}题库', '${subject.localizedLabel} bank deleted'));
  }

  /// v0.17.1：复制导入模板到剪贴板（对齐示例题库.zip 的 wb-quiz-bank v1.0 格式）
  Future<void> _copyTemplate(Subject subject) async {
    const tpl = <Subject, String>{
      Subject.math:
          '{"format":"wb-quiz-bank","version":"1.0","subject":"math",'
          '"title":"我的数学题库","questions":['
          '{"id":"ma-001","type":"single_choice","stem":"38 + 27 = ?",'
          '"options":["55","65","75"],"answer":1,'
          '"explanation":["个位 8+7=15 进 1","十位 3+2+1=6"]},'
          '{"id":"ma-002","type":"single_choice","stem":"小明有 24 颗糖，又买 15 颗，一共多少颗？",'
          '"options":["39颗","49颗","29颗"],"answer":0},'
          '{"id":"ma-003","type":"multi_choice","stem":"下面哪些算式的结果是 10？",'
          '"options":["4 + 6","15 - 4","2 × 5","12 - 3"],"answers":[0,2]}]}',
      Subject.english:
          '{"format":"wb-quiz-bank","version":"1.0","subject":"english",'
          '"title":"我的英语题库","questions":['
          '{"id":"en-001","type":"single_choice","stem":"“大象”的英文是？",'
          '"options":["elephant","tiger","lion"],"answer":0},'
          '{"id":"en-002","type":"single_choice","stem":"“面包”的英文是？",'
          '"options":["bread","rice","cake"],"answer":0},'
          '{"id":"en-003","type":"multi_choice","stem":"下面哪些是水果？",'
          '"options":["apple","carrot","banana","potato"],"answers":[0,2]}]}',
      Subject.chinese:
          '{"format":"wb-quiz-bank","version":"1.0","subject":"chinese",'
          '"title":"我的语文题库","questions":['
          '{"id":"cn-001","type":"single_choice","stem":"“花”的正确读音是？",'
          '"options":["huā","huà","fā"],"answer":0},'
          '{"id":"cn-002","type":"single_choice","stem":"床前明___光，填哪个字？",'
          '"options":["月","日","星"],"answer":0},'
          '{"id":"cn-003","type":"multi_choice","stem":"下面哪些字是三点水旁？",'
          '"options":["河","海","山","沙"],"answers":[0,1,3]}]}',
    };
    await Clipboard.setData(ClipboardData(text: tpl[subject]!));
    _snack(L10n.I.t('✅ ${subject.localizedLabel}模板已复制（wb-quiz-bank 格式），粘贴到输入框修改后导入', '✅ ${subject.localizedLabel} template copied (wb-quiz-bank format), paste to edit and import'));
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 16)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
  }

  /// v0.17：练习学科多选（FilterChip，可多科混合出题）
  Widget _subjectSelector(SaveStore s) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.I.t('勾选的学科会混在一起出题（都不勾 = 只出口算内置题）', 'Selected subjects are mixed (none selected = built-in arithmetic only)'),
            style: const TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              for (final subject in Subject.values)
                FilterChip(
                  label: Text(subject.localizedLabel,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  selected: s.practiceSubjects.contains(subject),
                  selectedColor: const Color(0xFFC8E6C0),
                  checkmarkColor: const Color(0xFF3E7A3A),
                  onSelected: (v) {
                    setState(() {
                      v ? s.practiceSubjects.add(subject)
                        : s.practiceSubjects.remove(subject);
                    });
                    _save();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SaveStore.instance;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1E8),
      appBar: AppBar(
        title: Text(L10n.I.t('家长设置', 'Parent Settings'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF3E4A3D),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(L10n.I.t('难度系数', 'Difficulty')),
          _difficultyCard(s),
          _section(L10n.I.t('题目类型', 'Question Types')),
          _switchTile(L10n.I.t('加减法', 'Add / Subtract'), s.allowAddSub, (v) {
            s.allowAddSub = v;
            _save();
          }),
          _switchTile(L10n.I.t('乘法', 'Multiplication'), s.allowMul, (v) {
            s.allowMul = v;
            _save();
          }),
          _switchTile(L10n.I.t('混合运算', 'Mixed'), s.allowMixed, (v) {
            s.allowMixed = v;
            _save();
          }),
          _section(L10n.I.t('答题', 'Answering')),
          _switchTile(L10n.I.t('答题限时（30 秒/题，超时算答错不扣心）', 'Answer timer (30s/question, timeout = wrong, no heart lost)'), s.timerEnabled, (v) {
            s.timerEnabled = v;
            _save();
          }),
          _levelTimeCard(s),
          _section(L10n.I.t('声音与震动', 'Sound & Vibration')),
          // 阶段 6：静音开关（BGM + 音效一起关；震动独立，不受影响）
          _switchTile(L10n.I.t('静音（背景音乐与音效都关）', 'Mute (music and SFX off)'), s.muted, (v) {
            s.muted = v;
            AudioManager.instance.setMuted(v);
            _save();
          }),
          _volumeCard(s),
          _switchTile(L10n.I.t('震动', 'Vibration'), s.hapticsOn, (v) {
            s.hapticsOn = v;
            Haptics.enabled = v;
            _save();
          }),
          _section(L10n.I.t('练习学科（可多选混合出题）', 'Practice Subjects (multi-select to mix)')),
          _subjectSelector(s),
          _section(L10n.I.t('题库管理（统一导入自动分科 · 叠加不覆盖 · 各科可导出/删除）', 'Question Banks (auto-sort · add not overwrite · export/delete each)')),
          _bankCard(),
          _section(L10n.I.t('关卡调试（试练任意关，不影响进度）', 'Level Debug (practice any level, no progress effect)')),
          _debugCard(),
          _section(L10n.I.t('其他', 'Other')),
          ListTile(
            tileColor: const Color(0xFFEAF4E4),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.language, color: AppColors.grassDeep),
            title: Text(L10n.I.t('界面语言', 'Language'),
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w700)),
            subtitle: Text(L10n.I.t('简体中文 / English', '简体中文 / English'),
                style: const TextStyle(fontSize: 14)),
            trailing: Text(L10n.I.isZh ? '中文' : 'English',
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.grassDeep)),
            onTap: () {
              final next = L10n.I.isZh ? AppLang.en : AppLang.zh;
              L10n.I.setLang(next);
              LangStore.save(next);
            },
          ),
          ListTile(
            tileColor: const Color(0xFFFFE9E0),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            title: Text(L10n.I.t('重置进度', 'Reset Progress'),
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB4532B))),
            subtitle: Text(L10n.I.t('清空关卡、金币与错题本', 'Clear levels, coins and wrong-answer book'),
                style: const TextStyle(fontSize: 14)),
            trailing: const Icon(Icons.restart_alt),
            onTap: () => _confirmReset(context),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              L10n.I.t('已设置项会自动保存 · 累计答对 ${s.totalCorrect} 题', 'Settings auto-save · ${s.totalCorrect} correct answers total'),
              style: const TextStyle(fontSize: 14, color: Color(0xFF8A8578)),
            ),
          ),
        ],
      ),
    );
  }

  /// 阶段 6：背景音乐 / 音效两路音量（0~100%，实时生效）
  Widget _volumeCard(SaveStore s) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          _volumeRow(L10n.I.t('背景音乐', 'Background Music'), s.bgmVolume, (v) {
            s.bgmVolume = v;
            AudioManager.instance.setBgmVolume(v); // 拖动过程中实时生效
            _save();
          }),
          _volumeRow(L10n.I.t('音效', 'Sound Effects'), s.sfxVolume, (v) {
            s.sfxVolume = v;
            AudioManager.instance.setSfxVolume(v);
            _save();
          }),
        ],
      ),
    );
  }

  Widget _volumeRow(String label, double value, ValueChanged<double> onChanged) {
    final pct = (value * 100).round();
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(label,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, 1.0),
            divisions: 20, // 5% 一档
            label: '$pct%',
            activeColor: const Color(0xFF5EC25A),
            onChanged: (v) => setState(() => onChanged(v)),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            '$pct%',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  /// 需求 5：三项难度系数滑块（数量 / 血量 / 移动速度）。
  /// 系数直接存存档，战场每次生成僵尸时读取，改完立刻生效（不用重开）。
  Widget _difficultyCard(SaveStore s) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          _sliderRow(
            label: L10n.I.t('僵尸数量', 'Zombie Count'),
            value: s.plantCountMul,
            min: 0.5,
            max: 2.0,
            divisions: 6, // 0.25 一档
            onChanged: (v) {
              s.plantCountMul = v;
              _save();
            },
          ),
          _sliderRow(
            label: L10n.I.t('僵尸血量', 'Zombie HP'),
            value: s.zombieHpMul,
            min: 0.5,
            max: 3.0,
            divisions: 10, // 0.25 一档
            onChanged: (v) {
              s.zombieHpMul = v;
              _save();
            },
          ),
          _sliderRow(
            label: L10n.I.t('移动速度', 'Move Speed'),
            value: s.zombieSpeedMul,
            min: 0.5,
            max: 1.8,
            divisions: 13, // 0.1 一档
            onChanged: (v) {
              s.zombieSpeedMul = v;
              _save();
            },
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  L10n.I.t('1.0 = 原始难度；数值改动立即生效，不用重开。', '1.0 = original difficulty; changes apply instantly, no restart.'),
                  style: const TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    s.plantCountMul = 1.0;
                    s.zombieHpMul = 1.0;
                    s.zombieSpeedMul = 1.0;
                  });
                  _save();
                },
                child: Text(L10n.I.t('恢复默认', 'Restore Defaults')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(label,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: '${value.toStringAsFixed(2)}×',
            activeColor: const Color(0xFF5EC25A),
            onChanged: (v) => setState(() => onChanged(v)),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            '${value.toStringAsFixed(2)}×',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  /// v0.17.2：题库管理卡片——统一输入框导入（按 subject 自动分类），
  /// 三科状态行保留导出 / 模板 / 删除
  Widget _bankCard() {
    final s = SaveStore.instance;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '三科共用一个导入框：JSON 文件头写 "subject":"math / english / chinese"，'
            '软件自动分类存储。单选 {"stem":"题面","options":[..],"answer":索引}；'
            '多选 type="multi_choice" 用 "answers":[0,2]',
            style: TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: BigButton(
              label: L10n.I.t('导入题库（自动分科，叠加不覆盖）', 'Import Bank (auto-sort, add not overwrite)'),
              fontSize: 18,
              minSize: 48,
              onPressed: _showImportDialog,
            ),
          ),
          const SizedBox(height: 4),
          for (final subject in Subject.values) _bankRow(s, subject),
        ],
      ),
    );
  }

  Widget _bankRow(SaveStore s, Subject subject) {
    final bank = s.bankBySubject[subject];
    final imported = bank != null && bank.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: imported ? const Color(0xFFF2FAEF) : const Color(0xFFF7F5EE),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: imported ? const Color(0xFF5EC25A) : Colors.black12,
              width: imported ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  imported
                      ? L10n.I.t('${subject.localizedLabel}：已导入 ${bank.length} 题', '${subject.localizedLabel}: ${bank.length} imported')
                      : L10n.I.t('${subject.localizedLabel}：未导入', '${subject.localizedLabel}: not imported'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                TextButton(
                  onPressed: imported ? () => _exportBank(subject) : null,
                  child: Text(L10n.I.t('导出', 'Export')),
                ),
              ],
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () => _copyTemplate(subject),
                  child: Text(L10n.I.t('复制导入模板', 'Copy Template'),
                      style: const TextStyle(fontSize: 13)),
                ),
                const Spacer(),
                if (imported)
                  TextButton(
                    onPressed: () => _deleteBank(subject),
                    child: Text(L10n.I.t('删除', 'Delete'),
                        style: const TextStyle(color: Color(0xFFB4532B))),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// v0.17.2：统一导入对话框——输入框**每次打开都是空的**（不留存历史
  /// JSON），导入成功后自动清空；重复导入相同题目会自动去重。
  Future<void> _showImportDialog() async {
    final ctrl = TextEditingController(); // 不预填，避免留存历史题库
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L10n.I.t('导入题库（按 subject 自动分科）', 'Import Bank (auto-sort by subject)')),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            maxLines: 12,
            style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              hintText:
                  '{"format":"wb-quiz-bank","version":"1.0","subject":"english",\n'
                  '"questions": [\n'
                  '  {"stem": "“大象”的英文是？", "options": ["elephant","tiger"],\n'
                  '   "answer": 0},\n'
                  '  {"stem": "哪些是水果？", "options": ["apple","carrot","banana"],\n'
                  '   "type": "multi_choice", "answers": [0,2]}\n]}\n'
                  '（subject 可写 math / english / chinese，缺省按口算）',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(L10n.I.t('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(L10n.I.t('导入', 'Import')),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      _importBank(ctrl.text);
    }
    ctrl.dispose();
  }

  /// v0.17.3：关卡调试卡片——滑块选关 + 一键开始试练。
  /// 试练期间不落盘、过关不推进关卡，退出时进度整体回滚。
  /// 需求：每关时长调整（0 = 不限时；可选 0 / 3 / 5 / 8 / 10 分钟）。
  /// 时间到没清完僵尸 = 本关失败，可原地重试。
  Widget _levelTimeCard(SaveStore s) {
    const options = [0, 3, 5, 8, 10];
    String label(int m) => m == 0 ? L10n.I.t('不限时', 'No limit') : L10n.I.t('$m 分钟', '$m min');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.I.t('关卡时长（第 1 关基础值，后续每关 +4%）：当前 ${label(s.levelTimeLimitMinutes)}', 'Level duration (base L1, +4% each level): now ${label(s.levelTimeLimitMinutes)}')
            + L10n.I.t('（时间到没清完僵尸 = 本关失败，可原地重试）', '(Time out with zombies left = level failed, retry in place)'),
            style: const TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in options)
                ChoiceChip(
                  label: Text(label(m)),
                  selected: s.levelTimeLimitMinutes == m,
                  selectedColor: const Color(0xFFC8E6C9),
                  backgroundColor: const Color(0xFFF3EFE6),
                  labelStyle: TextStyle(
                    fontSize: 15,
                    fontWeight: s.levelTimeLimitMinutes == m
                        ? FontWeight.w900
                        : FontWeight.w600,
                    color: s.levelTimeLimitMinutes == m
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFF6D685C),
                  ),
                  onSelected: (_) {
                    setState(() => s.levelTimeLimitMinutes = m);
                    _save();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _debugCard() {
    final saved = SaveStore.instance.currentLevel;
    if (_debugLevel == 1) _debugLevel = saved.clamp(1, LevelCatalog.totalLevels);
    final boss = LevelConfig(_debugLevel).isBoss;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.I.t('当前进度：第 $saved 关 · 共 ${LevelCatalog.totalLevels} 关', 'Progress: level $saved · ${LevelCatalog.totalLevels} levels total')
            + (boss ? L10n.I.t(' · 第 $_debugLevel 关是 BOSS 关', ' · Level $_debugLevel is a BOSS level') : ''),
            style: const TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
          ),
          Slider(
            value: _debugLevel.toDouble(),
            min: 1,
            max: LevelCatalog.totalLevels.toDouble(),
            divisions: LevelCatalog.totalLevels - 1,
            label: L10n.I.t('第 $_debugLevel 关', 'Level $_debugLevel'),
            activeColor: const Color(0xFF5EC25A),
            onChanged: (v) => setState(() => _debugLevel = v.round()),
          ),
          SizedBox(
            width: double.infinity,
            child: BigButton(
              label: L10n.I.t('开始试练第 $_debugLevel 关（不影响进度）', 'Practice level $_debugLevel (no progress effect)'),
              fontSize: 18,
              minSize: 48,
              onPressed: () {
                Navigator.of(context).pop(); // 关闭设置页回到战场
                widget.onStartDebugLevel?.call(_debugLevel);
              },
            ),
          ),
          Text(
            L10n.I.t('试练中顶栏下方有绿色横幅，点「退出试练」立刻回到原进度；', 'During practice a green banner shows; tap Exit Practice to return;')
            + L10n.I.t('试练期间过关不会解锁下一关、金币与植物布局也不会保存。', 'Clearing a practice level unlocks nothing and saves no coins or layout.'),
            style: const TextStyle(fontSize: 13, color: Color(0xFF8A8578)),
          ),
        ],
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(title,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: Color(0xFF8A8578))),
      );

  Widget _switchTile(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      tileColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(title, style: const TextStyle(fontSize: 17)),
      value: value,
      onChanged: (v) {
        setState(() => onChanged(v));
      },
    );
  }

  void _save() {
    SaveStore.instance.scheduleSave();
    setState(() {});
  }

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L10n.I.t('确定重置进度？', 'Reset progress?')),
        content: Text(L10n.I.t('关卡、金币、错题本都会清空，无法恢复。', 'Levels, coins and wrong-answer book will be cleared. Cannot undo.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(L10n.I.t('先不重置', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(L10n.I.t('确定重置', 'Reset')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.onReset();
      if (context.mounted) Navigator.of(context).pop();
    }
  }
}
