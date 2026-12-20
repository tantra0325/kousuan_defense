import 'package:flutter/foundation.dart';

/// ===================================================================
/// 界面语言层（v0.20.0）
/// ===================================================================
///
/// 设计原则：
/// 1. 中文原文即 key，英文译文在调用点就地给出。默认 zh —— 现有测试
///    断言的都是中文文案，一行都不用改就能继续通过。
/// 2. [notifier] 让顶层 MaterialApp 在语言切换时整体重建；Flame 层
///    拿不到 BuildContext，直接读 [L10n.I] 单例的当前值即可。
/// 3. 题库内容（英语题 / 语文题 / 导入模板示例）不翻译 —— 那是练习
///    内容，不是界面文案；调试日志也不翻译。
enum AppLang { zh, en }

class L10n {
  L10n._();

  static final L10n I = L10n._();

  /// 切换语言时通知顶层重建。
  final ValueNotifier<AppLang> notifier = ValueNotifier<AppLang>(AppLang.zh);

  AppLang get lang => notifier.value;
  bool get isZh => notifier.value == AppLang.zh;
  bool get isEn => notifier.value == AppLang.en;
  String get code => isZh ? 'zh' : 'en';

  void setLang(AppLang l) {
    if (notifier.value != l) notifier.value = l;
  }

  void setCode(String code) => setLang(code == 'en' ? AppLang.en : AppLang.zh);

  /// 取当前语言的文案。中文原文作 key，英文在调用点就地给出。
  String t(String zh, String en) => isZh ? zh : en;
}
