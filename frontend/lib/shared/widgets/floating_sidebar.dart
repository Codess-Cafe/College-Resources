import 'package:flutter/material.dart';

import '../../data/models/mock_role.dart';

import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../features/saved/mock_auth.dart';
import '../../features/saved/saved_session.dart';

const navigationDestinations = [
  (path: '/', label: 'Home', icon: Icons.home_outlined),

  (
    path: '/ai-assistant',
    label: 'AI Assistant',
    icon: Icons.chat_bubble_outline_rounded,
  ),
  (
    path: '/contributions',
    label: 'Contributions',
    icon: Icons.add_circle_outline_rounded,
  ),
  (path: '/saved', label: 'Saved Resources', icon: Icons.star_outline_rounded),
  (path: '/profile', label: 'Profile', icon: Icons.person_outline_rounded),
];

class FloatingSidebar extends StatelessWidget {
  const FloatingSidebar({super.key, required this.path, required this.compact});

  final String path;
  final bool compact;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface.withValues(alpha: .93),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: const BorderSide(color: AppColors.border),
    ),
    child: Padding(
      padding: compact
          ? const EdgeInsets.symmetric(vertical: 3)
          : const EdgeInsets.all(5),
      child: Flex(
        direction: compact ? Axis.horizontal : Axis.vertical,
        mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final destination in navigationDestinations)
            if (destination.path != '/contributions' ||
                SavedSession.maybeOf(context)?.auth.role ==
                    MockRole.contributor)
              Semantics(
                selected: path == destination.path,
                child: IconButton(
                  tooltip: destination.label,
                  onPressed: () async {
                    final session = SavedSession.maybeOf(context);
                    const protected = {
                      '/ai-assistant',
                      '/profile',
                      '/saved',
                      '/contributions',
                    };
                    if (session != null &&
                        protected.contains(destination.path) &&
                        session.auth.role == null &&
                        session.auth.initialized) {
                      if (!await showMockLogin(context, session.auth)) return;
                    }
                    if (context.mounted) context.go(destination.path);
                  },
                  color: path == destination.path
                      ? AppColors.accent
                      : AppColors.muted,
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size(compact ? 40 : 46, 48),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: path == destination.path
                        ? AppColors.elevated
                        : null,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  icon: Icon(destination.icon, size: 21),
                ),
              ),
        ],
      ),
    ),
  );
}
