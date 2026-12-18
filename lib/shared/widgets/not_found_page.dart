import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'study_states.dart';

class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: StudyEmptyState(
        eyebrow: 'A LITTLE LOST?',
        heading: 'Well, this is',
        emphasis: 'awkward.',
        description:
            "The page you're looking for doesn't exist or may have been moved.",
        actionLabel: 'Back to home',
        onAction: () => context.go('/'),
        watermark: Center(
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.accent.withValues(alpha: .24),
                AppColors.accent.withValues(alpha: .025),
              ],
            ).createShader(bounds),
            child: FittedBox(
              child: Text(
                '404',
                style: AppTypography.display.copyWith(fontSize: 480),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
