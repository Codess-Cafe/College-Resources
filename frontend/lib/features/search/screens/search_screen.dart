import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/mock/academic_catalog.dart';
import '../../../data/models/subject_offering.dart';
import '../../../data/repositories/academic_repository.dart';
import '../../../shared/widgets/request_college_dialog.dart';
import '../../saved/saved_session.dart';

/// Path of the subject list for one college, branch and semester.
String browsePath(String institution, String branch, int semester) => Uri(
  path: '/search',
  queryParameters: {
    'institution': institution,
    'branch': branch,
    'semester': '$semester',
  },
).toString();

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, required this.filters});

  final Map<String, String> filters;

  @override
  Widget build(BuildContext context) {
    final query = filters['q']?.trim() ?? '';
    final institution = filters['institution'];
    final branch = filters['branch'];
    final semester = int.tryParse(filters['semester'] ?? '');
    final browsing =
        institutions[institution]?.contains(branch) == true &&
        semester != null &&
        semester >= 1 &&
        semester <= 8;
    const catalogue = AcademicRepository();
    final List<SubjectOffering> results = query.isNotEmpty
        ? catalogue.searchOfferings(query)
        : browsing
        ? catalogue.browseOfferings(institution!, branch!, semester)
        : const [];
    final browseMode = browsing && query.isEmpty;

    if (browseMode) {
      // Remember the selection so the home page and header search use it.
      final remember = SavedSession.maybeOf(context)?.academicContext;
      if (remember != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => remember.set(
            institution: institution!,
            branch: branch!,
            semester: semester,
          ),
        );
      }
    }

    final narrow = MediaQuery.sizeOf(context).width < 600;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: browseMode ? 1100 : 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: browseMode
                    ? Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () => context.go('/'),
                            child: const Text('Home'),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 15),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              'Sem $semester',
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ),
                        ],
                      )
                    : TextButton.icon(
                        onPressed: () => context.go('/'),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back to discovery'),
                      ),
              ),
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text(
                  browseMode ? '$branch · $institution' : 'Search results',
                  style: AppTypography.display.copyWith(
                    fontSize: browseMode ? (narrow ? 34 : 46) : 54,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (query.isNotEmpty) Text('Results for “$query”'),
              if (browseMode) ...[
                Text(
                  'Semester $semester · ${results.length} '
                  '${results.length == 1 ? 'subject' : 'subjects'}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Illustrative mock subjects. University curricula are unverified.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              if (results.isEmpty && browseMode) ...[
                Text('No subjects listed for semester $semester yet.'),
                if (SavedSession.maybeOf(context) != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => showCatalogRequestDialog(
                        context,
                        college: institution,
                        department: branch,
                        semester: semester,
                      ),
                      child: const Text('Request this subject'),
                    ),
                  ),
              ] else if (results.isEmpty)
                Text(
                  query.isEmpty
                      ? 'Choose a college on the homepage.'
                      : 'No subjects matched your search.',
                ),
              if (browseMode)
                _SubjectGrid(offerings: results)
              else
                for (final offering in results)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(offering.subject.title),
                    subtitle: Text(
                      '${offering.subject.code} · ${offering.institution} · '
                      '${offering.branch} · Semester ${offering.semester}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(
                      '/subjects/${offering.id}',
                      extra: 'subject-search',
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Subjects of one semester as cards that match the resource cards.
class _SubjectGrid extends StatelessWidget {
  const _SubjectGrid({required this.offerings});

  final List<SubjectOffering> offerings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 16.0;
      final width = constraints.maxWidth;
      final columns = width >= 900 ? 3 : (width >= 580 ? 2 : 1);
      final tileWidth = (width - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final offering in offerings)
            SizedBox(
              width: tileWidth,
              child: _SubjectCard(offering: offering),
            ),
        ],
      );
    },
  );
}

class _SubjectCard extends StatefulWidget {
  const _SubjectCard({required this.offering});

  final SubjectOffering offering;

  @override
  State<_SubjectCard> createState() => _SubjectCardState();
}

class _SubjectCardState extends State<_SubjectCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final offering = widget.offering;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final active = _hovered || _focused;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );
    return AnimatedSlide(
      duration: duration,
      curve: Curves.easeOut,
      offset: _hovered && !reduceMotion ? const Offset(0, -.015) : Offset.zero,
      child: AnimatedContainer(
        duration: duration,
        foregroundDecoration: ShapeDecoration(
          shape: shape.copyWith(
            side: BorderSide(
              color: active
                  ? AppColors.accent.withValues(alpha: _focused ? .9 : .45)
                  : AppColors.border,
              width: _focused ? 2 : 1,
            ),
          ),
        ),
        decoration: ShapeDecoration(
          shape: shape,
          shadows: [
            if (active)
              BoxShadow(
                color: AppColors.accent.withValues(alpha: .13),
                blurRadius: 16,
              ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xdf242424), Color(0xee151515)],
              ),
            ),
            child: Semantics(
              button: true,
              label:
                  '${offering.subject.title}, ${offering.subject.code}'
                  '${offering.hasLab ? ', has lab' : ''}',
              child: InkWell(
                customBorder: shape,
                onTap: () => context.push('/subjects/${offering.id}'),
                onHover: (value) => setState(() => _hovered = value),
                onFocusChange: (value) => setState(() => _focused = value),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                highlightColor: AppColors.accent.withValues(alpha: .09),
                splashFactory: NoSplash.splashFactory,
                mouseCursor: SystemMouseCursors.click,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 190),
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      Positioned(
                        left: 14,
                        bottom: -6,
                        child: IgnorePointer(
                          child: Text(
                            offering.subject.code.toUpperCase(),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 64,
                              fontWeight: FontWeight.w900,
                              height: 1,
                              color: AppColors.accent.withValues(
                                alpha: _hovered ? .14 : .09,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.menu_book_outlined,
                              color: AppColors.accent,
                              size: 27,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              offering.subject.title,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              children: [
                                _Pill(offering.subject.code),
                                if (offering.hasLab) const _Pill('Lab'),
                              ],
                            ),
                            const SizedBox(height: 44),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 16,
                        bottom: 16,
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: const BoxDecoration(
                            color: AppColors.elevated,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.arrow_outward_rounded,
                            size: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: AppColors.border),
    ),
    child: Text(
      text,
      style: const TextStyle(color: AppColors.muted, fontSize: 12),
    ),
  );
}
