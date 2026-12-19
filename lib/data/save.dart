import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../math/question_generator.dart'; // 阶段 6：题库解析
import 'economy.dart'; // PlantSave 定义在 economy.dart（Dart 允许循环导入）

/// ===================================================================
/// 阶段 4B：统一存档（需求指定文件 lib/data/save.dart）
/// ===================================================================
///
/// 全局单例 [SaveStore.instance]，save() / load() / reset() 三个入口。
/// 字段覆盖：最高关卡、当前关卡、金币、植物布局与等级、静音、震动、
/// 引导已完成、错题本、家长设置项、累计答对题数。
///
/// 阶段 2/3 的 EconomyStore 也改为把数据写到这里（同一个 prefs 键），
/// 全部状态只有一个落盘点，杀 APP 重开后统一恢复。
class SaveStore {
  SaveStore._();

  /// 全局单例
  static final SaveStore instance = SaveStore._();

  static const String _prefsKey = 'ksd_save_v1';
  static const String _legacyEconomyKey = 'ksd_economy_v2';

  static const int startingCoins = 20;

  // —— 关卡（阶段 3） ——
  int currentLevel = 1;
  int maxLevelReached = 1;

  // —— 金币与植物（阶段 2，镜像自 EconomyStore） ——
  int coins = startingCoins;
  List<PlantSave> plants = <PlantSave>[];

  // —— 设置（阶段 4A / 4B） ——
  bool muted = false;

  // —— 阶段 6：音频音量（0~1，默认值与 AudioManager.default* 保持一致）——
  double bgmVolume = 0.32;
  double sfxVolume = 0.85;
  bool hapticsOn = true;
  bool onboardingDone = false; // 新手引导已完成

  // —— 家长设置 ——
  /// 题目类型开关（按难度档位过滤）：加减 / 乘法 / 混合
  bool allowAddSub = true;
  bool allowMul = true;
  bool allowMixed = true;

  /// 答题限时（默认关）：开启后 30 秒/题，超时算答错换题但不扣心
  bool timerEnabled = false;
  static const int questionTimeLimitSeconds = 30;

  /// 需求：每关时长（分钟），默认 5 分钟，家长可在设置页调整。
  /// 0 = 不限时；可选 0 / 3 / 5 / 8 / 10。
  /// 时间到没清完僵尸 = 本关失败，可原地重试。
  int levelTimeLimitMinutes = 5;
  static const List<int> levelTimeChoices = [0, 3, 5, 8, 10];

  // —— 统计 ——
  int totalCorrect = 0; // 累计答对题数

  // —— 需求 5：家长可调的难度系数（1.0 = 原始难度）——
  /// 僵尸数量系数（0.5 ~ 2.0）
  double plantCountMul = 1.0;

  /// 僵尸血量系数（0.5 ~ 3.0）
  double zombieHpMul = 1.0;

  /// 僵尸移动速度系数（0.5 ~ 1.8）
  double zombieSpeedMul = 1.0;

  /// 测试/家长「恢复默认」用：三项难度系数归位
  void resetDifficultyMul() {
    plantCountMul = 1.0;
    zombieHpMul = 1.0;
    zombieSpeedMul = 1.0;
  }

  // —— 阶段 6：家长导入的自定义题库 ——
  /// 原始 JSON 文本（落盘用）；空串 = 未导入
  String customBankJson = '';

  /// 解析后的题库（运行时用）；失败或未导入时为 null
  List<Question>? get customBank => customBankJson.isEmpty
      ? null
      : QuestionGenerator.parseBankJson(customBankJson);

  // —— v0.17：三科独立题库 + 学科多选 ——
  /// 英语 / 语文题库 JSON（口算沿用上面的 customBankJson，兼容旧档）
  String bankEnglishJson = '';
  String bankChineseJson = '';

  /// 启用的学科（家长多选；空 = 只出内置口算）
  Set<Subject> practiceSubjects = {};

