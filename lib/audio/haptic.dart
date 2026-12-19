import 'package:flutter/services.dart';

/// ===================================================================
/// 阶段 4A：震动反馈（需求指定文件 lib/audio/haptic.dart）
/// ===================================================================
///
/// 与音效完全独立：静音不影响震动；[enabled] 可单独关闭震动，
/// 状态持久化在存档里（EconomyStore.hapticsOn）。
///
/// 强度约定（儿童友好，整体偏轻）：
///   · 答对 / 过关：lightImpact
///   · 答错 / 轻点：selectionClick（轻微，不刺耳）
///   · 连击奖励 / BOSS 出现：mediumImpact
///   · 失败 / 漏怪扣心：heavyImpact
class Haptics {
  Haptics._();

  /// 震动总开关（false = 全部不震）
  static bool enabled = true;

  static void _fire(Future<void> f) {
    f.catchError((Object e) {});
  }

  static void light() {
    if (!enabled) return;
    _fire(HapticFeedback.lightImpact());
  }

  static void selection() {
    if (!enabled) return;
    _fire(HapticFeedback.selectionClick());
  }

  static void medium() {
    if (!enabled) return;
    _fire(HapticFeedback.mediumImpact());
  }

  static void heavy() {
    if (!enabled) return;
    _fire(HapticFeedback.heavyImpact());
  }

  // —— 语义化入口（调用点不用记强度） ——

  /// 答对
  static void correct() => light();

  /// 答错
  static void wrong() => selection();

  /// 通用轻点（按钮 / 种植）
  static void tap() => selection();

  /// 连击奖励
  static void combo() => medium();

  /// BOSS 出现
  static void boss() => medium();

  /// 过关
  static void victory() => light();

  /// 失败 / 漏怪扣心
  static void fail() => heavy();
}
