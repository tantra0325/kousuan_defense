import '../data/save.dart';
import 'question_generator.dart';

/// ===================================================================
/// 阶段 4B：错题本（需求指定文件 lib/math/wrong_book.dart）
/// ===================================================================
///
/// 数据本体存在 [SaveStore.instance.wrongBook]（随统一存档落盘），
/// 本类负责业务规则：
///  · 答错入本：同一道题只更新次数和时间，不重复存储
///  · 上限 100 条：超出按「最久未答错」淘汰
///  · 重练答对：可按 key 清除
///
/// v0.17.4：支持文字题（英语/语文/题库题）与多选题——
/// 条目新增 text / options / answers 字段，旧档缺字段自动按口算处理。
class WrongBook {
  WrongBook._();

  static const int maxEntries = 100;

  /// 答错一题：入本或更新（key 去重）
  static void add(Question q) {
    final book = SaveStore.instance.wrongBook;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in book) {
      if (e.key == q.key) {
        e.wrongCount++;
        e.lastWrongAtMs = now;
        SaveStore.instance.scheduleSave();
        return;
      }
    }
    // 新条目；超出上限时先淘汰最久未答错的
    while (book.length >= maxEntries) {
      _evictOldest();
    }
    book.add(WrongBookEntry.fromQuestion(q, wrongCount: 1, lastWrongAtMs: now));
    SaveStore.instance.scheduleSave();
  }

  /// 重练答对：清除指定错题
  static void removeKeys(Set<String> keys) {
    if (keys.isEmpty) return;
    SaveStore.instance.wrongBook.removeWhere((e) => keys.contains(e.key));
    SaveStore.instance.scheduleSave();
  }

  /// 错题总数
  static int get count => SaveStore.instance.wrongBook.length;

  /// 本关答错的题（重练用）：按 lastWrongAt 从近到远
  static List<Question> questionsOf(Iterable<String> keys) {
    final book = SaveStore.instance.wrongBook;
    final list = <Question>[];
    for (final k in keys) {
      for (final e in book) {
        if (e.key == k) {
          list.add(e.toQuestion());
          break;
        }
      }
    }
    return list;
  }

  /// 淘汰最久未答错的一条
  static void _evictOldest() {
    if (SaveStore.instance.wrongBook.isEmpty) return;
    var oldest = 0;
    final book = SaveStore.instance.wrongBook;
    for (int i = 1; i < book.length; i++) {
      if (book[i].lastWrongAtMs < book[oldest].lastWrongAtMs) oldest = i;
    }
    book.removeAt(oldest);
  }
}