  // —— v0.17.3：关卡调试（试练任意关，不影响进度） ——
  /// true = 正在试练调试关卡；战斗结束不推进关卡、不落盘。
  /// 瞬态字段，**不写入存档**（_fromJson 也不会碰它）。
  bool debugLevelActive = false;

  /// v0.17.8：正在试练的关卡号（瞬态，不写入存档）。
  /// 用于按「通关 1~N-1 关」还原该关对应的植物解锁条件。
  int debugLevel = 0;

  /// 试练期间暂停一切 prefs 落盘（内存改动不写入磁盘），
  /// 退出试练时用快照整体回滚再恢复落盘。
  bool get debugSuspendSaving => debugLevelActive;

  /// 用外部快照整体恢复内存状态（关卡调试退出时回滚进度）
  void applyJson(Map<String, dynamic> d) => _fromJson(d);

  /// v0.17.8：植物解锁判断用的「有效通过关数」。
  /// 试练第 N 关 = 拥有通关 N-1 关后的解锁条件（与用户正常打到第 N 关
  /// 时的植物可用范围完全一致）；非试练按用户自身进度。
  int get effectiveMaxBeaten =>
      debugLevelActive ? (debugLevel - 1).clamp(0, 1 << 30) : maxLevelReached;

  String bankJsonOf(Subject s) => switch (s) {
        Subject.math => customBankJson,
        Subject.english => bankEnglishJson,
        Subject.chinese => bankChineseJson,
      };

  void setBankJson(Subject s, String json) => switch (s) {
        Subject.math => customBankJson = json,
        Subject.english => bankEnglishJson = json,
        Subject.chinese => bankChineseJson = json,
      };

  /// v0.17.2：叠加导入——把 [incomingRaw] 里的题目并入该科已有题库，
  /// **不覆盖**已有题；按题目内容去重（同 stem+options 或同算式只留一份）。
  ///
  /// 返回 (是否成功, 新增题数, 合并后总题数)。
  /// 成功时该科题库 JSON 会被重写为 wb-quiz-bank 归一化格式
  /// （原有的 explanation / readText 等字段原样保留）。
  (bool, int, int) mergeBankJson(Subject subject, String incomingRaw) {
    final parsed =
        QuestionGenerator.parseBankForImport(incomingRaw);
    if (parsed == null || parsed.questions.isEmpty) return (false, 0, 0);

    // 已有题目：条目与解析结果一一对应（解析通过说明全部条目合法），
    // 用原始对象保留 explanation / readText 等全部字段
    final items = <Map<String, dynamic>>[];
    final seenKeys = <String>{};
    final existingJson = bankJsonOf(subject);
    if (existingJson.isNotEmpty) {
      try {
        final oldDecoded = jsonDecode(existingJson) as Map<String, dynamic>;
        final oldItems = oldDecoded['questions'];
        final oldBank =
            QuestionGenerator.parseBankJson(existingJson, subject: subject);
        if (oldItems is List && oldBank != null) {
          for (int i = 0; i < oldItems.length && i < oldBank.length; i++) {
            final it = oldItems[i];
            if (seenKeys.add(oldBank[i].key)) {
              items.add(it is Map<String, dynamic> ? it : _questionToWbItem(oldBank[i]));
            }
          }
        }
      } catch (_) {}
    }
    // 并入新题（按 key 去重，只加新题不动旧题）；
    // 导入内容是 wb-quiz-bank 时用原始条目，保留 explanation / readText
    final incomingRawItems = <Map<String, dynamic>>[];
    try {
      final d = jsonDecode(incomingRaw) as Map<String, dynamic>;
      final l = d['questions'];
      if (l is List &&
          l.length == parsed.questions.length &&
          l.isNotEmpty &&
          l.first is Map &&
          (l.first as Map).containsKey('stem')) {
        incomingRawItems.addAll(l.whereType<Map<String, dynamic>>());
      }
    } catch (_) {}
    int added = 0;
    for (int i = 0; i < parsed.questions.length; i++) {
      final q = parsed.questions[i];
      if (seenKeys.add(q.key)) {
        items.add(i < incomingRawItems.length
            ? incomingRawItems[i]
            : _questionToWbItem(q));
        added++;
      }
    }
    if (items.length > 500) items.removeRange(500, items.length);
    final merged = jsonEncode({
      'format': 'wb-quiz-bank',
      'version': '1.0',
      'subject': subject.name,
      'questions': items,
    });
    setBankJson(subject, merged);
    return (true, added, items.length);
  }

