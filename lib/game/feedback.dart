import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import '../audio/haptic.dart';
import '../audio/sound.dart';
import 'attack_fx.dart';
import 'coin_fx.dart'; // v0.18.3：向日葵收金币特效
import 'lawn_background.dart' show FloatingText, LightningBolt;
import 'particle.dart';
import 'particles.dart';
import '../l10n/strings.dart';

/// ===================================================================
/// 阶段 4A：统一反馈入口（需求指定文件 lib/game/feedback.dart）
/// ===================================================================
///
/// 答对 / 答错 / 连击奖励 / BOSS / 失败等的「音效 + 震动 + 粒子」
/// 一律从这里发，避免调用点散落各处、漏掉某一路反馈。
///
/// 战场在 onLoad 时调用 [attach] 注入粒子池与飘字挂载层；
/// 测试环境不 attach 时所有视觉反馈自动降级为 no-op，只有音效震动照走
/// （它们各自有测试环境防护）。
class Feedback {
  Feedback._();

  static ParticlePool? _pool;
  static PositionComponent? _overlay;
  static Vector2 Function()? _screenSize;

  /// 战场初始化时注入
  static void attach({
    required ParticlePool pool,
    required PositionComponent overlay,
    required Vector2 Function() screenSize,
  }) {
    _pool = pool;
    _overlay = overlay;
    _screenSize = screenSize;
  }

  static void _addFx(Component c) => _overlay?.add(c);

  // ---------------------------------------------------------------
  // 各事件
  // ---------------------------------------------------------------

  /// 答对：音效 + 轻震 + 星星粒子 + "+N 金币"上升飘字
  static void correct(Vector2 at, int coinGain) {
    Sound.correct();
    Haptics.correct();
    _pool?.spawn(Effects.correctStars(at));
    _addFx(FloatingText(
      position: at.clone()..add(Vector2(70, 0)),
      text: '+$coinGain${L10n.I.t(' 金币', ' Coins')}',
      color: const Color(0xFFFFC93C),
      fontSize: 28,
    ));
  }

  /// 答错：柔和低音 + 极轻震（不扣心不罚币，温和提示）
  static void wrong(Vector2 at) {
    Sound.wrong();
    Haptics.wrong();
    _pool?.spawn(ParticleBurst(
      origin: at,
      color: const Color(0xFFB8A88F),
      count: 5,
      spread: 90,
      life: 0.4,
      sizeRange: const [2.0, 4.0],
    ));
  }

  /// 子弹发射
  static void shot() => Sound.shot();

  /// 子弹命中
  static void hit(Vector2 at, Color color) {
    Sound.hit();
    _pool?.spawn(Effects.hit(at, color));
  }

  /// 需求：每次击中在僵尸头上显示伤害数字（0.5 显示为 0.5，1 显示为 1）
  static void damage(Vector2 at, double dmg) {
    // 伤害数字不发音（子弹音已在 hit 里播过，避免连发时音效叠成噪音）
    final text = dmg == dmg.roundToDouble()
        ? dmg.toInt().toString()
        : dmg.toStringAsFixed(1);
    _addFx(FloatingText(
      position: at.clone(),
      text: '-$text',
      color: const Color(0xFFFF6B6B),
      fontSize: 22,
      duration: 0.7,
      rise: 34,
    ));
  }

  /// 扩展包 D：盾牌破碎 —— 灰白碎片迸溅 + 碎裂音（复用命中粒子放大）
  static void shieldBreak(Vector2 at) {
    for (int i = 0; i < 3; i++) {
      _pool?.spawn(Effects.hit(
        at + Vector2((i - 1) * 18.0, -12.0 + i * 10.0),
        const Color(0xFFB9C4CC),
      ));
    }
  }

  /// 扩展包 A：闪电芦苇的电击特效（折线 + 闪光）
  static void zap(Vector2 from, Vector2 to) {
    _addFx(LightningBolt(from: from, to: to));
  }

  /// v0.18.0：植物专属攻击特效（形状 / 颜色 / 方向各不相同，见 [FxStyle]）。
  /// 与命中粒子叠加使用：粒子负责「打到了」，这里负责「谁在打、怎么打」。
  static void attackFx(
    FxStyle style,
    Vector2 from,
    Vector2 to, {
    required Color color,
    Color? secondary,
    double width = 1.0,
    double ringRadius = 56,
    double life = 0.42,
    double strength = 1.0,
  }) {
    _addFx(PlantAttackFx(
      style: style,
      from: from,
      to: to,
      color: color,
      secondary: secondary,
      thickness: width,
      ringRadius: ringRadius,
      life: life,
      strength: strength,
    ));
  }

  /// v0.18.3：向日葵收金币 —— 金色小硬币从花盘上冒出来、上浮旋转淡出。
  /// [at] 是花盘位置；[count] 为冒出枚数。
  static void coinPop(Vector2 at, {int count = 3}) {
    _addFx(CoinPopFx(at: at, count: count));
  }

  /// 命中处的大型火花（比 hit 更醒目，用于「必中」类强力攻击）
  /// v0.18.2：按 40% 强度弱化（它也是 v0.18.0 随攻击特效一起加的）
  static void impactSpark(Vector2 at, Color color) {
    _pool?.spawn(ParticleBurst(
      origin: at,
      color: color,
      count: 12,
      spread: 300,
      life: 0.42,
      sizeRange: const [3.5, 8.0],
      hitStyle: true,
    ));
  }

  /// 僵尸死亡：小方块消散粒子
  static void zombieDeath(Vector2 at, {bool isGiant = false}) {
    Sound.zombieDie();
    _pool?.spawn(ParticleBurst(
      origin: at,
      color: isGiant ? const Color(0xFF87986F) : const Color(0xFF9BB58F),
      count: isGiant ? 20 : 14,
      spread: isGiant ? 340 : 250,
      life: 0.75,
      sizeRange: const [3.0, 7.5],
      square: true,
    ));
  }

  /// 连击奖励：音效 + 中震 + 全屏闪光 + "太棒了！"大字
  static void comboReward() {
    Sound.comboReward();
    Haptics.combo();
    final size = _screenSize?.call();
    if (size != null) _addFx(ComboFlash(screenSize: size));
    final at = _comboTextAt();
    if (at != null) {
      _addFx(FloatingText(
        position: at,
        text: L10n.I.t('太棒了！', 'Awesome!'),
        color: const Color(0xFFFF7043),
        fontSize: 46,
        duration: 1.4,
        rise: 50,
      ));
    }
  }

  /// BOSS 出现：警报音 + BGM 切到 bgm_boss + 中震
  /// （横幅与屏幕震动由战场自己负责）
  static void boss() {
    Sound.bossWarning();
    Sound.bgmBoss(); // 阶段 6：切曲走 250ms 淡出淡入
    Haptics.boss();
  }

  /// 过关
  static void victory() {
    Sound.victory();
    Haptics.victory();
  }

  /// 失败 / 漏怪扣心：重震
  static void fail() {
    Sound.fail();
    Haptics.fail();
  }

  /// 通用轻点
  static void tap() {
    Sound.tap();
    Haptics.tap();
  }

  static Vector2? _comboTextAt() {
    final size = _screenSize?.call();
    if (size == null) return null;
    return Vector2(size.x * 0.5, size.y * 0.4);
  }
}
