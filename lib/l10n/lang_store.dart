import 'package:shared_preferences/shared_preferences.dart';

import 'strings.dart';

/// 语言选择的本地持久化。独立于主存档 SaveStore —— 语言要在
/// GamePage 之前（进入 App 时）就读到，走单独轻量 key 最省事。
class LangStore {
  LangStore._();

  static const String _key = 'ksd_lang';

  /// 未选择过返回 null（首次进入要走语言选择页）。
  static Future<AppLang?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_key);
    if (code == null) return null;
    return code == 'en' ? AppLang.en : AppLang.zh;
  }

  static Future<void> save(AppLang lang) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, lang == AppLang.en ? 'en' : 'zh');
  }
}