  /// 把一道题写成 wb-quiz-bank 条目（保内容不保原始排版）
  static Map<String, dynamic> _questionToWbItem(Question q) {
    if (q.isMultiChoice) {
      return {
        'type': 'multi_choice',
        'stem': q.customText,
        'options': q.customOptions,
        'answers': q.multiAnswers,
      };
    }
    if (q.isTextQuestion) {
      return {
        'type': 'single_choice',
        'stem': q.customText,
        'options': q.customOptions,
        'answer': q.answer,
      };
    }
    return {
      'a': q.a,
      'op': const ['+', '−', '×', '÷'][q.op.index],
      'b': q.b,
      'answer': q.answer,
    };
  }

  /// 各学科已导入题库（供出题器消费）；未导入的学科不在表里
  Map<Subject, List<Question>> get bankBySubject {
    final m = <Subject, List<Question>>{};
    for (final s in Subject.values) {
      final json = bankJsonOf(s);
      if (json.isEmpty) continue;
      final bank = QuestionGenerator.parseBankJson(json, subject: s);
      if (bank != null) m[s] = bank;
    }
    return m;
  }

  /// 学科多选的持久化编解码
  String get practiceSubjectsJson =>
      practiceSubjects.map((s) => s.name).join(',');

  set practiceSubjectsJson(String v) => practiceSubjects = {
        for (final name in v.split(','))
          if (name.isNotEmpty && Subject.values.any((s) => s.name == name))
            Subject.values.firstWhere((s) => s.name == name),
      };

  // —— 错题本（阶段 4B） ——
  final List<WrongBookEntry> wrongBook = <WrongBookEntry>[];

  bool _loaded = false;
  bool get isLoaded => _loaded;

  Timer? _debounce;

