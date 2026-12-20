import 'dart:convert' show jsonDecode;
import 'dart:math' as math;
import '../l10n/strings.dart';

/// ===================================================================
/// 题库模块：一道口算题
/// ===================================================================
///
/// 阶段 1 只需要加法题；这里已预留 [Op] 枚举（加/减/乘/除），
/// 后续阶段的「20 以内加减」「百以内」「乘法口诀」「混合运算」都复用此类。
enum Op { add, sub, mul, div }

/// v0.17：练习学科（家长入口多选，可混合出题）
enum Subject {
  math('口算'),
  english('英语'),
  chinese('语文');

  const Subject(this.label);
  final String label;

  /// v0.20.0：本地化学科名（UI 显示用）。中文 label 保留给逻辑与存档。
  String get localizedLabel => switch (this) {
        Subject.math => L10n.I.t(label, 'Arithmetic'),
        Subject.english => L10n.I.t(label, 'English'),
        Subject.chinese => L10n.I.t(label, 'Chinese'),
      };
}

class Question {
  const Question(this.a, this.b, this.op, this.answer,
      {this.customText, this.customOptions, this.subject, this.multiAnswers});

  final int a;
  final int b;
  final Op op;
  final int answer;

  /// v0.17：英语 / 语文等文字题的题面（非 null 时 [text] 用它）
  final String? customText;

  /// v0.17：文字题的四选一选项；正确选项固定在 `customOptions![answer]`
  final List<String>? customOptions;

  /// v0.17：题目所属学科（内置口算题为 null，按 math 处理）
  final Subject? subject;

  /// v0.17.1：多选题的正确项索引集合（wb-quiz-bank 模板的 multi_choice）；
  /// 非 null 且长度 > 1 时为多选题——玩家需勾选全部正确项后点「确认」。
  final List<int>? multiAnswers;

  /// 是否文字题（英语 / 语文 / 自定义文本题）
  bool get isTextQuestion => customText != null;

  /// v0.17.1：是否多选题（wb-quiz-bank 的 multi_choice）
  bool get isMultiChoice => multiAnswers != null && multiAnswers!.length > 1;

  /// 题面文字：口算题如 `7 + 5`；文字题直接用题面
  String get text => customText ?? '$a ${_symbol(op)} $b';

  /// 唯一键，用于「同一局不连续出同一道题」和错题本去重
  String get key {
    if (!isTextQuestion) return '$a${op.index}$b';
    if (isMultiChoice) {
      final sorted = multiAnswers!.toList()..sort();
      return 'T:$customText#M${sorted.join(",")}';
    }
    return 'T:$customText#$answer';
  }

  static String _symbol(Op op) {
    switch (op) {
      case Op.add:
        return '+';
      case Op.sub:
        return '−';
      case Op.mul:
        return '×';
      case Op.div:
        return '÷';
    }
  }

  @override
  String toString() => '$text = $answer';

  @override
  bool operator ==(Object other) =>
      other is Question && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// 关卡难度档位（阶段 3 会按关卡号自动选择，阶段 1 固定用 [level1]）
enum Difficulty {
  /// 10 以内加减法
  within10,

  /// 20 以内加减法
  within20,

  /// 100 以内加减法（整十数）
  within100Tens,

  /// 乘法口诀表 1-9
  timesTable,

  /// 加减乘混合
  mixed,
}

/// ===================================================================
/// 题库生成器
/// ===================================================================
class QuestionGenerator {
  QuestionGenerator({
    this.difficulty = Difficulty.within10,
    math.Random? random,
  }) : _random = random ?? math.Random();

  Difficulty difficulty;
  final math.Random _random;

  String? _lastKey;

  // ── 阶段 6：家长导入的自定义题库 ─────────────────────────────
  // 非 null 且非空时，next() 优先从题库随机抽题（不再走难度公式）。
  // 选项仍由 optionsFor 生成，保证四选一的干扰项可用。
  List<Question>? customBank;

  // ── v0.17：三科题库与学科多选 ────────────────────────────────
  /// 各学科题库（来自家长入口导入；key=学科）
  Map<Subject, List<Question>>? bankBySubject;

  /// 启用的学科（家长多选；空 = 只出口算内置题）
  Set<Subject> enabledSubjects = {};

