import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/economy.dart';
import 'data/progress_store.dart';
import 'ui/game_page.dart';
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

  runApp(KousuanDefenseApp(economy: appEconomy));
}

class KousuanDefenseApp extends StatelessWidget {
  const KousuanDefenseApp({super.key, required this.economy});

  final EconomyStore economy;

  @override
  Widget build(BuildContext context) {
    // 锁定文字缩放，避免系统字体调到超大后布局溢出
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.0,
      maxScaleFactor: 1.15,
      child: MaterialApp(
        title: '口算保卫战',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: GamePage(
          store: InMemoryProgressStore(),
          economy: economy,
        ),
      ),
    );
  }
}
