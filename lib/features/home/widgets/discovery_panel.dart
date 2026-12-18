import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import 'college_search_form.dart';

class DiscoveryPanel extends StatelessWidget {
  const DiscoveryPanel({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Container(
      padding: EdgeInsets.all(constraints.maxWidth < 400 ? 20 : 34),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        gradient: RadialGradient(
          center: Alignment.topRight,
          radius: .82,
          colors: [
            Color.lerp(
              AppColors.surface,
              AppColors.accent,
              .045,
            )!.withValues(alpha: .92),
            AppColors.surface.withValues(alpha: .89),
          ],
        ),
        boxShadow: const [BoxShadow(color: Color(0x38000000), blurRadius: 24)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Find your subjects.',
              style: AppTypography.display.copyWith(fontSize: 42),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Everything here is sorted by your university.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 28),
          const CollegeSearchForm(),
        ],
      ),
    ),
  );
}
