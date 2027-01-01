import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/repositories/catalog_request_repository.dart';
import '../../features/saved/mock_auth.dart';
import '../../features/saved/saved_session.dart';

/// Asks the student which college, department or subject is missing.
/// Returns true when a request was sent.
///
/// The student types the names. [college], [department] and [semester] fill
/// the form in when the caller already knows them.
Future<bool> showCatalogRequestDialog(
  BuildContext context, {
  String? college,
  String? department,
  int? semester,
}) async {
  final session = SavedSession.maybeOf(context);
  if (session == null) return false;
  if (session.auth.userId == null) {
    final signedIn = await showMockLogin(context, session.auth);
    if (!signedIn || !context.mounted) return false;
  }
  final userId = session.auth.userId;
  if (userId == null) return false;
  final sent = await showDialog<bool>(
    context: context,
    builder: (_) => _CatalogRequestDialog(
      repository: session.catalogRequests,
      userId: userId,
      initialCollege: college,
      initialDepartment: department,
      initialSemester: semester,
    ),
  );
  return sent ?? false;
}

class _CatalogRequestDialog extends StatefulWidget {
  const _CatalogRequestDialog({
    required this.repository,
    required this.userId,
    this.initialCollege,
    this.initialDepartment,
    this.initialSemester,
  });

  final CatalogRequestRepository repository;
  final String userId;
  final String? initialCollege;
  final String? initialDepartment;
  final int? initialSemester;

  @override
  State<_CatalogRequestDialog> createState() => _CatalogRequestDialogState();
}

class _CatalogRequestDialogState extends State<_CatalogRequestDialog> {
  final _form = GlobalKey<FormState>();
  late final _college = TextEditingController(text: widget.initialCollege);
  late final _department = TextEditingController(
    text: widget.initialDepartment,
  );
  final _subject = TextEditingController();
  late int? _semester = widget.initialSemester;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _college.dispose();
    _department.dispose();
    _subject.dispose();
    super.dispose();
  }

  String? _required(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Required';
    if (text.length < 2) return 'Too short';
    return null;
  }

  Widget _text({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? Function(String?)? validator,
    int maxLength = 100,
    bool autofocus = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_sending,
    autofocus: autofocus,
    maxLength: maxLength,
    textCapitalization: TextCapitalization.words,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
    validator: validator,
  );

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.repository.submit(
        widget.userId,
        college: _college.text,
        department: _department.text,
        semester: _semester!,
        subject: _subject.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException catch (error) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = error.message;
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Could not send the request. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: AlertDialog(
      title: const Text('Request your college'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Tell us what is missing. We add it after a quick review.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 20),
                _text(
                  controller: _college,
                  label: 'College name',
                  hint: 'Full name, e.g. IIT Bombay',
                  validator: _required,
                  autofocus: widget.initialCollege == null,
                ),
                const SizedBox(height: 16),
                _text(
                  controller: _department,
                  label: 'Department / branch',
                  hint: 'e.g. Computer Science',
                  validator: _required,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: _semester,
                  isExpanded: true,
                  dropdownColor: AppColors.elevated,
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  decoration: const InputDecoration(
                    labelText: 'Semester',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  hint: const Text('Select semester'),
                  items: [
                    for (var number = 1; number <= 8; number++)
                      DropdownMenuItem(
                        value: number,
                        child: Text('Semester $number'),
                      ),
                  ],
                  onChanged: _sending
                      ? null
                      : (value) => setState(() => _semester = value),
                  validator: (value) => value == null ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                _text(
                  controller: _subject,
                  label: 'Subject (optional)',
                  hint: 'Leave empty to request only the college',
                  maxLength: 120,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    return text.isNotEmpty && text.length < 2
                        ? 'Too short'
                        : null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xffff8a80)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? 'Sending…' : 'Send request'),
        ),
      ],
    ),
  );
}
