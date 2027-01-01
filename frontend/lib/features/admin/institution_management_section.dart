import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/institution.dart';
import '../../data/repositories/institution_repository.dart';

class InstitutionManagementSection extends StatefulWidget {
  const InstitutionManagementSection({super.key, required this.repository});

  final InstitutionRepository repository;

  @override
  State<InstitutionManagementSection> createState() =>
      _InstitutionManagementSectionState();
}

class _InstitutionManagementSectionState
    extends State<InstitutionManagementSection> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;
  String _search = '';
  int _page = 1;
  late Future<InstitutionPage> _institutions;

  @override
  void initState() {
    super.initState();
    _institutions = _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<InstitutionPage> _load() =>
      widget.repository.list(search: _search, page: _page);

  void _reload({int? page}) {
    setState(() {
      if (page != null) _page = page;
      _institutions = _load();
    });
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _search = value.trim();
        _page = 1;
        _institutions = _load();
      });
    });
  }

  Future<void> _create() async {
    final fields = await showInstitutionFormDialog(context);
    if (fields == null || !mounted) return;
    try {
      await widget.repository.create(
        name: fields.name,
        shortName: fields.shortName,
        slug: fields.slug,
        websiteUrl: fields.websiteUrl,
      );
      if (!mounted) return;
      _reload(page: 1);
      _showMessage('Institute created.');
    } catch (error) {
      if (mounted) _showMessage('Could not create institute: $error');
    }
  }

  Future<void> _edit(Institution institution) async {
    final fields = await showInstitutionFormDialog(
      context,
      institution: institution,
    );
    if (fields == null || !mounted) return;
    try {
      await widget.repository.update(
        institution.id,
        name: fields.name,
        shortName: fields.shortName,
        slug: fields.slug,
        websiteUrl: fields.websiteUrl,
      );
      if (!mounted) return;
      _reload();
      _showMessage('Institute updated.');
    } catch (error) {
      if (mounted) _showMessage('Could not update institute: $error');
    }
  }

  Future<void> _toggleActive(Institution institution) async {
    final action = institution.isActive ? 'Deactivate' : 'Reactivate';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action ${institution.shortName}?'),
        content: Text(
          institution.isActive
              ? 'The institute will be hidden from public catalogue browsing. Existing academic records will be preserved.'
              : 'The institute will become available in public catalogue browsing again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.setActive(institution.id, !institution.isActive);
      if (!mounted) return;
      _reload();
      _showMessage(
        institution.isActive
            ? 'Institute deactivated.'
            : 'Institute reactivated.',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not update institute status: $error');
    }
  }

  Future<void> _showDetails(Institution institution) => showDialog<void>(
    context: context,
    builder: (context) => _InstitutionDetailsDialog(
      repository: widget.repository,
      institutionId: institution.id,
    ),
  );

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 12,
          spacing: 16,
          children: [
            SizedBox(
              width: 360,
              child: TextField(
                controller: _searchController,
                onChanged: _searchChanged,
                decoration: const InputDecoration(
                  labelText: 'Search institutes',
                  hintText: 'Name, short name or identifier',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('Add institute'),
            ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<InstitutionPage>(
          future: _institutions,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 8),
                    Text('Could not load institutes: ${snapshot.error}'),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => _reload(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final result = snapshot.data!;
            if (result.items.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.account_balance_outlined, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      _search.isEmpty
                          ? 'No institutes yet.'
                          : 'No institutes match your search.',
                    ),
                    if (_search.isEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add),
                        label: const Text('Add the first institute'),
                      ),
                    ],
                  ],
                ),
              );
            }
            final pageCount = (result.total / result.pageSize).ceil();
            return Column(
              children: [
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    itemCount: result.items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final institution = result.items[index];
                      return Card(
                        child: ListTile(
                          onTap: () => _showDetails(institution),
                          leading: const CircleAvatar(
                            child: Icon(Icons.account_balance_outlined),
                          ),
                          title: Text(institution.name),
                          subtitle: Text(
                            '${institution.shortName} · ${institution.slug} · ${institution.websiteUrl}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Chip(
                                label: Text(
                                  institution.isActive ? 'Active' : 'Inactive',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Institute actions',
                                onSelected: (action) {
                                  switch (action) {
                                    case 'edit':
                                      _edit(institution);
                                    case 'status':
                                      _toggleActive(institution);
                                  }
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit details'),
                                  ),
                                  PopupMenuItem(
                                    value: 'status',
                                    child: Text(
                                      institution.isActive
                                          ? 'Deactivate'
                                          : 'Reactivate',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('${result.total} institutes'),
                      const SizedBox(width: 16),
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: result.page > 1
                            ? () => _reload(page: result.page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('${result.page} / $pageCount'),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: result.page < pageCount
                            ? () => _reload(page: result.page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

Future<InstitutionFormFields?> showInstitutionFormDialog(
  BuildContext context, {
  Institution? institution,
  String? initialName,
}) => showDialog<InstitutionFormFields>(
  context: context,
  builder: (_) => _InstitutionFormDialog(
    institution: institution,
    initialName: initialName,
  ),
);

class InstitutionFormFields {
  const InstitutionFormFields({
    required this.name,
    required this.shortName,
    required this.slug,
    required this.websiteUrl,
  });

  final String name;
  final String shortName;
  final String slug;
  final String websiteUrl;
}

class _InstitutionFormDialog extends StatefulWidget {
  const _InstitutionFormDialog({this.institution, this.initialName});

  final Institution? institution;
  final String? initialName;

  @override
  State<_InstitutionFormDialog> createState() => _InstitutionFormDialogState();
}

class _InstitutionFormDialogState extends State<_InstitutionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.institution?.name ?? widget.initialName,
  );
  late final _shortName = TextEditingController(
    text: widget.institution?.shortName,
  );
  late final _slug = TextEditingController(text: widget.institution?.slug);
  late final _website = TextEditingController(
    text: widget.institution?.websiteUrl,
  );

  @override
  void dispose() {
    _name.dispose();
    _shortName.dispose();
    _slug.dispose();
    _website.dispose();
    super.dispose();
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? '$label is required.' : null;

  String? _validateSlug(String? value) {
    final required = _required(value, 'Identifier');
    if (required != null) return required;
    return RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(value!.trim())
        ? null
        : 'Use lowercase letters, numbers and single hyphens.';
  }

  String? _validateWebsite(String? value) {
    final required = _required(value, 'Website');
    if (required != null) return required;
    final uri = Uri.tryParse(value!.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme)) {
      return 'Enter a valid HTTP or HTTPS URL.';
    }
    return null;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      InstitutionFormFields(
        name: _name.text.trim(),
        shortName: _shortName.text.trim(),
        slug: _slug.text.trim(),
        websiteUrl: _website.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.institution == null ? 'Add institute' : 'Edit institute',
    ),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Institute name'),
                validator: (value) => _required(value, 'Institute name'),
              ),
              TextFormField(
                controller: _shortName,
                decoration: const InputDecoration(labelText: 'Short name'),
                validator: (value) => _required(value, 'Short name'),
              ),
              TextFormField(
                controller: _slug,
                decoration: const InputDecoration(
                  labelText: 'Identifier',
                  hintText: 'delhi-technological-university',
                ),
                validator: _validateSlug,
              ),
              TextFormField(
                controller: _website,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Website URL'),
                validator: _validateWebsite,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.institution == null ? 'Create' : 'Save changes'),
      ),
    ],
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
}

class _InstitutionDetailsDialog extends StatelessWidget {
  const _InstitutionDetailsDialog({
    required this.repository,
    required this.institutionId,
  });

  final InstitutionRepository repository;
  final String institutionId;

  @override
  Widget build(BuildContext context) => FutureBuilder<Institution>(
    future: repository.get(institutionId),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AlertDialog(
          title: const Text('Institute details'),
          content: Text('Could not load institute details: ${snapshot.error}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      }
      if (!snapshot.hasData) {
        return const AlertDialog(
          title: Text('Institute details'),
          content: SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      final institution = snapshot.data!;
      return AlertDialog(
        title: Text(institution.name),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow(label: 'Short name', value: institution.shortName),
              _DetailRow(label: 'Identifier', value: institution.slug),
              _DetailRow(label: 'Website', value: institution.websiteUrl),
              _DetailRow(
                label: 'Status',
                value: institution.isActive ? 'Active' : 'Inactive',
              ),
              _DetailRow(
                label: 'Created',
                value: institution.createdAt
                    .toLocal()
                    .toString()
                    .split('.')
                    .first,
              ),
              _DetailRow(
                label: 'Last updated',
                value: institution.updatedAt
                    .toLocal()
                    .toString()
                    .split('.')
                    .first,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
