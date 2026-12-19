import 'dart:math' as math;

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

/// v0.18.8：「题干优先」是顶栏宽度分配的第一原则
///
/// 回归的场景：v0.18.7 把题干放进 Expanded 吃剩余空间，信息条不肯让宽，
/// 题干被压成几十像素的白条，QuestionBanner 内的 FittedBox 把 48sp 文字
/// 缩到肉眼看不见 —— 用户截图里「连题都不见了」。
///
/// 本测试守住两条不变量：
///  ① 题干宽度永远拿到屏宽的 34%（不低于 200px）；
///  ② 题干文字的**视觉**尺寸（经过 FittedBox 缩放后）足够读。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<KousuanBattleGame> pumpGame(WidgetTester tester, Size size) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: GamePage(store: InMemoryProgressStore()),
    ));
    await tester.pump(const Duration(milliseconds: 32));

    return tester
        .widget<GameWidget<KousuanBattleGame>>(
            find.byType(GameWidget<KousuanBattleGame>))
        .game!;
  }

  // 640×360 最窄横屏；891×411 接近主流手机横屏（2340/2.625）；
  // 1096×524 平板；1280×720；2340×1080 高分宽屏
  for (final size in [
    const Size(640, 360),
    const Size(891, 411),
    const Size(1096, 524),
    const Size(1280, 720),
    const Size(2340, 1080),
  ]) {
    testWidgets('$size 题干拿到保底份额，且文字肉眼可读', (tester) async {
      final game = await pumpGame(tester, size);

      // 最坏情况：4 位数金币 + 高连击，把信息条撑到最宽
      game.state.value =
          game.state.value.copyWith(coins: 9999, combo: 12);
      await tester.pump(const Duration(milliseconds: 32));

      final banner = tester.getRect(find.byType(QuestionBanner));
      // 基准用顶栏实际可用宽度（页面左右还有内边距，不是物理屏宽）
      final topW = tester.getRect(find.byType(TopBar)).width;
      final wantW = math.max(200.0, topW * 0.34);

      // ① 题干份额不被信息条侵占
      expect(banner.width, greaterThanOrEqualTo(wantW - 1.5),
          reason: '题干没拿到保底宽度（应 ≥ $wantW，实际 ${banner.width}）');

      // ② 题干文字的视觉尺寸（FittedBox 缩放后）必须可读
      final question = find.descendant(
        of: find.byType(QuestionBanner),
        matching: find.textContaining('= ?'),
      );
      expect(question, findsWidgets, reason: '题干文字不存在');
      final tr = tester.getRect(question.first);
      expect(tr.width, greaterThan(60),
          reason: '题干文字被缩成一条缝（视觉宽 ${tr.width}）');
      expect(tr.height, greaterThan(18),
          reason: '题干文字高度不可读（视觉高 ${tr.height}）');

      // ③ 文字完整落在题干胶囊内
      expect(tr.right, lessThanOrEqualTo(banner.right + 1),
          reason: '题干文字溢出胶囊：text=$tr banner=$banner');
      expect(tr.left, greaterThanOrEqualTo(banner.left - 1));

      // ④ 信息条收缩时不能溢出报错
      expect(tester.takeException(), isNull, reason: '顶栏布局异常');
    });
  }

  testWidgets('信息条内容变宽时，题干宽度不被挤压', (tester) async {
    const size = Size(1096, 524);
    final game = await pumpGame(tester, size);

    final before = tester.getRect(find.byType(QuestionBanner)).width;

    // 金币变 5 位、连击变 ×99，信息条明显变宽
    game.state.value =
        game.state.value.copyWith(coins: 99999, combo: 99);
    await tester.pump(const Duration(milliseconds: 32));

    final after = tester.getRect(find.byType(QuestionBanner)).width;
    expect(after, closeTo(before, 0.5),
        reason: '题干宽度随信息条变化而抖动：$before → $after');
    expect(tester.takeException(), isNull);
  });
}
