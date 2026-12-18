import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/theme/app_typography.dart';
import '../data/models/subject_offering.dart';
import '../data/repositories/resource_repository.dart';
import '../features/ai/ai_assistant_page.dart';
import '../features/contributions/contribution_page.dart';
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
import '../data/models/mock_role.dart';

GoRouter createRouter({
  PdfSource pdfSource = bundledPdf,
  MockAuth? auth,
}) => GoRouter(
  refreshListenable: auth,
  redirect: auth == null
      ? null
      : (context, state) {
          if (!auth.initialized) return null;
          if (auth.isExpired) {
            auth.signOut();
            final location = state.matchedLocation;
            if (location == '/login') return null;
            return '/login?from=${Uri.encodeComponent(location)}';
          }

          final role = auth.role;
          final location = state.matchedLocation;
          final loginRoute = location == '/login';

          if (role == null) {
            if (location == '/admin' ||
                location == '/contributor' ||
                location == '/profile' ||
                location == '/contributions' ||
                location == '/saved') {
              return '/login?from=${Uri.encodeComponent(state.uri.toString())}';
            }
            return null;
          }

          if (loginRoute) {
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
                  location == '/saved') &&
              role != MockRole.user) {
            return role == MockRole.admin ? '/admin' : '/contributor';
          }
          return null;
        },
  routes: [
    GoRoute(
      path: '/login',
      builder: (context, state) => AuthLoginScreen(
        auth: auth ?? SavedSession.of(context).auth,
        destination: state.uri.queryParameters['from'],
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
                ? const _Placeholder(title: 'Subject offering unavailable')
                : _RememberOffering(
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
            final resource = const ResourceRepository().approvedById(
              state.pathParameters['resourceId']!,
            );
            if (resource == null) {
              return const _Placeholder(
                title: 'PDF resource unavailable',
                upcoming: false,
              );
            }
            final offering = const AcademicRepository().offeringById(
              resource.subjectOfferingId,
            )!;
            var source = pdfSource;
            if (resource.documentReference.startsWith('contribution:')) {
              final contributionId = resource.documentReference.substring(
                'contribution:'.length,
              );
              final bytes = SavedSession.maybeOf(context)?.contributions
                  .pdfBytesForContribution(contributionId);
              if (bytes == null) {
                return const _Placeholder(
                  title: 'The submitted PDF is unavailable on this device',
                  upcoming: false,
                );
              }
              source = (_) =>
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

class _ContributorWorkspace extends StatelessWidget {
  const _ContributorWorkspace();

  @override
  Widget build(BuildContext context) {
    final session = SavedSession.of(context);
    final auth = session.auth;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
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
            const SizedBox(height: 16),
            const Text(
              'Assigned institutes',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (auth.assignedInstitutes.isEmpty)
              const Text('No institutes are assigned to this account.')
            else
              for (final institute in auth.assignedInstitutes)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_outlined),
                    title: Text(institute),
                    subtitle: const Text('Academic data access'),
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
  const _RememberOffering({required this.offering, required this.child});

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
      SavedSession.maybeOf(context)?.academicContext.set(
        institution: offering.institution,
        branch: offering.branch,
        semester: offering.semester,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title, this.upcoming = true});

  final bool upcoming;

  final String title;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppTypography.display.copyWith(fontSize: 50)),
        const SizedBox(height: 12),
        if (upcoming) const Text('Coming in a future phase.'),
        TextButton(
          onPressed: () => context.go('/'),
          child: const Text('Back to discovery'),
        ),
      ],
    ),
  );
}
