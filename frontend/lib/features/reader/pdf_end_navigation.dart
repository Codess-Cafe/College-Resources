import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class PdfEndNavigation extends StatelessWidget {
  const PdfEndNavigation({
    super.key,
    required this.visible,
    required this.duration,
    required this.onFirst,
    required this.onPrevious,
    required this.onNext,
  });

  final bool visible;
  final Duration duration;
  final VoidCallback onFirst;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Reserve the bottom-right corner for the assistant launcher.
      final narrow = constraints.maxWidth < (onPrevious == null ? 188 : 238);
      return Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: EdgeInsets.only(
            left: narrow ? 4 : 14,
            bottom: narrow && constraints.maxHeight >= 140
                ? 84
                : (constraints.maxHeight - 48).clamp(0.0, 18.0),
          ),
          child: IgnorePointer(
            ignoring: !visible,
            child: AnimatedSwitcher(
              duration: duration,
              transitionBuilder: _transition,
              child: !visible
                  ? null
                  : Material(
                      color: AppColors.surface,
                      shape: const StadiumBorder(
                        side: BorderSide(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onPrevious != null) ...[
                            IconButton(
                              tooltip: 'Open previous PDF',
                              color: AppColors.accent,
                              icon: const Icon(Icons.arrow_back_rounded),
                              onPressed: onPrevious,
                            ),
                            const SizedBox(
                              height: 20,
                              child: VerticalDivider(
                                width: 1,
                                color: AppColors.border,
                              ),
                            ),
                          ],
                          IconButton(
                            tooltip: 'Back to first page',
                            color: AppColors.accent,
                            icon: const Icon(
                              Icons.keyboard_double_arrow_up_rounded,
                            ),
                            onPressed: onFirst,
                          ),
                          const SizedBox(
                            height: 20,
                            child: VerticalDivider(
                              width: 1,
                              color: AppColors.border,
                            ),
                          ),
                          Tooltip(
                            message: onNext == null
                                ? 'No more PDFs'
                                : 'Open next PDF',
                            child: IconButton(
                              color: AppColors.accent,
                              disabledColor: AppColors.accent.withValues(
                                alpha: .27,
                              ),
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: onNext,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      );
    },
  );

  static Widget _transition(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .15),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      );
}
