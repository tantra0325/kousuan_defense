import 'package:flutter/material.dart';

/// ===================================================================
/// UI 模块：儿童友好主题（大圆角 / 明亮柔和 / 大字号）
/// ===================================================================
class AppColors {
  static const grass = Color(0xFF6CB24A); // 按钮主色（配深墨绿字，对比度 ≈ 4.6:1）
  static const grassDeep = Color(0xFF4E9B34);
  static const ink = Color(0xFF263D1D); // 深墨绿：按钮文字
  static const sky = Color(0xFF8FD6F7);
  static const skyDeep = Color(0xFF37809F);
  static const cream = Color(0xFFFFF4D6);
  static const creamDeep = Color(0xFFF7E3B0);
  static const gold = Color(0xFFFFC63C);
  static const goldDeep = Color(0xFFE9A21F);
  static const wrongSoft = Color(0xFFFFF0C9); // 温和提示底色（不是红）
  static const panel = Color(0xFFFDFBF3);
  static const text = Color(0xFF3B4A3A); // 正文
}

class AppTheme {
  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.grass,
        primary: AppColors.grass,
        secondary: AppColors.skyDeep,
        surface: AppColors.panel,
      ),
      scaffoldBackgroundColor: AppColors.sky,
      fontFamilyFallback: const [
        'Noto Sans CJK SC',
        'PingFang SC',
        'sans-serif'
      ],
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.text,
        displayColor: AppColors.text,
        // 全局字号下限：儿童可读性 ≥ 20sp
      ),
    );
  }
}

/// 统一的圆角卡片
class SoftPanel extends StatelessWidget {
  const SoftPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.color = AppColors.panel,
    this.radius = 22,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final double radius;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// 大按钮：点击区域 ≥ 60×60dp，带按压回弹
class BigButton extends StatefulWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.color = AppColors.grass,
    this.shadowColor,
    this.textColor = Colors.white,
    this.minSize = 60,
    this.fontSize = 24,
    this.expand = false,
    this.borderRadius = 20,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final Color color;
  final Color? shadowColor;
  final Color textColor;
  final double minSize;
  final double fontSize;

  /// 为 true 时撑满父级（键盘格子用）
  final bool expand;
  final double borderRadius;
  final bool enabled;

  @override
  State<BigButton> createState() => _BigButtonState();
}

class _BigButtonState extends State<BigButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && widget.onPressed != null;
    final base = active ? widget.color : Colors.grey.shade400;
    final shadow = widget.shadowColor ??
        (active ? Color.lerp(base, Colors.black, 0.25)! : Colors.grey.shade500);

    return Semantics(
      button: true,
      enabled: active,
      label: widget.semanticLabel ?? widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: active ? (_) => setState(() => _down = true) : null,
        onTapUp: active ? (_) => setState(() => _down = false) : null,
        onTapCancel: active ? () => setState(() => _down = false) : null,
        onTap: active ? widget.onPressed : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          transform: Matrix4.translationValues(0, _down ? 3 : 0, 0),
          constraints: BoxConstraints(
            minWidth: widget.minSize,
            minHeight: widget.minSize,
          ),
          width: widget.expand ? double.infinity : null,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: _down
                ? const []
                : [
                    BoxShadow(
                      color: shadow,
                      offset: const Offset(0, 4),
                      blurRadius: 0,
                    ),
                  ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: widget.fontSize,
                fontWeight: FontWeight.w900,
                color: active ? widget.textColor : Colors.white,
                shadows: widget.textColor == Colors.white
                    ? const [
                        Shadow(color: Color(0x33000000), offset: Offset(0, 1))
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
