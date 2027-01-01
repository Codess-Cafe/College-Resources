import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/institution.dart';
import '../../data/models/institution_request.dart';
import '../../data/repositories/institution_request_repository.dart';
import 'institution_management_section.dart';

class InstitutionRequestsSection extends StatefulWidget {
  const InstitutionRequestsSection({super.key, required this.repository});

  final InstitutionRequestRepository repository;

  @override
  State<InstitutionRequestsSection> createState() =>
      _InstitutionRequestsSectionState();
}

class _InstitutionRequestsSectionState
    extends State<InstitutionRequestsSection> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;
  String _search = '';
  String _status = 'all';
  int _page = 1;
  late Future<InstitutionRequestPage> _requests = _load();

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<InstitutionRequestPage> _load() =>
      widget.repository.list(status: _status, search: _search, page: _page);

  void _reload({int? page}) {
    setState(() {
      if (page != null) _page = page;
      _requests = _load();
    });
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _search = value.trim();
        _page = 1;
        _requests = _load();
      });
    });
  }

  Future<void> _openDetails(InstitutionRequest item) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _InstitutionRequestDetailDialog(
        repository: widget.repository,
        requestId: item.id,
      ),
    );
    if (updated == true && mounted) {
      _reload();
    }
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                controller: _searchController,
                onChanged: _searchChanged,
                decoration: const InputDecoration(
                  labelText: 'Search requests',
                  hintText: 'College, branch, student name or email',
                  prefixIcon: Icon(Icons.search_rounded),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                key: ValueKey(_status),
                initialValue: _status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'all',
                    child: Text('All statuses'),
                  ),
                  for (final s in InstitutionRequestStatus.values)
                    DropdownMenuItem(value: s.apiValue, child: Text(s.label)),
                ],
                onChanged: (next) {
                  if (next == null) return;
                  setState(() {
                    _status = next;
                    _page = 1;
                    _requests = _load();
                  });
                },
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<InstitutionRequestPage>(
          future: _requests,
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
                    Text('Could not load institution requests: ${snapshot.error}'),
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
            final page = snapshot.data!;
            if (page.items.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.playlist_add_outlined, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      _search.isEmpty && _status == 'all'
                          ? 'No institution requests yet.'
                          : 'No institution requests match these filters.',
                    ),
                  ],
                ),
              );
            }
            final pageCount = (page.total / page.pageSize).ceil().clamp(1, 999999);
            return Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 960) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columnSpacing: 20,
                              columns: const [
                                DataColumn(label: Text('College')),
                                DataColumn(label: Text('Branch')),
                                DataColumn(label: Text('Semester')),
                                DataColumn(label: Text('Subject')),
                                DataColumn(label: Text('Student Name')),
                                DataColumn(label: Text('Student Email')),
                                DataColumn(label: Text('Requested On')),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Actions')),
                              ],
                              rows: [
                                for (final item in page.items)
                                  DataRow(
                                    cells: [
                                      DataCell(Text(item.collegeName)),
                                      DataCell(Text(item.branchName)),
                                      DataCell(Text('Sem ${item.semester}')),
                                      DataCell(Text(item.subjectName ?? '—')),
                                      DataCell(Text(item.studentName)),
                                      DataCell(Text(item.studentEmail)),
                                      DataCell(Text(_formatDate(item.createdAt))),
                                      DataCell(_RequestStatusChip(item.status)),
                                      DataCell(
                                        TextButton(
                                          onPressed: () => _openDetails(item),
                                          child: const Text('Review'),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        itemCount: page.items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = page.items[index];
                          return Card(
                            child: ListTile(
                              onTap: () => _openDetails(item),
                              title: Text(item.collegeName),
                              subtitle: Text(
                                '${item.branchName} · Sem ${item.semester}'
                                '${item.subjectName != null ? ' · ${item.subjectName}' : ''}\n'
                                '${item.studentName} (${item.studentEmail}) · ${_formatDate(item.createdAt)}',
                              ),
                              isThreeLine: true,
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _RequestStatusChip(item.status),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('${page.total} requests'),
                      const SizedBox(width: 16),
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: page.page > 1
                            ? () => _reload(page: page.page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('${page.page} / $pageCount'),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: page.page < pageCount
                            ? () => _reload(page: page.page + 1)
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

class _RequestStatusChip extends StatelessWidget {
  const _RequestStatusChip(this.status);

  final InstitutionRequestStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      InstitutionRequestStatus.pending => AppColors.accent,
      InstitutionRequestStatus.inReview => const Color(0xff64b5f6),
      InstitutionRequestStatus.added => const Color(0xff81c784),
      InstitutionRequestStatus.rejected => const Color(0xffff8a80),
      InstitutionRequestStatus.duplicate => AppColors.muted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: .45)),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _InstitutionRequestDetailDialog extends StatefulWidget {
  const _InstitutionRequestDetailDialog({
    required this.repository,
    required this.requestId,
  });

  final InstitutionRequestRepository repository;
  final String requestId;

  @override
  State<_InstitutionRequestDetailDialog> createState() =>
      _InstitutionRequestDetailDialogState();
}

class _InstitutionRequestDetailDialogState
    extends State<_InstitutionRequestDetailDialog> {
  late final Future<InstitutionRequest> _detail =
      widget.repository.get(widget.requestId);
  final _notes = TextEditingController();
  final _duplicateId = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    _duplicateId.dispose();
    super.dispose();
  }

  Future<void> _submitReview({
    required InstitutionRequestStatus status,
    String? linkedInstitutionId,
    NewInstitutionFields? newInstitution,
    String? duplicateOfRequestId,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.review(
        widget.requestId,
        status: status,
        reviewNotes: _notes.text,
        linkedInstitutionId: linkedInstitutionId,
        newInstitution: newInstitution,
        duplicateOfRequestId: duplicateOfRequestId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Request marked as ${status.label}.')),
        );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _markAsAdded(InstitutionRequest item) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mark request as Added'),
        content: const Text(
          'Link this request to an existing active institution or create a new institution.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'existing'),
            child: const Text('Select existing institution'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'create'),
            child: const Text('Create new institution'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'existing') {
      await _selectExistingInstitution();
    } else if (choice == 'create') {
      await _createAndLinkInstitution(item.collegeName);
    }
  }

  Future<void> _selectExistingInstitution() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    List<Institution> active;
    try {
      final raw = await widget.repository.auth.requestAdminApi(
        'GET',
        '/institutions',
      );
      active = [
        for (final item in raw as List<dynamic>)
          Institution.fromJson(item as Map<String, dynamic>),
      ];
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not load active institutions: $error';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (active.isEmpty) {
      setState(() => _error = 'No active institutions exist yet. Create a new one instead.');
      return;
    }
    String? selectedId = active.first.id;
    final confirmedId = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final selected = active.firstWhere((item) => item.id == selectedId);
          return AlertDialog(
            title: const Text('Select existing institution'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Active institution',
                    ),
                    items: [
                      for (final institution in active)
                        DropdownMenuItem(
                          value: institution.id,
                          child: Text('${institution.name} (${institution.shortName})'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => selectedId = value);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Selected: ${selected.name} · ${selected.slug}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, selectedId),
                child: const Text('Confirm and mark Added'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmedId == null || !mounted) return;
    await _submitReview(
      status: InstitutionRequestStatus.added,
      linkedInstitutionId: confirmedId,
    );
  }

  Future<void> _createAndLinkInstitution(String suggestedName) async {
    final fields = await showInstitutionFormDialog(
      context,
      initialName: suggestedName,
    );
    if (fields == null || !mounted) return;
    await _submitReview(
      status: InstitutionRequestStatus.added,
      newInstitution: NewInstitutionFields(
        name: fields.name,
        shortName: fields.shortName,
        slug: fields.slug,
        websiteUrl: fields.websiteUrl,
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            letterSpacing: .6,
            fontWeight: FontWeight.w700,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        ...rows,
      ],
    ),
  );

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 125,
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<InstitutionRequest>(
    future: _detail,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AlertDialog(
          title: const Text('Institution request'),
          content: Text('Could not load request details: ${snapshot.error}'),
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
          title: Text('Institution request'),
          content: SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      final item = snapshot.data!;
      final canReview =
          item.status == InstitutionRequestStatus.pending ||
          item.status == InstitutionRequestStatus.inReview;

      return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Row(
            children: [
              Expanded(child: Text(item.collegeName)),
              _RequestStatusChip(item.status),
            ],
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _section('REQUEST INFORMATION', [
                    _row('College name', item.collegeName),
                    _row('Branch', item.branchName),
                    _row('Semester', 'Semester ${item.semester}'),
                    _row('Subject', item.subjectName ?? 'Not specified'),
                    _row(
                      'Requested on',
                      item.createdAt.toLocal().toString().split('.').first,
                    ),
                  ]),
                  _section('STUDENT INFORMATION', [
                    _row('Student name', item.studentName),
                    _row('Student email', item.studentEmail),
                  ]),
                  _section('REVIEW INFORMATION', [
                    _row('Status', item.status.label),
                    _row('Reviewer', item.reviewerName ?? 'Not reviewed yet'),
                    _row(
                      'Reviewed on',
                      item.reviewedAt?.toLocal().toString().split('.').first ??
                          '—',
                    ),
                    _row('Review notes', item.reviewNotes ?? '—'),
                    if (item.linkedInstitution != null)
                      _row(
                        'Linked institution',
                        '${item.linkedInstitution!.name} (${item.linkedInstitution!.slug})',
                      ),
                    if (item.duplicateOfRequestId != null)
                      _row('Duplicate of', item.duplicateOfRequestId!),
                  ]),
                  if (canReview) ...[
                    TextField(
                      controller: _notes,
                      enabled: !_saving,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Review notes / rejection reason (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _duplicateId,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Duplicate of request ID (optional)',
                        hintText: 'UUID of related request',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: Color(0xffff8a80)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('Close'),
            ),
            if (item.status == InstitutionRequestStatus.pending)
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => _submitReview(
                        status: InstitutionRequestStatus.inReview,
                      ),
                child: const Text('Mark In Review'),
              ),
            if (canReview) ...[
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => _submitReview(
                        status: InstitutionRequestStatus.duplicate,
                        duplicateOfRequestId: _duplicateId.text,
                      ),
                child: const Text('Mark Duplicate'),
              ),
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => _submitReview(
                        status: InstitutionRequestStatus.rejected,
                      ),
                child: const Text('Reject'),
              ),
              FilledButton(
                onPressed: _saving ? null : () => _markAsAdded(item),
                child: const Text('Mark as Added'),
              ),
            ],
          ],
        ),
      );
    },
  );
}
