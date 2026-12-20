import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/mock_role.dart';
import 'contributor_google_button.dart';
import 'mock_auth.dart';

const _scrim = Color(0xb8000000);
Duration _motion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 190);

Future<bool> showMockLogin(BuildContext context, MockAuth auth) async {
  final role = await showGeneralDialog<MockRole>(
    context: context,
    barrierColor: _scrim,
    transitionDuration: _motion(context),
    transitionBuilder: (_, animation, _, child) {
      final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: progress,
        child: ScaleTransition(
          scale: Tween(begin: .97, end: 1.0).animate(progress),
          child: child,
        ),
      );
    },
    pageBuilder: (context, _, _) => _LoginDialog(
      auth: auth,
      onExit: (role) => Navigator.of(context).pop(role),
    ),
  );
  if (!context.mounted) return false;
  if (role == MockRole.admin) context.go('/admin');
  if (role == MockRole.contributor) context.go('/contributor');
  return role == MockRole.user;
}

// Keep the public page underneath a deep link. The router owns continuation
// after authentication, including validation of the destination and role.
class LoginLanding extends StatelessWidget {
  const LoginLanding({
    super.key,
    required this.auth,
    required this.child,
    this.destination,
  });
  final MockAuth auth;
  final Widget child;
  final String? destination;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ExcludeSemantics(
        child: ExcludeFocus(child: TickerMode(enabled: false, child: child)),
      ),
      const ModalBarrier(color: _scrim, dismissible: false),
      ListenableBuilder(
        listenable: auth,
        builder: (_, _) {
          if (!auth.initialized) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            );
          }
          return _LoginDialog(
            key: ValueKey(destination),
            auth: auth,
            initialRole: switch (Uri.tryParse(destination ?? '')?.path) {
              '/admin' => MockRole.admin,
              '/contributor' => MockRole.contributor,
              _ => MockRole.user,
            },
            onExit: (role) {
              if (role == null) context.go('/');
            },
          );
        },
      ),
    ],
  );
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({
    super.key,
    required this.auth,
    required this.onExit,
    this.initialRole = MockRole.user,
  });
  final MockAuth auth;
  final MockRole initialRole;
  final ValueChanged<MockRole?> onExit;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  late MockRole role = widget.initialRole;
  bool busy = false;
  String? error;

  @override
  Widget build(BuildContext context) {
    final close = busy ? null : () => widget.onExit(null);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        constraints: const BoxConstraints(maxWidth: 464),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: AppColors.border),
        ),
        child: LayoutBuilder(
          builder: (_, box) => SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: box.maxWidth < 400 ? 16 : 32,
              vertical: 18,
            ),
            child: DefaultTextStyle(
              style: AppTypography.body.copyWith(
                color: AppColors.muted,
                fontSize: 15,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Close',
                      onPressed: close,
                      color: AppColors.muted,
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      text: 'Welcome ',
                      children: const [
                        TextSpan(
                          text: 'back.',
                          style: TextStyle(
                            color: AppColors.accent,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                    style: AppTypography.display.copyWith(
                      color: AppColors.text,
                      fontSize: box.maxWidth < 360 ? 40 : 50,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Sign in to save resources, contribute and make the most of your study space.',
                  ),
                  const SizedBox(height: 26),
                  _Roles(
                    role: role,
                    onSelect: busy
                        ? null
                        : (value) => setState(() {
                            role = value;
                            error = null;
                          }),
                  ),
                  const SizedBox(height: 12),
                  Text(switch (role) {
                    MockRole.user =>
                      'Access your saved PDFs and personal profile.',
                    MockRole.contributor =>
                      'Manage resources for your assigned institutions.',
                    MockRole.admin =>
                      'Use an authorized administrator account.',
                  }, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 26),
                  Semantics(
                    liveRegion: true,
                    label: busy ? 'Signing in' : null,
                    child: ContributorGoogleButton(
                      auth: widget.auth,
                      accountIntent: role.name,
                      enabled: !busy,
                      onStarted: () => setState(() {
                        busy = true;
                        error = null;
                      }),
                      onCompleted: () {
                        if (mounted) widget.onExit(role);
                      },
                      onFailed: (failure) {
                        if (!mounted) return;
                        setState(() {
                          busy = false;
                          error = failure is AuthException
                              ? failure.message
                              : 'Google sign-in failed. Try again.';
                        });
                      },
                    ),
                  ),
                  if (busy || error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error ?? 'Signing in…',
                          style: TextStyle(
                            fontSize: 13,
                            color: busy ? AppColors.muted : AppColors.accent,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: close,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                      textStyle: AppTypography.body.copyWith(fontSize: 14),
                    ),
                    child: const Text('Continue as guest'),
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

class _Roles extends StatelessWidget {
  const _Roles({required this.role, required this.onSelect});
  final MockRole role;
  final ValueChanged<MockRole>? onSelect;
  static const options = [
    (MockRole.user, 'Student', Icons.school_outlined),
    (MockRole.contributor, 'Contributor', Icons.menu_book_outlined),
    (MockRole.admin, 'Admin', Icons.shield_outlined),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final compact =
          box.maxWidth < 376 || MediaQuery.textScalerOf(context).scale(13) > 14;
      final index = options.indexWhere((item) => item.$1 == role);
      return DecoratedBox(
        decoration: const ShapeDecoration(
          color: Color(0xff101010),
          shape: StadiumBorder(side: BorderSide(color: AppColors.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: _motion(context),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(index - 1.0, 0),
                  child: const FractionallySizedBox(
                    widthFactor: 1 / 3,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Color(0x26ff783e),
                        shape: StadiumBorder(
                          side: BorderSide(color: Color(0x55ff783e)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (value, label, icon) in options)
                    Expanded(
                      child: Semantics(
                        selected: role == value,
                        button: true,
                        child: TextButton(
                          onPressed: onSelect == null
                              ? null
                              : () => onSelect!(value),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 48),
                            foregroundColor: role == value
                                ? AppColors.accent
                                : AppColors.muted,
                            overlayColor: AppColors.accent,
                            textStyle: AppTypography.body.copyWith(
                              fontSize: compact ? 12 : 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          child: Flex(
                            direction: compact
                                ? Axis.vertical
                                : Axis.horizontal,
                            mainAxisSize: MainAxisSize.min,
                            spacing: compact ? 3 : 6,
                            children: [
                              Icon(icon, size: 17),
                              if (compact)
                                Text(label, textAlign: TextAlign.center)
                              else
                                Flexible(
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
