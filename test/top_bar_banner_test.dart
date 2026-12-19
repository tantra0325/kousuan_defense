import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kousuan_defense/data/progress_store.dart';
import 'package:kousuan_defense/game/battle_game.dart';
import 'package:kousuan_defense/ui/game_page.dart';
import 'package:kousuan_defense/ui/question_banner.dart';
import 'package:kousuan_defense/ui/theme.dart';
import 'package:kousuan_defense/ui/top_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.14.1 回归：连击 chip 出现后题干必须还在。
/// 之前顶栏用 Expanded 抢剩余空间，连击一出现、小屏剩余空间变负，
/// 题干被压成 0 宽 —— 玩家截图里就是「题干看不到了」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('各种横屏尺寸下，连击出现后题干仍完整可见', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final size in [
      const Size(640, 360), // 小屏
      const Size(1096, 524), // 主流
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: GamePage(store: InMemoryProgressStore()),
      ));
      await tester.pump(const Duration(milliseconds: 32));

      final game = tester
          .widget<GameWidget<KousuanBattleGame>>(
              find.byType(GameWidget<KousuanBattleGame>))
          .game!;

      // 连答 2 题 → 连击 chip 出现
      for (int i = 0; i < 2; i++) {
        game.answerFromUiForTest();
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(game.state.value.combo, greaterThanOrEqualTo(2),
          reason: '$size 连击应已触发');

      final banner = tester.getRect(find.byType(QuestionBanner));
      expect(banner.width, greaterThan(80),
          reason: '$size 连击出现后题干被挤没了: $banner');
      expect(banner.height, greaterThan(24), reason: '$size 题干高度异常');

      // 题干必须在顶栏范围内，且不压到暂停按钮
      final top = tester.getRect(find.byType(TopBar));
      expect(banner.top, greaterThanOrEqualTo(top.top - 1));
      expect(banner.bottom, lessThanOrEqualTo(top.bottom + 1));
      expect(tester.takeException(), isNull, reason: '$size 出现布局异常');
    }
  });
}
