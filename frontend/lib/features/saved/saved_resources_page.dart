import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/repositories/academic_repository.dart';
import '../../data/repositories/resource_repository.dart';
import '../../shared/widgets/resources/resource_grid.dart';
import '../../shared/widgets/study_states.dart';
import '../reader/reader_path.dart';
import 'mock_auth.dart';
import 'saved_session.dart';

class SavedResourcesPage extends StatelessWidget {
  const SavedResourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SavedSession.of(context);
    const repository = ResourceRepository();
    final resources = session.savedIds
        .map(repository.approvedById)
        .nonNulls
        .toList();
    if (!session.loading &&
        !session.unavailable &&
        session.auth.userId != null &&
        resources.isEmpty) {
      return StudyEmptyState(
        eyebrow: 'YOUR COLLECTION',
        heading: 'No saved resources',
        emphasis: 'yet.',
        description: "Liked a resource? Star it and it'll show up here.",
        actionLabel: 'Browse subjects',
        onAction: () => context.go('/'),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                const TextSpan(
                  text: 'Your saved ',
                  children: [
                    TextSpan(
                      text: 'resources',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
                style: AppTypography.display.copyWith(fontSize: 52),
              ),
              const SizedBox(height: 26),
              if (session.loading)
                const StudyLoading(
                  compact: true,
                  message: 'Loading your saved resources.',
                )
              else if (session.unavailable)
                const StudyErrorState(
                  inline: true,
                  eyebrow: 'SAVED RESOURCES',
                  heading: 'Saved resources',
                  emphasis: 'unavailable.',
                  description:
                      "We couldn't access your saved PDFs on this device.",
                )
              else if (session.auth.userId == null)
                _SavedMessage(
                  title: 'Sign in to see your saved PDFs',
                  detail: 'Your demo account keeps your favourites together on this device.',
                  action: FilledButton(
                    onPressed: () => showMockLogin(context, session.auth),
                    child: const Text('Sign in or sign up'),
                  ),
                )
              else
                ResourceGrid(
                  resources: resources,
                  showStars: true,
                  details: (resource) {
                    final offering = const AcademicRepository().offeringById(
                      resource.subjectOfferingId,
                    )!;
                    return '${offering.subject.title} · ${offering.institution} · Semester ${offering.semester}';
                  },
                  onOpen: (resource) => context.go(readerPath(resource.id)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SavedMessage extends StatelessWidget {
  const _SavedMessage({
    required this.title,
    required this.detail,
    required this.action,
  });
  final String title;
  final String detail;
  final Widget action;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.star_outline_rounded,
            color: AppColors.accent,
            size: 30,
          ),
          const SizedBox(height: 12),
          Text(title, style: AppTypography.display.copyWith(fontSize: 32)),
          const SizedBox(height: 8),
          Text(detail, style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 18),
          action,
        ],
      ),
    ),
  );
}
