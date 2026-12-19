import 'dart:math' as math;
import 'dart:ui' show Picture, PictureRecorder; // 阶段 5：草坪缓存

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'art_assets.dart';
import 'battle_grid.dart';
import 'particles.dart' show ExpiringFx; // 阶段 4B：统一到期回收标记

/// ===================================================================
/// 战场模块：草坪背景
/// ===================================================================
///
/// 用 CustomPainter 绘制，无图片依赖。棋盘格草坪 + 中缝 + 边角装饰。
class LawnBackground extends PositionComponent {
  LawnBackground(this.grid) : super(priority: -100);

  final BattleGrid grid;

  // ── 阶段 5：静态草坪整幅缓存为 ui.Picture ─────────────────────
  // 草坪每帧内容完全不变（棋盘格 + 虚线 + 描边），逐帧重画上千个
  // drawRect 纯属浪费。首帧画一次录成 Picture，之后每帧只 drawPicture
  // 一条 GPU 指令。resize 时草坪组件会被整体重建（见 battle_game 的
  // _rebuildForResize），缓存随之自然失效，无需手动清理。
  Picture? _cached;

  @override
  void render(Canvas canvas) {
    final pic = _cached ??= _paintToPicture();
    canvas.drawPicture(pic);
  }

  Picture _paintToPicture() {
    final rec = PictureRecorder();
    final canvas = Canvas(rec);
    final g = grid;
    // 草坪整体底色（带圆角）
    final lawnRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        g.origin.x,
        g.origin.y,
        BattleGrid.cols * g.cellWidth,
        BattleGrid.rows * g.cellHeight,
      ),
      Radius.circular(g.cellWidth * 0.12),
    );
    canvas.drawRRect(lawnRect, Paint()..color = GamePalette.lawnEdge);

    // v0.19.0：原版草坪背景图，拉伸铺满整个草坪矩形（不改任何布局坐标）。
    // 加载失败时 art 为 null，下面照旧画纯色棋盘格作为回退。
    final art = ArtAssets.get(ArtAssets.bgDay);
    if (art != null) {
      canvas.save();
      canvas.clipRRect(lawnRect);
      final lr = lawnRect.outerRect;
      canvas.drawImageRect(
        art,
        Rect.fromLTWH(0, 0, art.width.toDouble(), art.height.toDouble()),
        lr,
        Paint()..isAntiAlias = true,
      );
      canvas.restore();
    }

    // 棋盘格：有背景图时降低不透明度，保留格子辨识度又不盖住贴图细节
    final gridAlpha = art == null ? 1.0 : 0.32;
    final light = Paint()..color = GamePalette.lawnLight.withOpacity(gridAlpha);
    final dark = Paint()..color = GamePalette.lawnDark.withOpacity(gridAlpha);
    canvas.save();
    canvas.clipRRect(lawnRect);
    for (int r = 0; r < BattleGrid.rows; r++) {
      for (int c = 0; c < BattleGrid.cols; c++) {
        final rect = Rect.fromLTWH(
          g.origin.x + c * g.cellWidth,
          g.origin.y + r * g.cellHeight,
          g.cellWidth,
          g.cellHeight,
        );
        canvas.drawRect(rect, (r + c).isEven ? light : dark);
      }
    }
    // 顶部一条淡天空色，暗示「天上会掉阳光」
    canvas.drawRect(
      Rect.fromLTWH(g.origin.x, g.origin.y, BattleGrid.cols * g.cellWidth,
          g.cellHeight * 0.06),
      Paint()..color = GamePalette.sky.withOpacity(0.25),
    );
    canvas.restore();

    // 外框描边
    canvas.drawRRect(
      lawnRect.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withOpacity(0.55),
    );

    // 左侧「防线」虚线：提醒小朋友这里是边界
    final guardX = g.origin.x + g.cellWidth * 0.08;
    final dashPaint = Paint()
      ..color = Colors.white.withOpacity(0.45)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (double y = g.origin.y + 6;
        y < g.origin.y + BattleGrid.rows * g.cellHeight - 6;
        y += 18) {
      canvas.drawLine(Offset(guardX, y), Offset(guardX, y + 9), dashPaint);
    }
    return rec.endRecording(); // 阶段 5：录制成静态图片
  }
}

/// ===================================================================
/// 战场模块：种植高亮（阶段 2 选中植物时显示可放置格子）
/// ===================================================================
class GridHighlight extends PositionComponent {
  GridHighlight(this.grid) : super(priority: -50);

  final BattleGrid grid;
  final Set<int> highlighted = <int>{}; // row * 9 + col

