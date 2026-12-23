import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/models/institution_access.dart';
import '../../data/repositories/institution_access_repository.dart';

class ContributorManagementSection extends StatefulWidget {
  const ContributorManagementSection({super.key, required this.repository});

  final InstitutionAccessRepository repository;

  @override
  State<ContributorManagementSection> createState() =>
      _ContributorManagementSectionState();
}

class _ContributorManagementSectionState
    extends State<ContributorManagementSection> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;
  String _search = '';
  String _requestStatus = 'pending';
  bool _showRequests = true;
  int _requestPage = 1;
  int _contributorPage = 1;
  late Future<InstitutionAccessPage<InstitutionAccessRequest>> _requests =
      _loadRequests();
  late Future<InstitutionAccessPage<ContributorSummary>> _contributors =
      _loadContributors();

  Future<InstitutionAccessPage<InstitutionAccessRequest>> _loadRequests() =>
      widget.repository.listRequests(
        status: _requestStatus,
        search: _search,
        page: _requestPage,
      );

  Future<InstitutionAccessPage<ContributorSummary>> _loadContributors() =>
      widget.repository.listContributors(
        search: _search,
        page: _contributorPage,
      );

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _grant() async {
    try {
      final items = await widget.repository.auth.requestAdminApi(
        'GET',
        '/institutions',
      ) as List;
      if (!mounted) return;
      String email = '';
      String? institution;
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Assign a Google account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Verified Google email',
                ),
                onChanged: (value) => email = value.trim(),
              ),
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Institution'),
                items: [
                  for (final item in items)
                    DropdownMenuItem(
                      value: item['id'] as String,
                      child: Text(item['name'] as String),
                    ),
                ],
                onChanged: (value) => institution = value,
              ),
              const Text(
                'New accounts receive access on first Google sign-in. Repeat for additional institutions.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Cancel pending invite'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'grant'),
              child: const Text('Assign'),
            ),
          ],
        ),
      );
      if (action == null) return;
      await widget.repository.auth.requestAdminApi(
        'POST',
        '/admin/contributors/grants',
        body: {
          'email': email,
          'institutionId': institution,
          'cancel': action == 'cancel',
        },
      );
      if (mounted) {
        _reload();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'grant'
                  ? 'Assignment saved.'
                  : 'Pending invitation removed if present.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update access. $error')),
        );
      }
    }
  }

  void _reload() {
    setState(() {
      _requests = _loadRequests();
      _contributors = _loadContributors();
    });
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _search = value.trim();
        _requestPage = 1;
        _contributorPage = 1;
        _requests = _loadRequests();
        _contributors = _loadContributors();
      });
    });
  }

  Future<void> _decide(
    InstitutionAccessRequest request,
    String decision,
  ) async {
    final notes = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${_titleCase(decision)} access request?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${request.contributorName} · ${request.institution.name}'),
            const SizedBox(height: 12),
            TextField(
              controller: notes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Review notes (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_titleCase(decision)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      notes.dispose();
      return;
    }
    try {
      await widget.repository.decideRequest(
        request.id,
        decision: decision,
        reviewNotes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      );
      if (!mounted) return;
      _reload();
      _showMessage(
        decision == 'approved'
            ? 'Request approved and institute access granted.'
            : 'Request rejected.',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not review request: $error');
    } finally {
      notes.dispose();
    }
  }

  Future<void> _showContributor(ContributorSummary contributor) async {
    try {
      final details = await widget.repository.getContributor(contributor.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => _ContributorDetailsDialog(
          contributor: details,
          onRevoke: (assignment) => _revoke(details, assignment),
        ),
      );
      if (mounted) _reload();
    } catch (error) {
      if (mounted) _showMessage('Could not load contributor: $error');
    }
  }

  Future<void> _revoke(
    ContributorSummary contributor,
    ContributorInstitutionAssignment assignment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke institute access?'),
        content: Text(
          'Remove ${contributor.displayName}’s access to ${assignment.institution.name}? '
          'The assignment history will be retained.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke access'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.revokeAssignment(assignment.id);
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _reload();
      _showMessage('Institute access revoked.');
    } catch (error) {
      if (mounted) _showMessage('Could not revoke access: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _grant,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Assign by email'),
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Access requests')),
                ButtonSegment(value: false, label: Text('Contributors')),
              ],
              selected: {_showRequests},
              onSelectionChanged: (value) =>
                  setState(() => _showRequests = value.first),
            ),
            if (_showRequests)
              DropdownButton<String>(
                value: _requestStatus,
                items: const [
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(value: 'approved', child: Text('Approved')),
                  DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _requestStatus = value;
                    _requestPage = 1;
                    _requests = _loadRequests();
                  });
                },
              ),
            SizedBox(
              width: 300,
              child: TextField(
                controller: _searchController,
                onChanged: _searchChanged,
                decoration: InputDecoration(
                  labelText: _showRequests
                      ? 'Search requests'
                      : 'Search contributors',
                  hintText: 'Name or email',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _searchController.clear();
                      _searchChanged('');
                    },
                    icon: const Icon(Icons.clear),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(child: _showRequests ? _requestList() : _contributorList()),
    ],
  );

  Widget
  _requestList() => FutureBuilder<InstitutionAccessPage<InstitutionAccessRequest>>(
    future: _requests,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _error(snapshot.error, () {
          setState(() => _requests = _loadRequests());
        });
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final page = snapshot.data!;
      if (page.items.isEmpty) {
        return Center(
          child: Text('No $_requestStatus institute access requests.'),
        );
      }
      return Column(
        children: [
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: page.items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final request = page.items[index];
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.account_balance_outlined),
                    ),
                    title: Text(request.institution.name),
                    subtitle: Text(
                      '${request.contributorName} · ${request.contributorEmail}\n'
                      'Requested ${_date(request.requestedAt)}'
                      '${request.reviewNotes == null ? '' : '\n${request.reviewNotes}'}',
                    ),
                    isThreeLine: true,
                    trailing: request.status == 'pending'
                        ? Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                tooltip: 'Approve request',
                                onPressed: () => _decide(request, 'approved'),
                                icon: const Icon(Icons.check_circle_outline),
                              ),
                              IconButton(
                                tooltip: 'Reject request',
                                onPressed: () => _decide(request, 'rejected'),
                                icon: const Icon(Icons.cancel_outlined),
                              ),
                            ],
                          )
                        : Chip(label: Text(_titleCase(request.status))),
                  ),
                );
              },
            ),
          ),
          _pagination(
            total: page.total,
            page: page.page,
            pageSize: page.pageSize,
            onPage: (value) => setState(() {
              _requestPage = value;
              _requests = _loadRequests();
            }),
          ),
        ],
      );
    },
  );

  Widget
  _contributorList() => FutureBuilder<InstitutionAccessPage<ContributorSummary>>(
    future: _contributors,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _error(snapshot.error, () {
          setState(() => _contributors = _loadContributors());
        });
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final page = snapshot.data!;
      if (page.items.isEmpty) {
        return const Center(child: Text('No contributors match this search.'));
      }
      return Column(
        children: [
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: page.items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final contributor = page.items[index];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundImage: contributor.avatarUrl == null
                          ? null
                          : NetworkImage(contributor.avatarUrl!),
                      child: contributor.avatarUrl == null
                          ? const Icon(Icons.person_outline)
                          : null,
                    ),
                    title: Text(contributor.displayName),
                    subtitle: Text(
                      '${contributor.email} · ${contributor.assignments.length} active institute(s)',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _showContributor(contributor),
                  ),
                );
              },
            ),
          ),
          _pagination(
            total: page.total,
            page: page.page,
            pageSize: page.pageSize,
            onPage: (value) => setState(() {
              _contributorPage = value;
              _contributors = _loadContributors();
            }),
          ),
        ],
      );
    },
  );

  Widget _error(Object? error, VoidCallback retry) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Could not load contributor data: $error'),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );

  Widget _pagination({
    required int total,
    required int page,
    required int pageSize,
    required ValueChanged<int> onPage,
  }) {
    final pageCount = (total / pageSize).ceil();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text('$total records'),
          const SizedBox(width: 16),
          IconButton(
            tooltip: 'Previous page',
            onPressed: page > 1 ? () => onPage(page - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Text('$page / $pageCount'),
          IconButton(
            tooltip: 'Next page',
            onPressed: page < pageCount ? () => onPage(page + 1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  String _date(DateTime value) =>
      '${value.toLocal().year}-${value.toLocal().month.toString().padLeft(2, '0')}-${value.toLocal().day.toString().padLeft(2, '0')}';

  String _titleCase(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
}

class _ContributorDetailsDialog extends StatelessWidget {
  const _ContributorDetailsDialog({
    required this.contributor,
    required this.onRevoke,
  });

  final ContributorSummary contributor;
  final ValueChanged<ContributorInstitutionAssignment> onRevoke;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(contributor.displayName),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(contributor.email),
            const SizedBox(height: 16),
            const Text(
              'Active institute assignments',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (contributor.assignments.isEmpty)
              const Text('No active institute assignments.')
            else
              for (final assignment in contributor.assignments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(assignment.institution.name),
                  subtitle: Text('Granted ${assignment.assignedAt.toLocal()}'),
                  trailing: IconButton(
                    tooltip: 'Revoke institute access',
                    onPressed: () => onRevoke(assignment),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
