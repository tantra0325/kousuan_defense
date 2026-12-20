import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/economy.dart';
import 'data/progress_store.dart';
import 'l10n/lang_store.dart';
import 'l10n/strings.dart';
import 'ui/game_page.dart';
import 'ui/language_select_page.dart';
import 'ui/theme.dart';

/// 阶段 2：金币 / 植物布局存档在 APP 进程里只允许有一份，
/// 在这里创建并注入 GamePage（杀掉 APP 重开由 shared_preferences 恢复）。
final EconomyStore appEconomy = EconomyStore();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 横屏锁定（左右都允许，孩子拿反手机也能玩）
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // 沉浸式全屏：画面延伸到状态栏/导航栏底下，刘海和手势条交给 SafeArea
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));

  // v0.20.0：读已保存的语言；没选过为 null（首次进入 → 语言选择页）
  final savedLang = await LangStore.load();
  if (savedLang != null) L10n.I.setLang(savedLang);

  runApp(KousuanDefenseApp(
    economy: appEconomy,
    needLanguageSelect: savedLang == null,
  ));
}

class KousuanDefenseApp extends StatefulWidget {
  const KousuanDefenseApp({
    super.key,
    required this.economy,
    this.needLanguageSelect = false,
  });

  final EconomyStore economy;
  final bool needLanguageSelect;

  @override
  State<KousuanDefenseApp> createState() => _KousuanDefenseAppState();
}

class _KousuanDefenseAppState extends State<KousuanDefenseApp> {
  late bool _showLanguageSelect = widget.needLanguageSelect;

  void _onLanguageSelected(AppLang lang) {
    L10n.I.setLang(lang);
    LangStore.save(lang);
    setState(() => _showLanguageSelect = false);
  }

  @override
  Widget build(BuildContext context) {
    // 锁定文字缩放，避免系统字体调到超大后布局溢出
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.0,
      maxScaleFactor: 1.15,
      // 语言切换时整体重建，所有 Text(L10n.I.t(...)) 立即拿到新文案
      child: ValueListenableBuilder<AppLang>(
        valueListenable: L10n.I.notifier,
        builder: (context, lang, _) {
          return MaterialApp(
            title: L10n.I.t('口算保卫战', 'Math Defense'),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: _showLanguageSelect
                ? LanguageSelectPage(onSelected: _onLanguageSelected)
                : GamePage(
                    store: InMemoryProgressStore(),
                    economy: widget.economy,
                  ),
          );
        },
      ),
    );
  }
}
