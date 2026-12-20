import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/academic_resource.dart';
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
                _Collection(
                  key: ValueKey(session.auth.userId),
                  resources: resources,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Collection extends StatefulWidget {
  const _Collection({super.key, required this.resources});
  final List<AcademicResource> resources;

  @override
  State<_Collection> createState() => _CollectionState();
}

class _CollectionState extends State<_Collection> {
  String? subject;
  AcademicResourceType? type;

  @override
  void didUpdateWidget(_Collection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Drop only selections that disappeared from the full collection.
    if (!widget.resources.any((r) => r.subjectOfferingId == subject)) {
      subject = null;
    }
    if (!widget.resources.any((r) => r.type == type)) type = null;
  }

  @override
  Widget build(BuildContext context) {
    final subjects = <String?, String>{null: 'All subjects'};
    final types = <AcademicResourceType?, String>{null: 'All types'};
    for (final resource in widget.resources) {
      subjects.putIfAbsent(resource.subjectOfferingId, () {
        final offering = const AcademicRepository().offeringById(
          resource.subjectOfferingId,
        )!;
        return '${offering.institution} · ${offering.subject.title}';
      });
      types[resource.type] = switch (resource.type) {
        AcademicResourceType.notes => 'Notes',
        AcademicResourceType.pyq => 'Question paper',
        AcademicResourceType.lab => 'Lab',
      };
    }
    final matches = widget.resources
        .where(
          (r) =>
              (subject == null || r.subjectOfferingId == subject) &&
              (type == null || r.type == type),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wrap =
                constraints.maxWidth <
                300 * MediaQuery.textScalerOf(context).scale(13) / 13;
            final count = Text(
              '${matches.length} ${matches.length == 1 ? "resource" : "resources"}',
              style: AppTypography.body.copyWith(
                color: AppColors.muted,
                fontSize: 13,
              ),
            );
            // Cap the type menu against the space left after the count.
            final controls = LayoutBuilder(
              builder: (context, available) => Row(
                children: [
                  Flexible(
                    child: _Filter<String>(
                      options: subjects,
                      value: subject,
                      onChanged: (value) => setState(() => subject = value),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (available.maxWidth - 12) * .48,
                    ),
                    child: _Filter<AcademicResourceType>(
                      options: types,
                      value: type,
                      onChanged: (value) => setState(() => type = value),
                    ),
                  ),
                ],
              ),
            );
            if (wrap) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [controls, const SizedBox(height: 8), count],
              );
            }
            return Row(
              children: [
                Expanded(child: controls),
                const SizedBox(width: 12),
                count,
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        if (matches.isEmpty)
          _SavedMessage(
            title: 'No matching resources',
            detail: 'Try a different subject or resource type.',
            action: FilledButton(
              onPressed: () => setState(() {
                subject = null;
                type = null;
              }),
              child: const Text('Clear filters'),
            ),
          )
        else
          ResourceGrid(
            resources: matches,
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
    );
  }
}

class _Filter<T extends Object> extends StatelessWidget {
  const _Filter({
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final Map<T?, String> options;
  final T? value;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.body.copyWith(
      fontSize: 13,
      color: AppColors.text,
    );
    // Return the entry so selecting "All" is distinct from dismissing the menu.
    return PopupMenuButton<MapEntry<T?, String>>(
      tooltip: options[null],
      color: AppColors.elevated,
      position: PopupMenuPosition.under,
      borderRadius: const BorderRadius.all(Radius.circular(40)),
      onSelected: (entry) => onChanged(entry.key),
      itemBuilder: (_) => [
        for (final entry in options.entries)
          PopupMenuItem(
            value: entry,
            child: Text(
              entry.value,
              style: entry.key == value
                  ? style.copyWith(color: AppColors.accent)
                  : style,
            ),
          ),
      ],
      child: Ink(
        decoration: const ShapeDecoration(
          color: AppColors.surface,
          shape: StadiumBorder(side: BorderSide(color: AppColors.border)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                options[value]!,
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppColors.accent,
            ),
          ],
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
