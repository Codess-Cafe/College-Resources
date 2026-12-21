import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_breakpoints.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/mock/academic_catalog.dart';
import '../../../data/repositories/academic_repository.dart';
import '../../../shared/widgets/app_toast.dart';
import '../../../shared/widgets/request_college_dialog.dart';
import '../../../shared/widgets/subject_results_dropdown.dart';
import '../../saved/academic_context.dart';
import '../../saved/saved_session.dart';
import '../../search/screens/search_screen.dart';

class CollegeSearchForm extends StatefulWidget {
  const CollegeSearchForm({super.key, this.onInstitutionSelected});
  final ValueChanged<String>? onInstitutionSelected;

  @override
  State<CollegeSearchForm> createState() => _CollegeSearchFormState();
}

class _CollegeSearchFormState extends State<CollegeSearchForm> {
  final _form = GlobalKey<FormState>();
  final _results = OverlayPortalController();
  final _tapGroup = Object();
  String? _institution;
  String? _branch;
  int? _semester;
  AcademicContext? _context;
  bool _touched = false;
  bool _adopted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = SavedSession.maybeOf(context)?.academicContext;
    if (next != _context) {
      _context?.removeListener(_adopt);
      _context = next;
      _context?.addListener(_adopt);
    }
    if (!_adopted) _adopt();
  }

  @override
  void dispose() {
    _context?.removeListener(_adopt);
    super.dispose();
  }

  /// Starts from the college, branch and semester the student used last.
  void _adopt() {
    final saved = _context;
    if (_touched || saved == null || saved.institution == null) return;
    if (saved.institution == _institution &&
        saved.branch == _branch &&
        saved.semester == _semester) {
      _adopted = true;
      return;
    }
    void assign() {
      _institution = saved.institution;
      _branch = saved.branch;
      _semester = saved.semester;
    }

    if (_adopted && mounted) {
      setState(assign);
    } else {
      assign();
    }
    _adopted = true;
  }

  void _explore() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    _results.hide();
    context.push(browsePath(_institution!, _branch!, _semester!));
  }

  void _refreshResults() {
    _touched = true;
    if (_institution != null && _branch != null && _semester != null) {
      _context?.set(
        institution: _institution!,
        branch: _branch!,
        semester: _semester,
      );
      widget.onInstitutionSelected?.call(_institution!);
      _results.show();
    } else {
      _results.hide();
    }
  }

  Future<void> _requestMissing() async {
    final sent = await showCatalogRequestDialog(
      context,
      college: _institution,
      department: _branch,
      semester: _semester,
    );
    if (sent && mounted) {
      showAppToast(
        context,
        title: 'Request submitted',
        message: "We'll review your request and add it shortly.",
      );
    }
  }

  DropdownButtonFormField<T> _dropdown<T>({
    Key? key,
    required String label,
    required String hint,
    required Iterable<T> values,
    required T? value,
    required ValueChanged<T?> onChanged,
    bool enabled = true,
  }) => DropdownButtonFormField<T>(
    key: key,
    initialValue: value,
    isExpanded: true,
    dropdownColor: AppColors.elevated,
    icon: const Icon(Icons.expand_more_rounded, size: 18),
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
    hint: Text(hint, overflow: TextOverflow.ellipsis),
    style: Theme.of(context).textTheme.bodyMedium,
    items: [
      for (final option in values)
        DropdownMenuItem(
          value: option,
          child: Text(
            option.toString(),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
    ],
    onChanged: enabled ? onChanged : null,
    validator: (selection) => enabled && selection == null ? 'Required' : null,
  );

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < AppBreakpoints.compactForm;
        final branch = _dropdown<String>(
          key: ValueKey('branch-$_institution-$_branch'),
          label: 'Branch',
          hint: _institution == null
              ? 'Choose institution first'
              : 'Select branch',
          values: institutions[_institution] ?? const [],
          value: _branch,
          enabled: _institution != null,
          onChanged: (value) {
            setState(() => _branch = value);
            _refreshResults();
          },
        );
        final semester = _dropdown<int>(
          key: ValueKey('semester-$_semester'),
          label: 'Semester',
          hint: 'Select semester',
          values: List.generate(8, (index) => index + 1),
          value: _semester,
          onChanged: (value) {
            setState(() => _semester = value);
            _refreshResults();
          },
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dropdown<String>(
              key: ValueKey('institution-$_institution'),
              label: 'Institution',
              hint: 'Select institution',
              values: institutions.keys,
              value: _institution,
              onChanged: (value) {
                if (_institution == value) return;
                setState(() {
                  _institution = value;
                  _branch = null;
                });
                _refreshResults();
              },
            ),
            const SizedBox(height: 17),
            if (stacked) ...[
              branch,
              const SizedBox(height: 17),
              semester,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: branch),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: semester),
                ],
              ),
            if (SavedSession.maybeOf(context) != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _requestMissing,
                  child: const Text("Can't find yours? Request it here."),
                ),
              ),
            const SizedBox(height: 11),
            SubjectResultsDropdown(
              controller: _results,
              tapGroup: _tapGroup,
              results:
                  _institution == null || _branch == null || _semester == null
                  ? const []
                  : const AcademicRepository().browseOfferings(
                      _institution!,
                      _branch!,
                      _semester!,
                    ),
              emptyMessage: 'No subject offerings for this institution, branch and semester.',
              onDismiss: _results.hide,
              onSelect: (offering) {
                _results.hide();
                context.push('/subjects/${offering.id}');
              },
              child: OutlinedButton(
                onPressed: _explore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.text,
                  backgroundColor: AppColors.elevated,
                  minimumSize: const Size.fromHeight(48),
                  side: const BorderSide(color: AppColors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Row(
                  children: [
                    Expanded(child: Text('Explore subjects')),
                    SizedBox(width: 10),
                    Icon(Icons.arrow_forward_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
