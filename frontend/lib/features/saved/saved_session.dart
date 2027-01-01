import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/saved_resource_repository.dart';
import '../../data/repositories/ai_repository.dart';
import '../../data/repositories/catalog_request_repository.dart';
import '../../data/repositories/institution_request_repository.dart';
import '../../data/repositories/contribution_repository.dart';
import '../../data/repositories/profile_repository.dart';
import '../../data/repositories/admin_repository.dart';
import '../../data/repositories/institution_repository.dart';
import '../../data/repositories/resource_repository.dart';
import '../../data/models/mock_role.dart';

import 'academic_context.dart';
import 'mock_auth.dart';

class SavedSession extends StatefulWidget {
  const SavedSession({super.key, required this.child, this.auth});

  final Widget child;
  final MockAuth? auth;

  static SavedSessionState of(BuildContext context) => maybeOf(context)!;

  static SavedSessionState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SavedScope>()?.session;

  @override
  State<SavedSession> createState() => SavedSessionState();
}

class SavedSessionState extends State<SavedSession> {
  late final _preferences = SharedPreferences.getInstance();
  late final auth = widget.auth ?? MockAuth(_preferences);
  late final academicContext = AcademicContext(_preferences);
  late final ContributionRepository contributions = auth.hasStudentApi
      ? BackendContributionRepository(auth)
      : MockContributionRepository(
          _preferences,
          () => auth.userId,
          canModerate: () => auth.role?.canModerate ?? false,
        );
  late final InstitutionRequestRepository institutionRequests =
      InstitutionRequestRepository(auth);
  late final CatalogRequestRepository catalogRequests =
      auth.hasInstitutionRequestApi
      ? BackendCatalogRequestRepository(institutionRequests)
      : MockCatalogRequestRepository(_preferences);
  late final ProfileRepository profiles = MockProfileRepository(
    _preferences,
    () => auth.userId,
    contributions,
    identity: () => auth.identity,
  );
  late final ai = MockAIRepository(() => auth.userId);
  late final SavedResourceRepository repository = MockSavedResourceRepository(
    _preferences,
  );
  late final MockAdminRepository admin = MockAdminRepository(
    preferences: _preferences,
    contributions: contributions,
    canModerate: () => auth.role?.canModerate ?? false,
    canAdminister: () => auth.role?.canAdminister ?? false,
  );
  late final InstitutionRepository institutions = InstitutionRepository(auth);
  Set<String> savedIds = {};
  bool loading = true;
  bool unavailable = false;

  @override
  void initState() {
    super.initState();
    auth.addListener(_refresh);
    repository.addListener(_refresh);
    _restore();
  }

  Future<void> _restore() async {
    try {
      _savedOwner = auth.userId;
      await academicContext.restore(user: _savedOwner);
      if (!mounted) return;
      await const ResourceRepository().restore(_preferences);
      await auth.restore();
    } catch (_) {
      if (mounted) setState(() => unavailable = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String? _savedOwner;
  Future<void> _refresh() async {
    final user = auth.userId;
    if (user != _savedOwner && mounted) {
      _savedOwner = user;
      academicContext.restore(user: user);
      setState(() => savedIds = {});
    }
    try {
      final ids = user == null ? <String>{} : await repository.read(user);
      if (mounted && auth.userId == user) setState(() => savedIds = ids);
    } catch (_) {
      if (mounted) setState(() => unavailable = true);
    }
  }

  @override
  void dispose() {
    ai.dispose();
    academicContext.dispose();
    catalogRequests.dispose();
    auth.dispose();
    repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SavedScope(session: this, child: widget.child);
}

class _SavedScope extends InheritedWidget {
  const _SavedScope({required this.session, required super.child});

  final SavedSessionState session;

  @override
  bool updateShouldNotify(_SavedScope oldWidget) => true;
}
