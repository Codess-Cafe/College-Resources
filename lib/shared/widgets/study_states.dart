import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

class StudyLoading extends StatelessWidget {
  const StudyLoading({
    super.key,
    this.compact = false,
    this.message = 'A little moment, please.',
  });

  final bool compact;
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Getting things ready. $message',
    liveRegion: true,
    excludeSemantics: true,
    child: _Presentation(
      inline: compact,
      leading: const _Tubelight(),
      heading: 'Getting things',
      emphasis: 'ready.',
      description: message,
    ),
  );
}

class _Tubelight extends StatefulWidget {
  const _Tubelight();

  @override
  State<_Tubelight> createState() => _TubelightState();
}

class _TubelightState extends State<_Tubelight>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      width: 116,
      height: 4,
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        color: AppColors.border,
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, child) => Align(
          alignment: Alignment(
            2 * Curves.easeInOut.transform(_controller.value) - 1,
            0,
          ),
          child: child,
        ),
        child: Container(
          width: 40,
          height: 4,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: AppColors.accent,
            shadows: [
              BoxShadow(
                color: AppColors.accent.withValues(alpha: .5),
                blurRadius: 8,
              ),
              BoxShadow(
                color: AppColors.accent.withValues(alpha: .25),
                blurRadius: 18,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class StudyEmptyState extends StatelessWidget {
  const StudyEmptyState({
    super.key,
    this.eyebrow = 'CONTENT UNAVAILABLE',
    this.heading = 'Nothing here',
    this.emphasis = 'yet.',
    this.description = "This resource is currently unavailable. There's still plenty more to explore.",
    this.actionLabel = 'Explore resources',
    this.onAction,
    this.secondaryAction,
    this.inline = false,
    this.decorated = true,
    this.watermark,
  });

  final String eyebrow, heading, emphasis, description, actionLabel;
  final VoidCallback? onAction;
  final Widget? secondaryAction, watermark;
  final bool inline, decorated;

  @override
  Widget build(BuildContext context) => _Presentation(
    inline: inline,
    eyebrow: eyebrow,
    heading: heading,
    emphasis: emphasis,
    description: description,
    actionLabel: actionLabel,
    onAction: onAction,
    secondaryAction: secondaryAction,
    background: decorated
        ? watermark ?? const CustomPaint(painter: _DocumentPainter())
        : null,
  );
}

class StudyErrorState extends StatelessWidget {
  const StudyErrorState({
    super.key,
    this.eyebrow = 'AN UNEXPECTED HICCUP',
    this.heading = 'Something went',
    this.emphasis = 'wrong.',
    this.description =
        "We couldn't load this content right now. Give it another try.",
    this.onRetry,
    this.inline = false,
  });

  final String eyebrow, heading, emphasis, description;
  final VoidCallback? onRetry;
  final bool inline;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: _Presentation(
      inline: inline,
      eyebrow: eyebrow,
      heading: heading,
      emphasis: emphasis,
      description: description,
      actionLabel: 'Try again',
      onAction: onRetry,
      background: const CustomPaint(painter: _LinkPainter()),
    ),
  );
}

class _Presentation extends StatelessWidget {
  const _Presentation({
    required this.inline,
    required this.heading,
    required this.emphasis,
    required this.description,
    this.eyebrow,
    this.leading,
    this.background,
    this.actionLabel,
    this.onAction,
    this.secondaryAction,
  });

  final bool inline;
  final String heading, emphasis, description;
  final String? eyebrow, actionLabel;
  final Widget? leading, background, secondaryAction;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final size = inline
          ? (width * .085).clamp(30.0, 42.0)
          : (width * .112).clamp(36.0, 76.0);
      final artSize = math.min(width * .94, inline ? 290.0 : 580.0);
      final content = Stack(
        alignment: Alignment.center,
        children: [
          if (background != null)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Center(
                    child: SizedBox.square(
                      dimension: artSize,
                      child: background,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: inline ? 8 : 20,
              vertical: inline ? 24 : 44,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[
                    leading!,
                    const SizedBox(height: 34),
                  ],
                  if (eyebrow != null) ...[
                    Text(
                      eyebrow!,
                      textAlign: TextAlign.center,
                      style: AppTypography.label.copyWith(
                        color: AppColors.muted,
                        letterSpacing: 2.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Semantics(
                    header: true,
                    child: Text.rich(
                      TextSpan(
                        text: '$heading ',
                        children: [
                          TextSpan(
                            text: emphasis,
                            style: const TextStyle(
                              color: AppColors.accent,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: AppTypography.display.copyWith(
                        fontSize: size,
                        height: 1.08,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Text(
                      description,
                      textAlign: TextAlign.center,
                      style: AppTypography.body.copyWith(
                        color: AppColors.muted,
                        fontSize: inline ? 14 : 16,
                        height: 1.5,
                      ),
                    ),
                  ),
                  if (onAction != null || secondaryAction != null) ...[
                    const SizedBox(height: 28),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        if (onAction != null)
                          FilledButton(
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.background,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 26,
                                vertical: 14,
                              ),
                            ),
                            onPressed: onAction,
                            child: Text(
                              actionLabel!,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ?secondaryAction,
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
      if (inline) return SizedBox(width: double.infinity, child: content);
      return ColoredBox(
        color: AppColors.background,
        child: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: bounds.hasBoundedHeight ? bounds.maxHeight : 0,
              ),
              child: content,
            ),
          ),
        ),
      );
    },
  );
}

class _DocumentPainter extends CustomPainter {
  const _DocumentPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 400);
    canvas.rotate(-.18);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accent.withValues(alpha: .13);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-122, -160, 122, 160),
        const Radius.circular(24),
      ),
      pen,
    );
    for (final y in [-91.0, -46.0, -1.0, 44.0, 89.0]) {
      canvas.drawLine(Offset(-78, y), Offset(y == 89 ? 24 : 78, y), pen);
    }
  }

  @override
  bool shouldRepaint(_DocumentPainter oldDelegate) => false;
}

class _LinkPainter extends CustomPainter {
  const _LinkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 400);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppColors.accent.withValues(alpha: .20),
          AppColors.accent.withValues(alpha: .025),
        ],
      ).createShader(const Rect.fromLTRB(-180, -134, 180, 134));
    final rotation = Matrix4.rotationZ(-35 * math.pi / 180);
    final path = Path();
    for (final side in [-1.0, 1.0]) {
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(side * 100, 0),
            width: 158,
            height: 88,
          ),
          const Radius.circular(44),
        ),
      );
      for (final x in [-1.0, 0.0, 1.0]) {
        path.moveTo(x * 19, side * 50);
        path.lineTo(x * 30, side * (x == 0 ? 80 : 69));
      }
    }
    canvas.drawPath(path.transform(rotation.storage), pen);
  }

  @override
  bool shouldRepaint(_LinkPainter oldDelegate) => false;
}
