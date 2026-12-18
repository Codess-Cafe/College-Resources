import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A small message card in the bottom right corner. It follows the app theme
/// and shows a thin bar that runs out when the message is about to close.
void showAppToast(
  BuildContext context, {
  required String title,
  String? message,
  IconData icon = Icons.check_rounded,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final width = MediaQuery.sizeOf(context).width;
  const cardWidth = 340.0;
  const edge = 16.0;
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        duration: duration,
        margin: EdgeInsets.only(
          left: math.max(edge, width - cardWidth - edge),
          right: edge,
          bottom: edge,
        ),
        content: _ToastCard(
          title: title,
          message: message,
          icon: icon,
          duration: duration,
          animate: !reduceMotion,
          onClose: messenger.hideCurrentSnackBar,
        ),
      ),
    );
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.title,
    required this.message,
    required this.icon,
    required this.duration,
    required this.animate,
    required this.onClose,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Duration duration;
  final bool animate;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 18)],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 6, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: AppColors.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        if (message != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            message!,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  onPressed: onClose,
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  color: AppColors.muted,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 3,
            child: animate
                ? TweenAnimationBuilder<double>(
                    tween: Tween(begin: 1, end: 0),
                    duration: duration,
                    builder: (context, value, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: value,
                        child: const ColoredBox(
                          color: AppColors.accent,
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                  )
                : const ColoredBox(color: AppColors.accent),
          ),
        ],
      ),
    ),
  );
}
