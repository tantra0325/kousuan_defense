import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/math/question_generator.dart';
import 'package:kousuan_defense/data/save.dart';

/// v0.17：三科题库 / 混合出题 / 出题优先级 / E 包解锁节奏 10~13 关
void main() {
  const englishJson = '{"questions":['
      '{"text":"apple","answer":"苹果"},'
      '{"text":"banana","answer":"香蕉"},'
      '{"text":"dog","answer":"狗"},'
      '{"text":"cat","answer":"猫"},'
      '{"text":"sun","answer":"太阳"}]}';
  const chineseJson = '{"questions":['
      '{"text":"一加一","answer":"二"},'
      '{"text":"白日依山尽下一句","answer":"黄河入海流"},'
      '{"text":"春眠不觉晓下一句","answer":"处处闻啼鸟"},'
      '{"text":"床前明月光下一句","answer":"疑是地上霜"},'
      '{"text":"《静夜思》作者","answer":"李白"}]}';
  const mathJson = '{"questions":['
      '{"a":3,"op":"+","b":5,"answer":8},'
      '{"a":9,"op":"−","b":4,"answer":5},'
      '{"a":6,"op":"×","b":7,"answer":42},'
      '{"a":54,"op":"÷","b":9,"answer":6},'
      '{"a":8,"op":"+","b":7,"answer":15}]}';

  test('三科题库解析：文字题自动生成选项、正确项索引正确', () {
    final bank = QuestionGenerator.parseBankJson(englishJson,
        subject: Subject.english);
    expect(bank, isNotNull);
    expect(bank!.length, 5);
    for (final q in bank) {
      expect(q.isTextQuestion, isTrue);
      expect(q.subject, Subject.english);
      expect(q.customOptions!.length, greaterThanOrEqualTo(2));
      expect(q.customOptions![q.answer], isNotEmpty);
    }
    // 题面与正确答案
    final apple =
        bank.firstWhere((q) => q.customText == 'apple');
    expect(apple.customOptions![apple.answer], '苹果');
  });

  test('口算旧格式兼容 + 显式 options 保持', () {
    final bank =
        QuestionGenerator.parseBankJson(mathJson, subject: Subject.math);
    expect(bank, isNotNull);
    expect(bank!.length, 5);
    expect(bank.first.a, 3);
    expect(bank.first.op.index, 0);
    expect(bank.first.answer, 8);
    expect(bank.first.isTextQuestion, isFalse);
  });

  test('格式非法返回 null', () {
    expect(QuestionGenerator.parseBankJson('not json'), isNull);
    expect(QuestionGenerator.parseBankJson('{"questions":[]}'), isNull);
    expect(QuestionGenerator.parseBankJson('{"questions":[{"text":"x","answer":"y"}]}'),
        isNull); // 只有 1 题 < 5
  });

  test('存档三科独立：bankJsonOf / setBankJson / practiceSubjects 编解码', () {
    final s = SaveStore.instance..reset();
    s.setBankJson(Subject.english, englishJson);
    s.setBankJson(Subject.chinese, chineseJson);
    expect(s.bankJsonOf(Subject.english), englishJson);
    expect(s.bankJsonOf(Subject.chinese), chineseJson);
    expect(s.bankJsonOf(Subject.math), '');

    s.practiceSubjects = {Subject.math, Subject.english};
    expect(s.practiceSubjects, {Subject.math, Subject.english});
    // 编解码往返（与 toJson/_fromJson 使用同一字符串格式）
    final raw = s.practiceSubjectsJson;
    expect(raw, 'math,english');
    s.practiceSubjects = {};
    s.practiceSubjectsJson = raw;
    expect(s.practiceSubjects, {Subject.math, Subject.english});
    s.practiceSubjectsJson = '';
    expect(s.practiceSubjects, isEmpty);
  });

  test('混合出题：启用两科，题目只来自启用学科且来自题库', () {
    final s = SaveStore.instance..reset();
    s.setBankJson(Subject.english, englishJson);
    s.setBankJson(Subject.chinese, chineseJson);
    s.practiceSubjects = {Subject.english, Subject.chinese};

    final g = QuestionGenerator();
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;

    final subjects = <Subject>{};
    for (int i = 0; i < 60; i++) {
      final q = g.next();
      expect(q.subject, isNotNull);
      expect(q.subject, anyOf(Subject.english, Subject.chinese));
      expect(q.isTextQuestion, isTrue);
      subjects.add(q.subject!);
    }
    expect(subjects, {Subject.english, Subject.chinese}); // 两科都出过
  });

  test('出题优先级：启用学科题库 > 口算题库 > 内置口算', () {
    final s = SaveStore.instance..reset();
    s.setBankJson(Subject.math, mathJson);
    s.practiceSubjects = {Subject.math};
    final g = QuestionGenerator();
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;
    // 口算题库的题都是文字口算格式外的旧式算式，这里校验答案集合命中题库
    final answers = {8, 5, 42, 6, 15};
    for (int i = 0; i < 20; i++) {
      expect(answers.contains(g.next().answer), isTrue);
    }
  });

  test('只启用英语时不出内置口算', () {
    final s = SaveStore.instance..reset();
    s.setBankJson(Subject.english, englishJson);
    s.practiceSubjects = {Subject.english};
    final g = QuestionGenerator();
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;
    for (int i = 0; i < 30; i++) {
      expect(g.next().subject, Subject.english);
    }
  });

  // ── v0.17.1：wb-quiz-bank 标准模板（示例题库.zip 格式）+ 多选题 ──

  test('wb-quiz-bank 模板：单选 + 多选都能解析，字段对齐示例题库.zip', () {
    const wbJson =
        '{"format":"wb-quiz-bank","version":"1.0","subject":"chinese",'
        '"title":"示例","questions":['
        '{"id":"cn-1","type":"single_choice","kind":"pinyin","stage":1,'
        '"stem":"“花”的正确读音是？","options":["huā","huà","fā"],"answer":0,'
        '"explanation":["读一声"],"readText":"花的读音"},'
        '{"id":"cn-2","type":"single_choice","stem":"床前明___光，填哪个字？",'
        '"options":["月","日","星"],"answer":0},'
        '{"id":"cn-3","type":"multi_choice","stem":"下面哪些字是三点水旁？",'
        '"options":["河","海","山","沙"],"answers":[0,1,3]}]}';
    final bank = QuestionGenerator.parseBankJson(wbJson,
        subject: Subject.chinese);
    expect(bank, isNotNull);
    expect(bank!.length, 3);
    // 单选：题面 + 选项 + 正确索引原样保留
    final single = bank[0];
    expect(single.isTextQuestion, isTrue);
    expect(single.customText, '“花”的正确读音是？');
    expect(single.customOptions, ['huā', 'huà', 'fā']);
    expect(single.answer, 0);
    expect(single.isMultiChoice, isFalse);
    // 多选：multiAnswers 保留全部正确索引
    final multi = bank[2];
    expect(multi.isMultiChoice, isTrue);
    expect(multi.multiAnswers, [0, 1, 3]);
    expect(multi.customOptions, ['河', '海', '山', '沙']);
  });

  test('wb-quiz-bank：只有 3 题也可导入（放宽最少题数到 3）', () {
    const mini = '{"format":"wb-quiz-bank","questions":['
        '{"stem":"1+1=?","options":["2","3"],"answer":0},'
        '{"stem":"2+2=?","options":["4","5"],"answer":0},'
        '{"stem":"3+3=?","options":["6","7"],"answer":0}]}';
    expect(QuestionGenerator.parseBankJson(mini)!.length, 3);
  });

  test('wb-quiz-bank：非法条目返回 null（answer 越界 / options 不足 / answers 空）',
      () {
    expect(
        QuestionGenerator.parseBankJson(
            '{"format":"wb-quiz-bank","questions":[{"stem":"x","options":["a"],"answer":0}]}'),
        isNull); // 只有 1 个选项
    expect(
        QuestionGenerator.parseBankJson(
            '{"format":"wb-quiz-bank","questions":['
            '{"stem":"a","options":["1","2"],"answer":0},'
            '{"stem":"b","options":["1","2"],"answer":5},'
            '{"stem":"c","options":["1","2"],"answer":0}]}'),
        isNull); // answer=5 越界
    expect(
        QuestionGenerator.parseBankJson(
            '{"format":"wb-quiz-bank","questions":['
            '{"stem":"a","options":["1","2"],"answer":0},'
            '{"stem":"b","options":["1","2"],"answers":[]},'
            '{"stem":"c","options":["1","2"],"answer":0}]}'),
        isNull); // 多选 answers 为空
  });

  test('旧简易格式：1~2 题仍拒绝，3 题起可导入', () {
    expect(QuestionGenerator.parseBankJson(
        '{"questions":[{"text":"x","answer":"y"}]}'), isNull);
    expect(QuestionGenerator.parseBankJson(
        '{"questions":[{"text":"x","answer":"y"},{"text":"z","answer":"w"}]}'),
        isNull);
    expect(QuestionGenerator.parseBankJson(
        '{"questions":[{"text":"x","answer":"y"},{"text":"z","answer":"w"},'
        '{"text":"v","answer":"u"}]}'), isNotNull);
  });

  // ── v0.17.2：统一导入（自动分科）+ 叠加合并 + 学科严格化 ──

  test('parseBankForImport：按 subject 自动分科，1 题也可导入', () {
    final r1 = QuestionGenerator.parseBankForImport(
        '{"subject":"english","questions":[{"stem":"apple 的意思是？",'
        '"options":["苹果","香蕉"],"answer":0}]}');
    expect(r1, isNotNull);
    expect(r1!.subject, Subject.english);
    expect(r1.questions.length, 1);

    final r2 = QuestionGenerator.parseBankForImport(
        '{"questions":[{"stem":"1+1=?","options":["2","3"],"answer":0}]}');
    expect(r2!.subject, Subject.math); // 缺省 math

    final r3 = QuestionGenerator.parseBankForImport(
        '{"subject":"chinese","questions":[{"stem":"一___牛",'
        '"options":["头","条"],"answer":0}]}');
    expect(r3!.subject, Subject.chinese);

    expect(QuestionGenerator.parseBankForImport('not json'), isNull);
    expect(QuestionGenerator.parseBankForImport('{"questions":[]}'), isNull);
  });

  test('mergeBankJson：叠加不覆盖、去重、保留 explanation 字段', () {
    final s = SaveStore.instance..reset();
    const first = '{"subject":"english","questions":['
        '{"stem":"apple 的意思是？","options":["苹果","香蕉"],"answer":0,'
        '"explanation":["apple = 苹果"]},'
        '{"stem":"dog 的意思是？","options":["狗","猫"],"answer":0},'
        '{"stem":"cat 的意思是？","options":["猫","鸟"],"answer":0}]}';
    final (ok1, added1, total1) = s.mergeBankJson(Subject.english, first);
    expect(ok1, isTrue);
    expect(added1, 3);
    expect(total1, 3);

    // 再导入 1 道新题 → 叠加成 4 题
    const second = '{"subject":"english","questions":['
        '{"stem":"sun 的意思是？","options":["太阳","月亮"],"answer":0}]}';
    final (ok2, added2, total2) = s.mergeBankJson(Subject.english, second);
    expect(ok2, isTrue);
    expect(added2, 1);
    expect(total2, 4);

    // 重复导入同一题 → 去重，不新增
    final (ok3, added3, total3) = s.mergeBankJson(Subject.english, second);
    expect(ok3, isTrue);
    expect(added3, 0);
    expect(total3, 4);

    // explanation 字段在合并后保留
    expect(s.bankJsonOf(Subject.english), contains('explanation'));
    // 合并后题库可被出题器解析且包含新题
    final bank = s.bankBySubject[Subject.english]!;
    expect(bank.length, 4);
    expect(bank.any((q) => q.customText == 'sun 的意思是？'), isTrue);
  });

  test('mergeBankJson：不同学科互不干扰', () {
    final s = SaveStore.instance..reset();
    const en = '{"subject":"english","questions":['
        '{"stem":"apple?","options":["苹果","香蕉"],"answer":0},'
        '{"stem":"dog?","options":["狗","猫"],"answer":0},'
        '{"stem":"cat?","options":["猫","鸟"],"answer":0}]}';
    const cn = '{"subject":"chinese","questions":['
        '{"stem":"一___牛","options":["头","条"],"answer":0},'
        '{"stem":"一___鸟","options":["只","条"],"answer":0},'
        '{"stem":"一___鱼","options":["条","只"],"answer":0}]}';
    s.mergeBankJson(Subject.english, en);
    s.mergeBankJson(Subject.chinese, cn);
    expect(s.bankBySubject[Subject.english]!.length, 3);
    expect(s.bankBySubject[Subject.chinese]!.length, 3);
    expect(s.bankBySubject[Subject.math], isNull);
  });

  test('学科严格化：只选英语 → 只出英语；已选学科都无题库 → 只出内置口算',
      () {
    final s = SaveStore.instance..reset();
    s.setBankJson(Subject.english,
        '{"subject":"english","questions":['
        '{"stem":"apple?","options":["苹果","香蕉"],"answer":0},'
        '{"stem":"dog?","options":["狗","猫"],"answer":0},'
        '{"stem":"cat?","options":["猫","鸟"],"answer":0}]}');
    s.practiceSubjects = {Subject.english};
    final g = QuestionGenerator();
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;
    for (int i = 0; i < 30; i++) {
      expect(g.next().subject, Subject.english);
    }

    // 选了语文但语文没题库 → 回内置口算（数学题），不再偷用其他科题库
    s.practiceSubjects = {Subject.chinese};
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;
    for (int i = 0; i < 20; i++) {
      expect(g.next().isTextQuestion, isFalse); // 内置口算
    }

    // 都不选 → 默认口算（内置）
    s.practiceSubjects = {};
    g.bankBySubject = s.bankBySubject;
    g.enabledSubjects = s.practiceSubjects;
    for (int i = 0; i < 20; i++) {
      expect(g.next().isTextQuestion, isFalse);
    }
  });
}
