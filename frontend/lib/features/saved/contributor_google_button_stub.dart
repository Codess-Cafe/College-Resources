import 'package:flutter/material.dart';

import 'mock_auth.dart';

Widget buildContributorGoogleButton({
  required MockAuth auth,
  required String accountIntent,
  required bool enabled,
  required VoidCallback onStarted,
  required VoidCallback onCompleted,
  required ValueChanged<Object> onFailed,
}) => SizedBox(
  width: double.infinity,
  child: OutlinedButton.icon(
    onPressed: !enabled
        ? null
        : () async {
            onStarted();
            try {
              final idToken = await auth.requestGoogleIdToken();
              await auth.signInWithGoogleIdToken(
                idToken,
                accountIntent: accountIntent,
              );
              onCompleted();
            } catch (error) {
              onFailed(error);
            }
          },
    icon: const Icon(Icons.login_rounded),
    label: const Text('Continue with Google'),
  ),
);