  /// 读档：没有存档时保持初始值（新档）
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        _fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('[Save] 读档失败，按新档开始：$e');
    }
    _loaded = true;
  }

  /// 立即落盘
  Future<void> save() async {
    // v0.17.3：关卡调试期间不落盘（退出试练时整体回滚，进度不受影响）
    if (debugSuspendSaving) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(toJson()));
    } catch (e) {
      debugPrint('[Save] 存档失败：$e');
    }
  }

  /// 防抖落盘（答题 / 种植等高频操作用）
  void scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), save);
  }

  /// 立即落盘并清掉防抖尾巴（退出 / dispose 时用，
  /// 避免留下 pending Timer 影响测试与重复写入）
  Future<void> saveNow() async {
    _debounce?.cancel();
    _debounce = null;
    await save();
  }

  /// 重置：回到初始状态（家长设置的「重置进度」用）。
  /// 顺带清掉旧版 economy 键，避免残留。
  Future<void> reset() async {
    currentLevel = 1;
    maxLevelReached = 1;
    coins = startingCoins;
    plants = <PlantSave>[];
    muted = false;
    hapticsOn = true;
    bgmVolume = 0.32; // 阶段 6：重置一并回默认音量
    sfxVolume = 0.85;
    onboardingDone = false;
    allowAddSub = true;
    allowMul = true;
    allowMixed = true;
    timerEnabled = false;
    levelTimeLimitMinutes = 5; // 需求：每关时长回默认 5 分钟
    totalCorrect = 0;
    customBankJson = ''; // 阶段 6：重置进度一并清空自定义题库
    bankEnglishJson = ''; // v0.17：清空三科题库
    bankChineseJson = '';
    practiceSubjects = {};
    debugLevelActive = false; // v0.17.3：重置顺带退出试练模式
    debugLevel = 0; // v0.17.8：顺带清试练关卡号
    plantCountMul = 1.0;
    zombieHpMul = 1.0;
    zombieSpeedMul = 1.0;
    wrongBook.clear();
    _debounce?.cancel();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
      await prefs.remove(_legacyEconomyKey);
    } catch (_) {}
    await save();
  }

  Map<String, dynamic> toJson() => {
        'level': currentLevel,
        'maxLevel': maxLevelReached,
        'coins': coins,
        'plants': [for (final p in plants) p.toJson()],
        'muted': muted,
        'hapticsOn': hapticsOn,
        'bgmVolume': bgmVolume, // 阶段 6
        'sfxVolume': sfxVolume,
        'onboardingDone': onboardingDone,
        'allowAddSub': allowAddSub,
        'allowMul': allowMul,
        'allowMixed': allowMixed,
        'timerEnabled': timerEnabled,
        'levelTimeLimitMinutes': levelTimeLimitMinutes, // 需求：每关时长
        'totalCorrect': totalCorrect,
        'customBankJson': customBankJson, // 阶段 6
        'bankEnglishJson': bankEnglishJson, // v0.17：三科题库
        'bankChineseJson': bankChineseJson,
        'practiceSubjects': practiceSubjectsJson,
        'plantCountMul': plantCountMul, // 需求 5：难度系数
        'zombieHpMul': zombieHpMul,
        'zombieSpeedMul': zombieSpeedMul,
        'wrongBook': [for (final w in wrongBook) w.toJson()],
      };

  void _fromJson(Map<String, dynamic> d) {
    currentLevel = (d['level'] as num?)?.toInt() ?? 1;
    maxLevelReached = (d['maxLevel'] as num?)?.toInt() ?? 1;
    coins = (d['coins'] as num?)?.toInt() ?? startingCoins;
    plants = (d['plants'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PlantSave.fromJson)
        .toList();
    muted = (d['muted'] as bool?) ?? false;
    // 阶段 6：旧存档没有这两个字段 → 补默认值，不报错
    bgmVolume = ((d['bgmVolume'] as num?)?.toDouble() ?? 0.32).clamp(0.0, 1.0);
    sfxVolume = ((d['sfxVolume'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0);
    hapticsOn = (d['hapticsOn'] as bool?) ?? true;
    onboardingDone = (d['onboardingDone'] as bool?) ?? false;
    allowAddSub = (d['allowAddSub'] as bool?) ?? true;
    allowMul = (d['allowMul'] as bool?) ?? true;
    allowMixed = (d['allowMixed'] as bool?) ?? true;
    timerEnabled = (d['timerEnabled'] as bool?) ?? false;
    // 需求：旧存档没有该字段 → 默认 5 分钟，不报错
    levelTimeLimitMinutes = (d['levelTimeLimitMinutes'] as num?)?.toInt() ?? 5;
    totalCorrect = (d['totalCorrect'] as num?)?.toInt() ?? 0;
    customBankJson = (d['customBankJson'] as String?) ?? ''; // 阶段 6
    bankEnglishJson = (d['bankEnglishJson'] as String?) ?? ''; // v0.17
    bankChineseJson = (d['bankChineseJson'] as String?) ?? '';
    practiceSubjectsJson = (d['practiceSubjects'] as String?) ?? '';
    plantCountMul = (d['plantCountMul'] as num?)?.toDouble() ?? 1.0;
    zombieHpMul = (d['zombieHpMul'] as num?)?.toDouble() ?? 1.0;
    zombieSpeedMul = (d['zombieSpeedMul'] as num?)?.toDouble() ?? 1.0;
    wrongBook
      ..clear()
      ..addAll((d['wrongBook'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WrongBookEntry.fromJson));
  }
}

/// ===================================================================
/// 错题本条目：一道答错过的题 + 次数 + 最近答错时间
/// ===================================================================
class WrongBookEntry {
  WrongBookEntry({
    required this.a,
    required this.b,
    required this.op,
    required this.answer,
    required this.wrongCount,
    required this.lastWrongAtMs,
    this.text,
    this.options,
    this.multiAnswers,
  });

  final int a;
  final int b;
  final String op; // '+' '-' '×' '÷'
  final int answer;
  int wrongCount;
  int lastWrongAtMs; // 毫秒时间戳（淘汰排序用）

  /// v0.17.4：文字题题面（非 null = 文字题条目，英语/语文/题库题）
  final String? text;

  /// v0.17.4：文字题选项（与 Question.customOptions 对应）
  final List<String>? options;

  /// v0.17.4：多选题正确项索引（null = 单选）
  final List<int>? multiAnswers;

  bool get isText => text != null;

  /// 唯一键：与 Question.key 的格式保持一致
  /// （口算 a + opIndex + b；文字题 T:题面#答案 或 T:题面#M0,2）
  String get key {
    if (!isText) return '$a$opIndex$b';
    if (multiAnswers != null && multiAnswers!.length > 1) {
      final sorted = multiAnswers!.toList()..sort();
      return 'T:$text#M${sorted.join(",")}';
    }
    return 'T:$text#$answer';
  }

  int get opIndex => const ['+', '−', '×', '÷'].indexOf(op);

  /// v0.17.4：从任意 Question 建条目（文字题带题面与选项）
  factory WrongBookEntry.fromQuestion(
    Question q, {
    required int wrongCount,
    required int lastWrongAtMs,
  }) =>
      WrongBookEntry(
        a: q.a,
        b: q.b,
        op: const ['+', '−', '×', '÷'][q.op.index],
        answer: q.answer,
        wrongCount: wrongCount,
        lastWrongAtMs: lastWrongAtMs,
        text: q.customText,
        options: q.customOptions?.toList(),
        multiAnswers: q.multiAnswers?.toList(),
      );

  /// v0.17.4：还原成 Question（重练面板使用；文字题带题面与选项）
  Question toQuestion() {
    if (!isText) {
      return Question(a, b, _opOf(op), answer);
    }
    return Question(0, 0, Op.add, answer,
        customText: text,
        customOptions: options == null ? null : List.unmodifiable(options!),
        multiAnswers:
            multiAnswers == null ? null : List.unmodifiable(multiAnswers!));
  }

  static Op _opOf(String symbol) => switch (symbol) {
        '+' => Op.add,
        '−' => Op.sub,
        '×' => Op.mul,
        _ => Op.div,
      };

  factory WrongBookEntry.fromJson(Map<String, dynamic> d) => WrongBookEntry(
        a: (d['a'] as num?)?.toInt() ?? 0,
        b: (d['b'] as num?)?.toInt() ?? 0,
        op: (d['op'] as String?) ?? '+',
        answer: (d['answer'] as num?)?.toInt() ?? 0,
        wrongCount: (d['wrongCount'] as num?)?.toInt() ?? 1,
        lastWrongAtMs: (d['lastWrongAtMs'] as num?)?.toInt() ?? 0,
        text: d['text'] as String?,
        options: (d['options'] as List<dynamic>?)?.map((e) => '$e').toList(),
        multiAnswers: (d['answers'] as List<dynamic>?)
            ?.map((e) => (e as num).toInt())
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'a': a,
        'b': b,
        'op': op,
        'answer': answer,
        'wrongCount': wrongCount,
        'lastWrongAtMs': lastWrongAtMs,
        if (text != null) 'text': text,
        if (options != null) 'options': options,
        if (multiAnswers != null) 'answers': multiAnswers,
      };
}
