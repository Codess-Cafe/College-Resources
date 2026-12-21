import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/subject_offering.dart';
import '../../../data/repositories/academic_repository.dart';
import '../../../data/repositories/subject_discovery.dart';

Future<String?> chooseUniversity(BuildContext context, String? current) {
  var filter = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final schools = const AcademicRepository().institutions
            .where((name) => matchesInstitution(name, filter))
            .toList();
        return _Picker(
          title: 'Where do you study?',
          subtitle: 'Find resources that match your university.',
          input: TextField(
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'University name or abbreviation',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            textInputAction: TextInputAction.search,
            onChanged: (value) => update(() => filter = value),
            onSubmitted: (_) {
              if (schools.isNotEmpty) Navigator.pop(context, schools.first);
            },
          ),
          children: [
            if (schools.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No matching university. Try another name.'),
              ),
            for (final name in schools)
              ListTile(
                selected: current == name,
                selectedColor: AppColors.accent,
                title: Text(name),
                subtitle: Text(institutionNames[name] ?? name),
                trailing: Icon(
                  current == name ? Icons.check : Icons.arrow_forward_rounded,
                  size: 18,
                ),
                onTap: () => Navigator.pop(context, name),
              ),
            if (current != null)
              TextButton.icon(
                onPressed: () => Navigator.pop(context, ''),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Clear remembered institution'),
              ),
          ],
        );
      },
    ),
  );
}

Future<SubjectOffering?> chooseOffering(
  BuildContext context,
  List<SubjectOffering> results,
) => showDialog<SubjectOffering>(
  context: context,
  builder: (context) => _Picker(
    title: 'Choose a subject',
    subtitle: results.first.institution,
    children: [
      for (final item in results)
        ListTile(
          autofocus: item == results.first,
          title: Text('${item.subject.code} · ${item.subject.title}'),
          subtitle: Text('${item.branch} · Semester ${item.semester}'),
          trailing: const Icon(Icons.arrow_forward_rounded, size: 18),
          onTap: () => Navigator.pop(context, item),
        ),
    ],
  ),
);

class _Picker extends StatelessWidget {
  const _Picker({
    required this.title,
    required this.subtitle,
    required this.children,
    this.input,
  });
  final String title, subtitle;
  final Widget? input;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: AppColors.surface,
    insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
    constraints: const BoxConstraints(maxWidth: 474),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: const BorderSide(color: AppColors.border),
    ),
    child: Focus(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final focus = FocusManager.instance.primaryFocus;
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          focus?.nextFocus();
        } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          focus?.previousFocus();
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.display.copyWith(
                      fontSize: 34,
                      color: AppColors.text,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: const TextStyle(color: AppColors.muted)),
            if (input != null) ...[const SizedBox(height: 18), input!],
            const SizedBox(height: 10),
            ListTileTheme(
              data: ListTileThemeData(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                iconColor: AppColors.accent,
                textColor: AppColors.text,
                subtitleTextStyle: AppTypography.body.copyWith(
                  fontSize: 12,
                  color: AppColors.muted,
                ),
              ),
              child: Theme(
                data: Theme.of(context).copyWith(
                  hoverColor: const Color(0x14ff783e),
                  focusColor: const Color(0x25ff783e),
                ),
                child: Column(children: children),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
