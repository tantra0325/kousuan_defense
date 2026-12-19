import 'dart:ui' show Image;

import 'package:flame/game.dart' show FlameGame;

/// ===================================================================
/// 视觉层：外部图片资源缓存（v0.19.0，仅背景 + 子弹）
/// ===================================================================
///
/// 职责：只负责「加载并持有」原版 PvZ 的背景图与子弹图，供渲染层读取。
///  · 不碰任何游戏逻辑、判定、波次、子弹生成时机；
///  · 加载失败时对应 getter 返回 null，调用方回退到原有 Canvas 手绘；
///  · 静态 Map，全战场复用，随 FlameGame 生命周期存在。
///
/// 素材来源：ruslan831/PlantsVsZombies-decompilation（EA/PopCap 版权资产，
/// 仅用于本地原型效果验证，不做分发）。
class ArtAssets {
  ArtAssets._();

  static final Map<String, Image> _images = {};

  /// 从原版 background1/3.jpg 裁出的纯草坪区域（760×390，接近游戏棋盘格比例），
  /// 避免整场景图拉伸后房子/马路变形糊在格子上。
  static const String bgDay = 'bg/lawn_day.jpg';
  static const String bgNight = 'bg/lawn_night.jpg';
  static const String bulletPea = 'bullet/ProjectilePea.png';
  static const String bulletSnow = 'bullet/ProjectileSnowPea.png';
  static const String bulletCactus = 'bullet/ProjectileCactus.png';
  static const String bulletStar = 'bullet/Projectile_star.png';

  static const List<String> _all = [
    bgDay, bgNight,
    bulletPea, bulletSnow, bulletCactus, bulletStar,
  ];

  /// 生产构建才加载外部素材；单元测试环境跳过
  /// （flutter test 的 asset bundle 不含新增图片，强行加载会产生框架级报错）。
  /// dart.vm.product 在 release APK 构建为 true，在 flutter test 为 false。
  static const bool _production = bool.fromEnvironment('dart.vm.product');

  /// 在 FlameGame.onLoad 里 await 一次。单个失败不影响其他。
  static Future<void> load(FlameGame game) async {
    if (!_production) return; // 测试环境：回退 Canvas，保持原有断言不变
    for (final key in _all) {
      try {
        // Flame 的 Images 默认前缀为 'images/'，直接传相对 key 即可。
        _images[key] = await game.images.load(key);
      } catch (_) {
        // 缺失 → getter 返回 null，渲染层回退 Canvas
      }
    }
  }

  static Image? get(String key) => _images[key];

  /// 调试/测试注入
  static void debugSet(String key, Image img) => _images[key] = img;
  static void debugClear() => _images.clear();
  static bool get isLoaded => _images.isNotEmpty;
}
