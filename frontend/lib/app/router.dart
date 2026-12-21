import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/theme/app_typography.dart';
import '../shared/widgets/not_found_page.dart';
import '../shared/widgets/study_states.dart';
import '../data/models/subject_offering.dart';
import '../data/repositories/resource_repository.dart';
import '../features/ai/ai_assistant_page.dart';
import '../features/contributions/contribution_page.dart';
import '../features/contributions/institute_access_section.dart';
import '../features/profile/profile_page.dart';
import '../features/reader/pdf_document.dart';
import '../features/reader/reader_workspace.dart';
import '../features/saved/saved_resources_page.dart';
import '../features/home/screens/home_screen.dart';
import '../features/search/screens/search_screen.dart';
import '../features/subjects/screens/subject_workspace.dart';
import '../data/repositories/academic_repository.dart';
import '../shared/widgets/app_shell.dart';
import '../features/admin/admin_workspace.dart';
import '../features/saved/saved_session.dart';
import '../features/saved/mock_auth.dart';
import '../features/saved/login_dialog.dart';
import '../data/models/mock_role.dart';

GoRouter createRouter({PdfSource pdfSource = bundledPdf, MockAuth? auth}) {
  const protectedRoutes = {
    '/admin',
    '/contributor',
    '/profile',
    '/contributions',
    '/saved',
    '/ai-assistant',
  };
  var studentLogouts = auth?.studentLogouts;
  return GoRouter(
    refreshListenable: auth,
    redirect: auth == null
        ? null
        : (context, state) {
            final location = state.matchedLocation;
            // Consume explicit logout once. Later history visits still run the guards.
            if (studentLogouts != auth.studentLogouts) {
              studentLogouts = auth.studentLogouts;
              if (auth.role == null) return location == '/' ? null : '/';
            }
            if (!auth.initialized) {
              if (protectedRoutes.contains(location)) {
                return '/login?from=${Uri.encodeComponent(state.uri.toString())}';
              }
              return null;
            }
            if (auth.isExpired) {
              auth.signOut(expired: true);
              if (!protectedRoutes.contains(location)) return null;
              return '/login?from=${Uri.encodeComponent(state.uri.toString())}';
            }

            final role = auth.role;
            final loginRoute = location == '/login';

            if (role == null) {
              if (protectedRoutes.contains(location)) {
                return '/login?from=${Uri.encodeComponent(state.uri.toString())}';
              }
              return null;
            }

            if (loginRoute) {
              final destination = state.uri.queryParameters['from'];
              final destinationUri =
                  destination != null &&
                      destination.startsWith('/') &&
                      !destination.startsWith('//') &&
                      !destination.contains(r'\')
                  ? Uri.tryParse(destination)
                  : null;
              final destinationPath = destinationUri?.path;
              final canResumeDestination = switch (role) {
                MockRole.admin => destinationPath == '/admin',
                MockRole.contributor => destinationPath == '/contributor',
                MockRole.user =>
                  destinationPath != null &&
                      destinationPath != '/admin' &&
                      destinationPath != '/contributor' &&
                      destinationPath != '/login',
              };
              if (canResumeDestination && destinationUri != null) {
                return destinationUri.toString();
              }
              return switch (role) {
                MockRole.admin => '/admin',
                MockRole.contributor => '/contributor',
                MockRole.user => '/',
              };
            }

            if (location == '/admin' && role != MockRole.admin) {
              return role == MockRole.contributor ? '/contributor' : '/';
            }
            if (location == '/contributor' && role != MockRole.contributor) {
              return role == MockRole.admin ? '/admin' : '/';
            }
            if ((location == '/profile' ||
                    location == '/contributions' ||
                    location == '/saved' ||
                    location == '/ai-assistant') &&
                role != MockRole.user) {
              return role == MockRole.admin ? '/admin' : '/contributor';
            }
            return null;
          },
    errorBuilder: (_, _) => const NotFoundPage(),
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginLanding(
          auth: auth ?? SavedSession.of(context).auth,
          destination: state.uri.queryParameters['from'],
          child: const AppShell(path: '/', child: HomeScreen()),
        ),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminWorkspace(),
      ),
      GoRoute(
        path: '/contributor',
        builder: (context, state) => const _ContributorWorkspace(),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(
          path: state.uri.path,
          fullscreen:
              state.uri.path.startsWith('/reader/') &&
              state.uri.queryParameters['fullscreen'] == '1',
          child: child,
        ),
        routes: [
          GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
          GoRoute(
            path: '/search',
            builder: (context, state) =>
                SearchScreen(filters: state.uri.queryParameters),
          ),
          GoRoute(
            path: '/subjects/:offeringId',
            builder: (context, state) {
              final id = state.pathParameters['offeringId'];
              final offering = const AcademicRepository().offeringById(id);
              final tab =
                  ResourceTab.values
                      .where(
                        (tab) => tab.name == state.uri.queryParameters['tab'],
                      )
                      .firstOrNull ??
                  ResourceTab.syllabus;
              return offering == null
                  ? const NotFoundPage()
                  : _RememberOffering(
                      fromSearch: state.extra == 'subject-search',
                      offering: offering,
                      child: SubjectWorkspace(
                        key: ValueKey((id, tab)),
                        offering: offering,
                        initialTab: tab,
                      ),
                    );
            },
          ),
          GoRoute(
            path: '/saved',
            builder: (context, state) => const SavedResourcesPage(),
          ),
          GoRoute(
            path: '/contributions',
            builder: (_, _) => const ContributionPage(),
          ),
          GoRoute(path: '/profile', builder: (_, _) => const ProfilePage()),
          GoRoute(
            path: '/ai-assistant',
            builder: (_, _) => const AIAssistantPage(),
          ),
          GoRoute(
            path: '/reader/:resourceId',
            builder: (context, state) {
              // Restore local publications and visibility before resolving a direct link.
              final session = SavedSession.maybeOf(context);
              if (session?.loading == true) {
                return const StudyLoading(message: 'Looking for this PDF.');
              }
              final resource = const ResourceRepository().approvedById(
                state.pathParameters['resourceId']!,
              );
              if (resource == null) return const NotFoundPage();
              final offering = const AcademicRepository().offeringById(
                resource.subjectOfferingId,
              );
              if (offering == null) return const NotFoundPage();
              PdfSource? source = pdfSource;
              if (resource.documentReference.startsWith('contribution:')) {
                final contributionId = resource.documentReference.substring(
                  'contribution:'.length,
                );
                final bytes = session?.contributions.pdfBytesForContribution(
                  contributionId,
                );
                source = bytes == null
                    ? null
                    : (_) =>
                          PdfDocumentRefData(bytes, sourceName: resource.title);
              }
              return ReaderWorkspace(
                resource: resource,
                offering: offering,
                fullscreen: state.uri.queryParameters['fullscreen'] == '1',
                pdfSource: source,
              );
            },
          ),
        ],
      ),
    ],
  );
}

