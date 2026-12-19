import 'package:flutter/material.dart';

import 'mock_auth.dart';
import 'contributor_google_button_stub.dart'
    if (dart.library.js_interop) 'contributor_google_button_web.dart'
    as platform;

class ContributorGoogleButton extends StatelessWidget {
  const ContributorGoogleButton({
    super.key,
    required this.auth,
    this.accountIntent = 'contributor',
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
  Widget build(BuildContext context) => platform.buildContributorGoogleButton(
    auth: auth,
    accountIntent: accountIntent,
    enabled: enabled,
    onStarted: onStarted,
    onCompleted: onCompleted,
    onFailed: onFailed,
  );
}