  @override
  void render(Canvas canvas) {
    if (highlighted.isEmpty) return;
    final paint = Paint()..color = Colors.white.withOpacity(0.28);
    for (final id in highlighted) {
      final r = id ~/ BattleGrid.cols;
      final c = id % BattleGrid.cols;
      final rect = Rect.fromLTWH(
        grid.origin.x + c * grid.cellWidth + 4,
        grid.origin.y + r * grid.cellHeight + 4,
        grid.cellWidth - 8,
        grid.cellHeight - 8,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(grid.cellWidth * 0.15)),
        paint,
      );
    }
  }

  /// 单元格是否有植物（由 Game 注入查询函数）
  bool Function(int row, int col)? isOccupied;

  /// 生成可放置格子集合
  void updateFor({required Set<int> allowedCols}) {
    highlighted.clear();
    for (int r = 0; r < BattleGrid.rows; r++) {
      for (final c in allowedCols) {
        if (!(isOccupied?.call(r, c) ?? false)) {
          highlighted.add(r * BattleGrid.cols + c);
        }
      }
    }
  }
}

/// ===================================================================
/// 飘字（"+1"、"+5 金币"、"太棒了！"）
/// ===================================================================
/// 扩展包 A：闪电芦苇的电击特效（折线 + 两端闪光，0.3 秒消失）
class LightningBolt extends PositionComponent with ExpiringFx {
  LightningBolt({required Vector2 from, required Vector2 to})
      : _from = from.clone(),
        _to = to.clone(),
        super(priority: 90) {
    position = from.clone();
  }

  final Vector2 _from;
  final Vector2 _to;
  double _t = 0;
  static const double _life = 0.3;

  /// 折线拐点（每次构造算一次，不每帧 random）
  late final List<Offset> _points = _buildPoints();

  List<Offset> _buildPoints() {
    const a = Offset.zero;
    final b = Offset(_to.x - _from.x, _to.y - _from.y);
    const segs = 5;
    final pts = <Offset>[a];
    final rnd = math.Random(_from.x.toInt() ^ _to.y.toInt());
    for (int i = 1; i < segs; i++) {
      final t = i / segs;
      final base = Offset.lerp(a, b, t)!;
      final jitter = (rnd.nextDouble() - 0.5) * 26;
      pts.add(Offset(base.dx, base.dy + jitter));
    }
    pts.add(b);
    return pts;
  }

  @override
  void update(double dt) {
    _t += dt;
    if (_t >= _life) fxExpired = true; // 只标记，回收交给战场
  }

  @override
  void render(Canvas canvas) {
    final k = 1 - (_t / _life).clamp(0.0, 1.0);
    final path = Path()..moveTo(_points.first.dx, _points.first.dy);
    for (int i = 1; i < _points.length; i++) {
      path.lineTo(_points[i].dx, _points[i].dy);
    }
    // 外发光 → 亮芯，两遍描边就是"闪电感"
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9 * k
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFF59D).withOpacity(0.45 * k),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5 * k
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFFFFF).withOpacity(k),
    );
    // 两端闪光
    canvas.drawCircle(_points.first, 7 * k,
        Paint()..color = const Color(0xFFFFF176).withOpacity(0.8 * k));
    canvas.drawCircle(_points.last, 9 * k,
        Paint()..color = const Color(0xFFFFF176).withOpacity(0.9 * k));
  }
}

class FloatingText extends PositionComponent with ExpiringFx {
  FloatingText({
    required Vector2 position,
    required this.text,
    this.color = Colors.white,
    this.fontSize = 26,
    this.duration = 1.1,
    this.rise = 70,
  }) : super(
            position: position.clone(),
            size: Vector2(160, 48),
            anchor: Anchor.center);

  final String text;
  final Color color;
  final double fontSize;
  final double duration;
  final double rise;

  double _t = 0;

  @override
  void update(double dt) {
    _t += dt;
    position.y -= rise * dt;
    if (_t >= duration) fxExpired = true; // 阶段 4B：只标记，回收交给战场统一做
  }

  @override
  void render(Canvas canvas) {
    final progress = (_t / duration).clamp(0.0, 1.0);
    final opacity = 1.0 - progress * progress;
    final tp = TextPaint(
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        color: color.withOpacity(opacity),
        shadows: const [
          Shadow(color: Color(0x66000000), offset: Offset(0, 2), blurRadius: 4),
        ],
      ),
    );
    tp.render(
      canvas,
      text,
      Vector2(size.x / 2, size.y / 2),
      anchor: Anchor.center,
    );
  }
}
