import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart';

import 'mock_auth.dart';

Widget buildContributorGoogleButton({
  required MockAuth auth,
  required String accountIntent,
  required bool enabled,
  required VoidCallback onStarted,
  required VoidCallback onCompleted,
  required ValueChanged<Object> onFailed,
}) => _WebContributorGoogleButton(
  auth: auth,
  accountIntent: accountIntent,
  enabled: enabled,
  onStarted: onStarted,
  onCompleted: onCompleted,
  onFailed: onFailed,
);

class _WebContributorGoogleButton extends StatefulWidget {
  const _WebContributorGoogleButton({
    required this.auth,
    required this.accountIntent,
    required this.enabled,
    required this.onStarted,
    required this.onCompleted,
    required this.onFailed,
  });

  final MockAuth auth;
  final String accountIntent;
  final bool enabled;
  final VoidCallback onStarted;
  final VoidCallback onCompleted;
  final ValueChanged<Object> onFailed;

  @override
  State<_WebContributorGoogleButton> createState() =>
      _WebContributorGoogleButtonState();
}

class _WebContributorGoogleButtonState
    extends State<_WebContributorGoogleButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _subscription;
  late final Future<void> _initialized;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _subscription = GoogleSignIn.instance.authenticationEvents.listen(
      _onAuthenticationEvent,
      onError: (Object error) {
        if (!mounted) return;
        widget.onFailed(
          error is GoogleSignInException
              ? const AuthException(
                  'Google sign-in could not be completed. Try again.',
                )
              : error,
        );
      },
    );
    _initialized = widget.auth.initializeGoogleSignIn();
  }

  Future<void> _onAuthenticationEvent(
    GoogleSignInAuthenticationEvent event,
  ) async {
    if (event is! GoogleSignInAuthenticationEventSignIn ||
        !widget.enabled ||
        _busy) {
      return;
    }
    _busy = true;
    widget.onStarted();
    try {
      await widget.auth.signInWithGoogleAccount(
        event.user,
        accountIntent: widget.accountIntent,
      );
      if (mounted) widget.onCompleted();
    } catch (error) {
      _busy = false;
      if (mounted) widget.onFailed(error);
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _initialized,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: null,
          child: const Text('Google sign-in is unavailable.'),
        );
      }
      if (snapshot.connectionState != ConnectionState.done || !widget.enabled) {
        return const SizedBox(
          height: 44,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return LayoutBuilder(
        builder: (_, constraints) => Center(
          child: SizedBox(
            height: 44,
            width: constraints.maxWidth.clamp(0.0, 320.0),
            child: renderButton(
              configuration: GSIButtonConfiguration(
                theme: GSIButtonTheme.filledBlack,
                shape: GSIButtonShape.pill,
                minimumWidth: constraints.maxWidth.clamp(0.0, 320.0),
              ),
            ),
          ),
        ),
      );
    },
  );
}
