# 口算保卫战（Kousuan Defense）

> 本说明提供简体中文与 English 两个版本。/ This document is available in 简体中文 and English.

儿童口算 × 植物大战僵尸式塔防。**Flutter + Flame 原生应用**，不是网页 / H5 / WebView 套壳。

- 包名：`com.example.kousuan_defense`
- 最低系统：Android 8.0（API 26） / iOS 13.0
- 横屏锁定 + 沉浸式全屏，适配 16:9 ~ 20:9
- **完全离线**：无网络权限、无广告、无内购、无任何外部请求
- **双语界面**（v0.20.0）：首次进入选简体中文 / English，之后在家长设置「其他」里随时切换，选择本地保存
- **素材**：角色与 UI 由 Flame 组件 / Canvas 手绘；草坪背景和子弹贴图来自本地 `assets/images/`（仅用于本地原型验证，非商业分发）；音频为本地 WAV/MP3

## 运行

```bash
flutter pub get
flutter run                       # 真机 / 模拟器
flutter test                      # 自测（198 项）
flutter build apk --release       # 出安装包
```

> 依赖版本锁定：`flame: ">=1.20.0 <1.21.0"`。
> Flame 1.21+ 依赖 Flutter 3.27 的 `Color.withValues`，在 Flutter 3.22~3.24 上编译不过。

## 目录结构

```
lib/
├── main.dart                 入口：横屏锁定、沉浸式、字体缩放、读语言选择、启动 GamePage
├── l10n/                     双语界面（v0.20.0）
│   ├── strings.dart          L10n 单例：t(中文, English) + 切换通知（默认中文）
│   └── lang_store.dart       语言选择本地持久化（shared_preferences）
├── math/
│   ├── question_generator.dart   题库：5 档难度、4 种运算、不连续出同题
│   └── wrong_book.dart           错题本
├── data/
│   ├── level.dart                关卡配置、难度曲线、BOSS 波次表
│   ├── economy.dart              经济：金币来源与消耗
│   ├── save.dart / progress_store.dart   存档与进度存储
├── game/                     战斗（纯 Flame，不含任何 Widget）
│   ├── battle_game.dart      主控 FlameGame：网格、生成、判定、结算、状态快照
│   ├── battle_grid.dart      5×9 网格坐标换算 + 配色常量
│   ├── plant.dart / zombie.dart   植物与僵尸（参数化配置）
│   ├── bullet.dart / e_projectiles.dart   子弹与敌方投射物
│   ├── attack_fx.dart / coin_fx.dart / feedback.dart / particle.dart / particles.dart  攻击与反馈特效
│   ├── lawn_background.dart  草坪背景渲染
│   └── art_assets.dart       本地图片素材加载（仅 release，失败回退 Canvas）
├── ui/                       界面（Widget 层，只读 game.state）
│   ├── game_page.dart        主页面布局、暂停菜单、结算页、生命周期
│   ├── top_bar.dart          爱心 / 关卡 / 金币 / 连击 / 静音 / 暂停（题干优先，全程不遮挡）
│   ├── question_banner.dart / choice_pad.dart / shop_bar.dart   题干、四选一、商店
│   ├── codex_page.dart / parent_settings.dart / practice_overlay.dart   图鉴、家长设置、试练
│   ├── language_select_page.dart  首次进入的语言选择页（简体中文 / English）
│   └── theme.dart            配色、主题、SoftPanel、BigButton
└── audio/
    ├── audio_manager.dart / sound.dart / haptic.dart   音效、背景音乐、震动
    └── audio_assets.dart     音频资源映射
assets/
├── audio/                    本地音频（BGM + 音效）
└── images/                   草坪背景与子弹贴图（本地原型验证用）
test/                         回归测试（题库、战斗、顶栏、特效、难度等）
```

## 工程要点（踩过的坑，已修）

1. **组件树并发修改**：Flame 在 `updateTree` 里遍历 children。判定阶段只打标记，
   增删统一登记进 `_pendingOps`，在 `update()` 最开头 flush，`super.update(dt)` 放最后。
2. **`removeFromParent()` 不摘引用**：Flame 1.20 里它只置空 parent，组件仍会被 update/render。
   `_detach()` 先 `parent.children.remove(c)` 再 `removeFromParent()`。
3. **子弹漏判**：子弹每帧约 6~23px，僵尸受击框约 49px 宽，单点采样会被整帧跨过。
   改为「本帧位移线段与受击框求交」。
4. **子弹首帧瞬移**：Flame 先 update 后挂载，新组件第一次 update 跳过位移。
5. **漏怪误判**：判定用僵尸中心 x 与草坪左边界比较，不叠加半身宽。
6. **首帧 setState during build**：`onLoad` 里同步写 `ValueNotifier` 会撞上首帧 build，
   初始状态延后一个 microtask 派发。
7. **布局溢出**：顶栏/答题区/商店给固定高度，战场用 `Expanded` 吃剩余空间，
   16:9 与 20:9 实测均无溢出。
8. **子弹打不到僵尸**：僵尸从右往左走、植物在左侧，早期子弹却朝左飞。
   现在 `Bullet.direction = +1`，枪口在植株右侧，飞出右边界回收。
9. **暂停按钮点不动**：暂停浮层原来只盖在战场 Stack 里。现在挂在根级 Stack，
   全屏遮罩，永远在答题区之上。
10. **静音后背景音乐回不来**：`muted` 曾把「想播放」的意图一起清掉。
    现在拆成 `_bgmStarted`（意图）+ `PlayerState`（实际状态），暂停只是 pause。
