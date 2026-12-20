import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'theme.dart';

/// ===================================================================
/// 首次进入语言选择页（v0.20.0）
/// ===================================================================
///
/// 只在从未选过语言时显示一次。两个大按钮：简体中文 / English，
/// 选完写本地存档并进入游戏。之后可在家长设置里随时切换。
class LanguageSelectPage extends StatelessWidget {
  const LanguageSelectPage({super.key, required this.onSelected});

  final void Function(AppLang lang) onSelected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.sky, AppColors.cream],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '🌻',
                    style: TextStyle(fontSize: 72),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '口算保卫战',
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                  const Text(
                    'Math Defense',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.skyDeep,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '请选择语言  /  Choose your language',
                    style: TextStyle(
                      fontSize: 20,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 240,
                        child: BigButton(
                          label: '简体中文',
                          fontSize: 28,
                          minSize: 84,
                          color: AppColors.grass,
                          onPressed: () => onSelected(AppLang.zh),
                        ),
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 240,
                        child: BigButton(
                          label: 'English',
                          fontSize: 28,
                          minSize: 84,
                          color: AppColors.skyDeep,
                          onPressed: () => onSelected(AppLang.en),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
