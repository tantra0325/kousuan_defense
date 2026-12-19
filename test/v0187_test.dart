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

/// v0.18.7：「题干与答题区全程不可被遮挡」
/// 原来顶栏可横向滚动、暂停键浮在最右，内容一宽题干就滑到暂停键下面。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 顶栏里暂停键的矩形（按图标 chip 的语义标签定位不到时退回文本定位）
  Rect pauseRect(WidgetTester tester) {
    final icons = find.descendant(
      of: find.byType(TopBar),
      matching: find.text('⏸'),
    );
    expect(icons, findsOneWidget, reason: '暂停键必须可见');
    return tester.getRect(icons);
  }

  for (final size in [
    const Size(640, 360),
    const Size(1096, 524),
    const Size(1280, 720),
    const Size(2340, 1080), // 宽屏手机
  ]) {
    testWidgets('$size 题干与暂停键不重叠、题干始终可见', (tester) async {
      SharedPreferences.setMockInitialValues({});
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

      // 连击 chip 是最容易把宽度撑爆的元素：先让它出现
      for (int i = 0; i < 2; i++) {
        game.answerFromUiForTest();
        await tester.pump(const Duration(milliseconds: 32));
      }

      final banner = tester.getRect(find.byType(QuestionBanner));
      final pause = pauseRect(tester);
      final top = tester.getRect(find.byType(TopBar));

      // ① 题干宽度足够（不是被压成一条缝）
      expect(banner.width, greaterThan(90),
          reason: '题干太窄: $banner');
      // ② 题干右沿在暂停键左沿之前（不重叠）
      expect(banner.right, lessThanOrEqualTo(pause.left - 1),
          reason: '题干被暂停键遮挡：banner=$banner pause=$pause');
      // ③ 暂停键整体在屏幕内
      expect(pause.right, lessThanOrEqualTo(size.width - 1),
          reason: '暂停键被挤出屏幕: $pause');
      // ④ 都在顶栏内
      expect(banner.top, greaterThanOrEqualTo(top.top - 1));
      expect(banner.bottom, lessThanOrEqualTo(top.bottom + 1));
      expect(tester.takeException(), isNull, reason: '布局异常');
    });
  }
}
