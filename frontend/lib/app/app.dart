import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'router.dart';
import '../features/saved/saved_session.dart';
import '../core/theme/app_theme.dart';
import '../features/saved/mock_auth.dart';
import '../features/saved/backend_auth.dart';

import 'package:shared_preferences/shared_preferences.dart';

class StudyHubApp extends StatefulWidget {
  const StudyHubApp({super.key});

  @override
  State<StudyHubApp> createState() => _StudyHubAppState();
}

class _StudyHubAppState extends State<StudyHubApp> {
  late final _preferences = SharedPreferences.getInstance();
  late final _auth = MockAuth(
    _preferences,
    authentication: BackendAuthenticationAdapter(),
    developmentAuthentication: kDebugMode
        ? const DevelopmentOnlyAuthenticationAdapter()
        : null,
  );
  late final _router = createRouter(auth: _auth);

  @override
  void initState() {
    super.initState();
    _auth.restore();
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SavedSession(
    auth: _auth,
    child: MaterialApp.router(
      title: 'Codess Cafe | Study Hub',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      routerConfig: _router,
    ),
  );
}