class _ContributorWorkspace extends StatelessWidget {
  const _ContributorWorkspace();

  @override
  Widget build(BuildContext context) {
    final session = SavedSession.of(context);
    final auth = session.auth;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Contributor dashboard',
                      style: AppTypography.display.copyWith(fontSize: 32),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await auth.signOut();
                      if (context.mounted) context.go('/');
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: ContributorInstituteAccessSection(auth: auth),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Remembers the college, branch and semester of the open subject, so the
/// header search and the home page can start from it.
class _RememberOffering extends StatefulWidget {
  const _RememberOffering({
    required this.offering,
    required this.child,
    required this.fromSearch,
  });
  final bool fromSearch;

  final SubjectOffering offering;
  final Widget child;

  @override
  State<_RememberOffering> createState() => _RememberOfferingState();
}

class _RememberOfferingState extends State<_RememberOffering> {
  @override
  void initState() {
    super.initState();
    _remember();
  }

  @override
  void didUpdateWidget(_RememberOffering oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offering.id != widget.offering.id) _remember();
  }

  void _remember() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final offering = widget.offering;
      final academic = SavedSession.maybeOf(context)?.academicContext;
      academic?.set(
        institution: offering.institution,
        branch: offering.branch,
        semester: offering.semester,
      );
      if (widget.fromSearch) academic?.recordSearch(offering);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
