import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/subject_offering.dart';
import '../../../data/repositories/academic_repository.dart';
import '../../../data/repositories/subject_discovery.dart';
import '../../../shared/widgets/study_states.dart';
import '../../saved/academic_context.dart';
import '../../saved/saved_session.dart';
import 'college_search_form.dart';
import 'discovery_dialogs.dart';

class DiscoveryPanel extends StatelessWidget {
  const DiscoveryPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SavedSession.of(context);
    final saved = session.academicContext;
    return ListenableBuilder(
      listenable: saved,
      builder: (_, _) => !saved.restored
          ? const StudyLoading(compact: true)
          : _Discovery(saved, key: ValueKey(session.auth.userId)),
    );
  }
}

class _Discovery extends StatefulWidget {
  const _Discovery(this.saved, {super.key});
  final AcademicContext saved;
  @override
  State<_Discovery> createState() => _DiscoveryState();
}

class _DiscoveryState extends State<_Discovery> {
  final query = TextEditingController();
  bool browsing = false, noMatches = false;
  AcademicContext get saved => widget.saved;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<bool> _choose() async {
    final school = await chooseUniversity(context, saved.institution);
    if (!mounted || school == null) return false;
    setState(() => noMatches = false);
    if (school.isEmpty) {
      await saved.clear();
      return false;
    }
    if (school != saved.institution) await saved.set(institution: school);
    return true;
  }

  Future<void> _search() async {
    final term = query.text.trim();
    if (term.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (saved.institution == null && !await _choose()) return;
    if (!mounted) return;
    final matches = findSubjects(
      const AcademicRepository(),
      term,
      saved.institution,
    );
    setState(() => noMatches = matches.isEmpty);
    if (matches.isEmpty) return;
    final item = matches.length == 1
        ? matches.single
        : await chooseOffering(context, matches);
    if (mounted && item != null) {
      context.push('/subjects/${item.id}', extra: 'subject-search');
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final compact = box.maxWidth < 440;
      final recent = saved.recent;
      final institution = saved.institution;
      return Material(
        color: const Color(0xee171717),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.border),
        ),
        child: Padding(
          padding: EdgeInsets.all(compact ? 18 : 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text.rich(
                  const TextSpan(
                    text: 'What are we ',
                    children: [
                      TextSpan(
                        text: 'studying?',
                        style: TextStyle(
                          color: AppColors.accent,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                  style: AppTypography.display.copyWith(
                    fontSize: compact ? 34 : 42,
                    color: AppColors.text,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Find notes, PYQs and more for your subject.',
                style: TextStyle(color: AppColors.muted, fontSize: 14),
              ),
              const SizedBox(height: 22),
              if (browsing) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => browsing = false),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Search by subject'),
                  ),
                ),
                const SizedBox(height: 10),
                const CollegeSearchForm(),
              ] else ...[
                TextField(
                  controller: query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  onChanged: (_) {
                    if (noMatches) setState(() => noMatches = false);
                  },
                  style: AppTypography.body.copyWith(
                    fontSize: compact ? 14 : 17,
                    color: AppColors.text,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search DAA, OS, DBMS...',
                    hintStyle: TextStyle(
                      color: AppColors.muted,
                      fontSize: compact ? 13 : 16,
                    ),
                    filled: true,
                    fillColor: const Color(0xff101010),
                    contentPadding: const EdgeInsets.symmetric(vertical: 19),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.muted,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xff404040)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppColors.accent),
                    ),
                    suffixIcon: Padding(
                      padding: const EdgeInsets.all(7),
                      child: IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: AppColors.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        tooltip: 'Search subjects',
                        onPressed: _search,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 21),
                      ),
                    ),
                  ),
                ),
                if (institution != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 9,
                    children: [
                      const Text(
                        'Searching in',
                        style: TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          foregroundColor: AppColors.text,
                          backgroundColor: AppColors.elevated,
                          side: const BorderSide(color: AppColors.border),
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _choose,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.school_outlined,
                              size: 16,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 7),
                            Flexible(child: Text(institution)),
                            const SizedBox(width: 5),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                if (noMatches)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'No matching subjects. Try another name or change institution.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ),
                if (recent.isNotEmpty) ...[
                  const Divider(color: AppColors.border, height: 30),
                  const Text(
                    'Recently searched',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (compact ||
                      MediaQuery.textScalerOf(context).scale(14) > 18)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [for (final item in recent) _Recent(item)],
                    )
                  else
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          for (final item in recent)
                            Expanded(child: _Recent(item)),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => setState(() {
                      browsing = true;
                      noMatches = false;
                    }),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_month_outlined, size: 17),
                        SizedBox(width: 8),
                        Flexible(child: Text('Browse by semester')),
                        SizedBox(width: 7),
                        Icon(Icons.arrow_forward_rounded, size: 16),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _Recent extends StatelessWidget {
  const _Recent(this.item);
  final SubjectOffering item;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.all(14),
      backgroundColor: const Color(0xff1e1e1e),
      side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    onPressed: () => context.push('/subjects/${item.id}'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                item.subject.code,
                style: const TextStyle(
                  color: AppColors.accent,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(
              Icons.north_east_rounded,
              color: AppColors.muted,
              size: 16,
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          item.subject.title,
          style: const TextStyle(
            color: Color(0xffc3bfba),
            fontSize: 13,
            height: 1.35,
          ),
        ),
      ],
    ),
  );
}