  /// 从 JSON 文本解析家长题库；返回 null 表示格式不合法。
  ///
  /// v0.17.1 起支持两种模板：
  ///  · **wb-quiz-bank v1.0**（示例题库.zip 的标准格式）：
  ///    {"format":"wb-quiz-bank","version":"1.0","subject":"english",
  ///     "title":"...", "questions":[
  ///       {"id":"..","type":"single_choice","stem":"题面","options":["a","b","c"],
  ///        "answer":0,"explanation":[".."],"readText":".."},
  ///       {"type":"multi_choice","stem":"..","options":[..],"answers":[0,2]}]}
  ///    · stem → 题面；options → 选项；answer → 正确项索引；
  ///    · type=multi_choice 用 answers（索引数组），游戏里多选 + 确认作答；
  ///    · id/kind/stage/level/explanation/readText 等字段解析时忽略。
  ///  · **旧简易格式**（v0.17 起保留兼容）：
  ///    口算 {"a":3,"op":"+","b":5,"answer":8}；
  ///    文字 {"text":"apple","answer":"苹果"}（可带 "options":[...]）。
  ///
  /// 文字题无 options 时自动从同科其他题抽干扰项。
  /// 至少 3 题才值得导入；上限 500 题。
  static List<Question>? parseBankJson(String raw,
      {Subject subject = Subject.math}) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final list = decoded['questions'];
      if (list is! List || list.isEmpty) return null;
      // v0.17.1：wb-quiz-bank 标准模板走专用解析（条目用 stem/options）
      final isWbFormat = decoded['format'] == 'wb-quiz-bank' ||
          list.any((e) => e is Map && e.containsKey('stem'));
      if (isWbFormat) return _parseWbBank(list, subject: subject);
      final out = _parseLegacyBank(list, subject);
      return (out != null && out.length >= 3) ? out : null;
    } catch (_) {
      return null;
    }
  }

  /// v0.17.1：解析 wb-quiz-bank 标准模板（示例题库.zip 格式）
  static List<Question>? _parseWbBank(List<dynamic> list,
      {Subject subject = Subject.math, int minQuestions = 3}) {
    final out = <Question>[];
    final seen = <String>{};
    for (final raw in list) {
      if (raw is! Map<String, dynamic>) return null;
      final stem = raw['stem'];
      final optsRaw = raw['options'];
      if (stem is! String || stem.isEmpty) return null;
      if (optsRaw is! List || optsRaw.length < 2) return null;
      final opts = [for (final o in optsRaw) '$o'];
      if (opts.any((o) => o.isEmpty)) return null;
      final type = '${raw['type'] ?? 'single_choice'}';
      final multiRaw = raw['answers'];
      final isMulti = type == 'multi_choice' || multiRaw is List;
      if (isMulti) {
        // —— 多选：answers 是正确项索引数组 ——
        if (multiRaw is! List || multiRaw.isEmpty) return null;
        final answers = <int>[];
        for (final a in multiRaw) {
          if (a is! int || a < 0 || a >= opts.length) return null;
          if (!answers.contains(a)) answers.add(a);
        }
        final q = Question(0, 0, Op.add, answers.first,
            customText: stem,
            customOptions: List.unmodifiable(opts),
            multiAnswers: List.unmodifiable(answers),
            subject: subject);
        if (seen.add(q.key)) out.add(q);
      } else {
        // —— 单选：answer 是正确项索引 ——
        final ans = raw['answer'];
        if (ans is! int || ans < 0 || ans >= opts.length) return null;
        final q = Question(0, 0, Op.add, ans,
            customText: stem,
            customOptions: List.unmodifiable(opts),
            subject: subject);
        if (seen.add(q.key)) out.add(q);
      }
      if (out.length >= 500) break;
    }
    return out.length >= minQuestions ? out : null;
  }

  /// 解析单条题目（口算格式或文字格式）
  static Question? _parseItem(
      Map<String, dynamic> item, Subject subject, Set<String> textAnswers) {
    // —— 口算格式：{a, op, b, answer} ——
    if (!item.containsKey('text')) {
      final a = item['a'];
      final b = item['b'];
      final opRaw = '${item['op']}';
      final ans = item['answer'];
      if (a is! int || b is! int || ans is! int) return null;
      final op = _opFromSymbol(opRaw);
      if (op == null) return null;
      // 答案必须与算式一致（防手滑录错题）
      final expected = switch (op) {
        Op.add => a + b,
        Op.sub => a - b,
        Op.mul => a * b,
        Op.div => b == 0 || a % b != 0 ? null : a ~/ b,
      };
      if (expected == null || expected != ans) return null;
      return Question(a, b, op, ans, subject: subject);
    }
    // —— 文字格式：{text, answer, options?} ——
    final text = '${item['text']}';
    final ans = '${item['answer']}';
    if (text.isEmpty || ans.isEmpty) return null;
    // 组装四选一：正确答案必须包含在内
    final opts = <String>[];
    final rawOpts = item['options'];
    if (rawOpts is List) {
      for (final o in rawOpts) {
        final s = '$o';
        if (s.isNotEmpty && !opts.contains(s)) opts.add(s);
      }
    }
    if (!opts.contains(ans)) opts.add(ans);
    // 干扰项不足 → 从同科其他题的答案里补
    for (final c in textAnswers) {
      if (opts.length >= 4) break;
      if (c != ans && !opts.contains(c)) opts.add(c);
    }
    if (opts.length < 2) return null; // 至少两个选项才有意义
    // 打乱选项，并把 answer 设为正确项最终索引
    final rnd = math.Random(text.hashCode); // 固定种子：同一题选项顺序稳定
    final shuffled = opts.toList()..shuffle(rnd);
    final correctIndex = shuffled.indexOf(ans);
    return Question(0, 0, Op.add, correctIndex,
        customText: text,
        customOptions: List.unmodifiable(shuffled),
        subject: subject);
  }

  /// v0.17.2：统一导入解析——一个输入框混贴三科 JSON，软件按
  /// 文件级 `subject` 字段自动分类（math/english/chinese，缺省 math）。
  ///
  /// 返回 (学科, 解析出的题目列表)；格式全错返回 null。
  /// 只要能解析出 **≥1 题**就算成功（叠加导入，每科累计满 3 题才生效）。
  static ({Subject subject, List<Question> questions})? parseBankForImport(
      String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final list = decoded['questions'];
      if (list is! List || list.isEmpty) return null;
      final subject = switch (decoded['subject']) {
        'english' => Subject.english,
        'chinese' => Subject.chinese,
        _ => Subject.math,
      };
      final isWbFormat = decoded['format'] == 'wb-quiz-bank' ||
          list.any((e) => e is Map && e.containsKey('stem'));
      final List<Question>? bank = isWbFormat
          ? _parseWbBank(list, subject: subject, minQuestions: 1)
          : _parseLegacyBank(list, subject);
      if (bank == null || bank.isEmpty) return null;
      return (subject: subject, questions: bank);
    } catch (_) {
      return null;
    }
  }

  /// 旧简易格式解析（无最少题数限制，供统一导入复用）
  static List<Question>? _parseLegacyBank(List<dynamic> list, Subject subject) {
    final out = <Question>[];
    final seen = <String>{};
    final textAnswers = <String>{};
    for (final item in list) {
      if (item is! Map<String, dynamic>) return null;
      if (item.containsKey('text')) {
        final ans = '${item['answer']}';
        if (ans.isEmpty) return null;
        textAnswers.add(ans);
      }
    }
    for (final item in list) {
      if (item is! Map<String, dynamic>) return null;
      final q = _parseItem(item, subject, textAnswers);
      if (q == null) return null;
      if (seen.add(q.key)) out.add(q);
      if (out.length >= 500) break;
    }
    return out;
  }

  static Op? _opFromSymbol(String raw) {
    switch (raw.trim()) {
      case '+':
        return Op.add;
      case '-':
      case '−':
        return Op.sub;
      case '×':
      case 'x':
      case 'X':
      case '*':
        return Op.mul;
      case '÷':
      case '/':
        return Op.div;
    }
    return null;
  }

  /// 按关卡号推导难度（阶段 3 使用；现阶段也可直接调用验证手感）
  static Difficulty difficultyForLevel(int level) {
    if (level <= 2) return Difficulty.within10;
    if (level <= 4) return Difficulty.within20;
    if (level <= 6) return Difficulty.within100Tens;
    if (level <= 8) return Difficulty.timesTable;
    return Difficulty.mixed;
  }

  /// 生成下一道题：保证结果非负、减法被减数 ≥ 减数、除法整除、不与上一题重复
  Question next() {
    // v0.17：出题优先级 = 启用学科中已导入的题库 → 口算题库（旧字段）→ 内置口算
    final bank = _pickBank();
    if (bank != null && bank.isNotEmpty) {
      for (int i = 0; i < 30; i++) {
        final q = bank[_random.nextInt(bank.length)];
        if (q.key != _lastKey) {
          _lastKey = q.key;
          return q;
        }
      }
      return bank.first; // 题库只有 1 题的极端兜底
    }
    // 最多尝试 30 次，避免极端参数下死循环
    for (int i = 0; i < 30; i++) {
      final q = _build();
      if (q.key != _lastKey) {
        _lastKey = q.key;
        return q;
      }
    }
    // 兜底：换一个常量保证一定能出题
    return const Question(1, 1, Op.add, 2);
  }

  /// v0.17.2 修复：学科语义严格化——
  ///  · 都不选学科 → 旧 customBank（口算题库）→ 内置口算；
  ///  · 选了学科 → **只**从已选学科的题库抽题；已选学科都没导入题库时
  ///    返回 null（只能回内置口算，不会再偷偷用旧口算题库）。
  List<Question>? _pickBank() {
    final banks = bankBySubject;
    if (banks != null && enabledSubjects.isNotEmpty) {
      final usable = [
        for (final s in enabledSubjects)
          if (banks[s] != null && banks[s]!.isNotEmpty) banks[s]!,
      ];
      if (usable.isNotEmpty) return usable[_random.nextInt(usable.length)];
      return null; // 已选学科但都无题库 → 内置口算（不回退旧题库）
    }
    return customBank;
  }

  Question _build() {
    switch (difficulty) {
      case Difficulty.within10:
        return _addSub(max: 10);
      case Difficulty.within20:
        return _addSub(max: 20);
      case Difficulty.within100Tens:
        return _tens();
      case Difficulty.timesTable:
        return _times();
      case Difficulty.mixed:
        final r = _random.nextInt(3);
        if (r == 0) return _addSub(max: 20);
        if (r == 1) return _times();
        return _tens();
    }
  }

  /// 加减法：和 ≤ max，且减法结果 ≥ 0
  Question _addSub({required int max}) {
    if (_random.nextBool()) {
      final a = 1 + _random.nextInt(max - 1);
      final b = 1 + _random.nextInt(max - a);
      return Question(a, b, Op.add, a + b);
    }
    final a = 2 + _random.nextInt(max - 1);
    final b = 1 + _random.nextInt(a - 1);
    return Question(a, b, Op.sub, a - b);
  }

  /// 整十数加减：10/20/…/90，结果在 100 以内
  Question _tens() {
    if (_random.nextBool()) {
      final a = 1 + _random.nextInt(8); // 10~80
      final b = 1 + _random.nextInt(10 - a); // 保证和 ≤ 100
      return Question(a * 10, b * 10, Op.add, (a + b) * 10);
    }
    final a = 2 + _random.nextInt(8); // 20~90
    final b = 1 + _random.nextInt(a - 1);
    return Question(a * 10, b * 10, Op.sub, (a - b) * 10);
  }

  /// 乘法口诀 1-9
  Question _times() {
    final a = 1 + _random.nextInt(9);
    final b = 1 + _random.nextInt(9);
    return Question(a, b, Op.mul, a * b);
  }

  /// ---------------------------------------------------------------
  /// 四选一：为一道题生成 [count] 个不重复选项（含正确答案）
  /// ---------------------------------------------------------------
  ///
  /// 干扰项设计原则（儿童友好）：
  ///   · 全部非负、且不超过该难度的合理上限，不会出现「一眼假」的答案；
  ///   · 优先用 ±1 / ±2 / ±10（进位、退位、看错符号等真实易错点）；
  ///   · 乘法题会混入「加法的结果」当干扰项（把 × 看成 +）；
  ///   · 最后打乱顺序，正确答案位置随机。
  List<int> optionsFor(Question q, {int count = 4}) {
    // v0.17：文字题的选项已固化在 customOptions 里（answer=正确项索引），
    // 返回索引排列即可，UI 用 customOptions[option] 显示文本。
    if (q.isTextQuestion) {
      final n = q.customOptions!.length;
      return [for (int i = 0; i < n; i++) i]..shuffle(_random);
    }
    // 阶段 6：题库题答案可能超出难度档位范围 → 此时用答案本身作上界
    final cap = math.max(_capOf(difficulty), q.answer);
    final picked = <int>{q.answer};

    final candidates = <int>[
      q.answer + 1,
      q.answer - 1,
      q.answer + 2,
      q.answer - 2,
      q.answer + 10,
      q.answer - 10,
      q.op == Op.mul ? q.a + q.b : q.a * q.b,
      (q.a - q.b).abs(),
      q.answer + 3,
      q.answer - 3,
    ]..shuffle(_random);

    for (final c in candidates) {
      if (picked.length >= count) break;
      if (c < 0 || c > cap) continue;
      picked.add(c);
    }

    // 极端情况兜底：保证一定能凑够 count 个
    int step = 1;
    while (picked.length < count) {
      final up = q.answer + step;
      if (up <= cap) picked.add(up);
      if (picked.length >= count) break;
      final down = q.answer - step;
      if (down >= 0) picked.add(down);
      step++;
    }

    return picked.toList()..shuffle(_random);
  }

  /// 各难度答案的合理上限（用于过滤离谱的干扰项）
  static int _capOf(Difficulty d) {
    switch (d) {
      case Difficulty.within10:
        return 15;
      case Difficulty.within20:
        return 30;
      case Difficulty.within100Tens:
        return 110;
      case Difficulty.timesTable:
        return 90;
      case Difficulty.mixed:
        return 120;
    }
  }

  /// 计算结果（错题本从存档恢复题目时复用）
  static int answerOf(int a, int b, Op op) {
    switch (op) {
      case Op.add:
        return a + b;
      case Op.sub:
        return a - b;
      case Op.mul:
        return a * b;
      case Op.div:
        return a ~/ b;
    }
  }

  /// 从错题本恢复一道题（阶段 4「再练一练」使用）
  static Question fromRecord(int a, int b, Op op) =>
      Question(a, b, op, answerOf(a, b, op));
}
