import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

/// ===================================================================
/// 战场模块：逻辑网格 & 像素坐标换算
/// ===================================================================
///
/// 战场固定 5 行 × 9 列。格子尺寸根据可用区域等比计算，
/// 因此同时适配 16:9 和 20:9 屏幕，不会拉伸变形。
class BattleGrid {
  BattleGrid({
    required this.origin,
    required this.cellWidth,
    required this.cellHeight,
    required this.fieldWidth,
  });

  /// 战场左上角在本组件内的坐标
  final Vector2 origin;
  final double cellWidth;
  final double cellHeight;

  /// 9 列的总宽度（含最右侧留白给太阳/僵尸生成区）
  final double fieldWidth;

  static const int rows = 5;
  static const int cols = 9;

  /// 草坪左边界（僵尸越过即「漏怪」）
  double get leftEdge => origin.x;

  /// 草坪右边界（僵尸出生点）
  double get rightEdge => origin.x + cols * cellWidth;

  /// 根据可用区域计算网格参数
  factory BattleGrid.fit(Size size) {
    // 战场占满整个可用区域，只留一点边距
    final marginX = size.width * 0.005;
    final marginY = size.height * 0.02;
    final w = size.width - marginX * 2;
    final h = size.height - marginY * 2;
    // 让格子尽量接近正方形，但不超出可用高度
    final cell = math.min(w / cols, h / rows);
    final fieldWidth = w;
    return BattleGrid(
      origin: Vector2(marginX, marginY + (h - cell * rows) / 2),
      cellWidth: fieldWidth / cols,
      cellHeight: cell,
      fieldWidth: fieldWidth,
    );
  }

  /// 格子中心（行, 列）→ 像素坐标
  Vector2 cellCenter(int row, int col) => Vector2(
        origin.x + (col + 0.5) * cellWidth,
        origin.y + (row + 0.5) * cellHeight,
      );

  /// 某行的中线 y 坐标（僵尸/子弹按行移动）
  double rowCenterY(int row) => origin.y + (row + 0.5) * cellHeight;

  /// 判断第 0 列（坚果墙专用列）的格子
  bool isLeftmostColumn(int col) => col == 0;

  /// 像素 x → 列号（越界返回 -1）
  int colAt(double x) {
    final c = ((x - origin.x) / cellWidth).floor();
    return (c >= 0 && c < cols) ? c : -1;
  }

  /// 像素 y → 行号（越界返回 -1）
  int rowAt(double y) {
    final r = ((y - origin.y) / cellHeight).floor();
    return (r >= 0 && r < rows) ? r : -1;
  }

  /// 僵尸出生的 x 坐标（草坪右侧稍外）
  double get spawnX => rightEdge + cellWidth * 0.6;

  /// 「漏怪判定」：僵尸身体中心越过草坪左边界即算漏怪。
  /// 注意这里必须用「中心 + 边界」比较，不能拿僵尸半个身宽去放大判定范围，
  /// 否则僵尸还在第 7 列就会被误判漏怪（本项目实测过）。
  bool isLeaked(double zombieCenterX) => zombieCenterX <= origin.x;
}

/// ===================================================================
/// 配色（儿童友好：草绿 / 天蓝 / 奶油黄）
/// ===================================================================
class GamePalette {
  static const lawnLight = Color(0xFF9ADB6A);
  static const lawnDark = Color(0xFF83CC57);
  static const lawnEdge = Color(0xFF6FB944);
  static const sky = Color(0xFFBDEBFF);
  static const cream = Color(0xFFFFF6D9);
  static const ink = Color(0xFF3E4A3D);
  static const peaGreen = Color(0xFF5EC25A);
  static const coinGold = Color(0xFFFFC93C);
}