11. **题干压草坪**：战场顶部留 48dp 空白条专放题干，草坪不再被遮挡。

---

## English

Kids math × Plants-vs-Zombies-style tower defense. **Native Flutter + Flame app** — not a web / H5 / WebView wrapper.

- Package: `com.example.kousuan_defense`
- Minimum OS: Android 8.0 (API 26) / iOS 13.0
- Landscape lock + immersive fullscreen, fits 16:9 ~ 20:9
- **Fully offline**: no network permission, no ads, no in-app purchases, no external requests
- **Bilingual UI** (v0.20.0): pick 简体中文 / English on first launch; switch anytime in Parent Settings → Other; the choice is saved locally
- **Assets**: characters and UI are hand-drawn with Flame components / Canvas; lawn background and bullet textures are local under `assets/images/` (for local prototyping only, not for commercial distribution); audio is local WAV/MP3

## Run

```bash
flutter pub get
flutter run                       # device / simulator
flutter test                      # self-tests (198 tests)
flutter build apk --release       # build the installer
```

> Dependency pinned: `flame: ">=1.20.0 <1.21.0"`.
> Flame 1.21+ requires Flutter 3.27's `Color.withValues` and won't compile on Flutter 3.22~3.24.

## Project Structure

```
lib/
├── main.dart                 Entry: landscape lock, immersive mode, font scaling, load language choice, launch GamePage
├── l10n/                     Bilingual UI (v0.20.0)
│   ├── strings.dart          L10n singleton: t(Chinese, English) + change notifier (defaults to Chinese)
│   └── lang_store.dart       Local persistence of language choice (shared_preferences)
├── math/
│   ├── question_generator.dart   Question bank: 5 difficulty tiers, 4 operations, no repeated questions in a row
│   └── wrong_book.dart           Wrong-answer book
├── data/
│   ├── level.dart                Level config, difficulty curve, BOSS wave schedule
│   ├── economy.dart              Economy: coin sources and sinks
│   ├── save.dart / progress_store.dart   Save and progress storage
├── game/                     Battle (pure Flame, no Widgets)
│   ├── battle_game.dart      Main FlameGame: grid, spawning, judging, settlement, state snapshot
│   ├── battle_grid.dart      5×9 grid coordinate mapping + color constants
│   ├── plant.dart / zombie.dart   Plants and zombies (parameterized config)
│   ├── bullet.dart / e_projectiles.dart   Bullets and enemy projectiles
│   ├── attack_fx.dart / coin_fx.dart / feedback.dart / particle.dart / particles.dart  Attack and feedback effects
│   ├── lawn_background.dart  Lawn background rendering
│   └── art_assets.dart       Local image asset loading (release only, falls back to Canvas)
├── ui/                       Interface (Widget layer, reads game.state only)
│   ├── game_page.dart        Main page layout, pause menu, result page, lifecycle
│   ├── top_bar.dart          Hearts / level / coins / combo / mute / pause (question text priority, never covered)
│   ├── question_banner.dart / choice_pad.dart / shop_bar.dart   Question, 4-choice pad, shop
│   ├── codex_page.dart / parent_settings.dart / practice_overlay.dart   Codex, Parent Settings, practice
│   ├── language_select_page.dart  First-launch language selector (简体中文 / English)
│   └── theme.dart            Colors, theme, SoftPanel, BigButton
└── audio/
    ├── audio_manager.dart / sound.dart / haptic.dart   SFX, BGM, vibration
    └── audio_assets.dart     Audio resource mapping
assets/
├── audio/                    Local audio (BGM + SFX)
└── images/                   Lawn background and bullet textures (local prototyping)
test/                         Regression tests (question bank, battle, top bar, effects, difficulty, etc.)
```

## Engineering Notes (pitfalls found and fixed)

1. **Concurrent component-tree modification**: Flame iterates children inside `updateTree`. During judgment, only mark targets; register all add/remove into `_pendingOps`, flush at the very start of `update()`, and put `super.update(dt)` last.
2. **`removeFromParent()` doesn't drop references**: In Flame 1.20 it only nulls `parent`; the component still gets update/render. `_detach()` removes from `parent.children` first, then calls `removeFromParent()`.
3. **Bullet misses**: A bullet moves ~6–23px per frame while a zombie's hitbox is ~49px wide; single-point sampling can skip the entire frame. Changed to "this frame's displacement segment intersects the hitbox".
4. **Bullet first-frame teleport**: Flame updates before mounting, so a new component's first update skips displacement.
5. **Leak misjudgment**: Judgment compares the zombie's center x with the lawn's left edge, without adding half its body width.
6. **First-frame setState during build**: Writing a `ValueNotifier` synchronously inside `onLoad` collides with the first build; the initial state is dispatched one microtask later.
7. **Layout overflow**: Top bar / answer area / shop get fixed heights; the battlefield uses `Expanded` for the remaining space. No overflow at 16:9 or 20:9 in testing.
8. **Bullets can't hit zombies**: Zombies walk right to left, plants are on the left, but early bullets flew left. Now `Bullet.direction = +1`, the muzzle is on the plant's right side, and bullets are recycled past the right edge.
9. **Pause button unclickable**: The pause overlay used to live only inside the battlefield Stack. Now it is attached to the root Stack with a full-screen mask, always above the answer area.
10. **BGM doesn't come back after mute**: `muted` used to clear the "want to play" intent too. Now split into `_bgmStarted` (intent) + `PlayerState` (actual state); pause is just a pause.
11. **Question text over the lawn**: The battlefield top reserves a 48dp blank strip for the question; the lawn is no longer covered.
