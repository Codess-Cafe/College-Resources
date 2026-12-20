import 'package:flutter/material.dart';

import '../../data/models/institution.dart';
import '../../data/models/institution_access.dart';
import '../../data/repositories/institution_access_repository.dart';
import '../saved/mock_auth.dart';

class ContributorInstituteAccessSection extends StatefulWidget {
  const ContributorInstituteAccessSection({super.key, required this.auth});

  final MockAuth auth;

  @override
  State<ContributorInstituteAccessSection> createState() =>
      _ContributorInstituteAccessSectionState();
}

class _ContributorInstituteAccessSectionState
    extends State<ContributorInstituteAccessSection> {
  late final _repository = InstitutionAccessRepository(widget.auth);
  late Future<_InstituteAccessData> _data = _load();

  Future<_InstituteAccessData> _load() async {
    final results = await Future.wait<Object>([
      _repository.listAvailableInstitutions(),
      _repository.listOwnRequests(),
      _repository.listOwnAssignments(),
    ]);
    return _InstituteAccessData(
      institutions: results[0] as List<Institution>,
      requests: results[1] as List<InstitutionAccessRequest>,
      assignments: results[2] as List<ContributorInstitutionAssignment>,
    );
  }

  void _reload() {
    setState(() {
      _data = _load();
    });
  }

  Future<void> _submit(Institution institution) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request institute access?'),
        content: Text(
          'Submit a request to manage academic data for ${institution.name}? '
          'An administrator must approve it before access is granted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit request'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _repository.submitRequest(institution.id);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Institute access request submitted.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not submit request: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_InstituteAccessData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Could not load institute access: ${snapshot.error}'),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _reload, child: const Text('Retry')),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data!;
      final activeAssignments = data.assignments
          .where((assignment) => assignment.status == 'active')
          .toList();
      final activeIds = activeAssignments
          .map((assignment) => assignment.institution.id)
          .toSet();
      final latestRequests = <String, InstitutionAccessRequest>{};
      for (final request in data.requests) {
        latestRequests.putIfAbsent(request.institution.id, () => request);
      }

      return ListView(
        padding: const EdgeInsets.only(top: 8),
        children: [
          const Text(
            'Approved institutes',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (activeAssignments.isEmpty)
            const Text('No institutes are assigned to this account yet.')
          else
            for (final assignment in activeAssignments)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(assignment.institution.name),
                  subtitle: const Text('Approved academic data access'),
                  trailing: const Chip(label: Text('Approved')),
                ),
              ),
          const SizedBox(height: 20),
          const Text(
            'Institute access requests',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (data.requests.isEmpty)
            const Text('You have not submitted any institute access requests.')
          else
            for (final request in data.requests)
              Card(
                child: ListTile(
                  leading: Icon(switch (request.status) {
                    'approved' => Icons.check_circle_outline,
                    'rejected' => Icons.cancel_outlined,
                    _ => Icons.hourglass_empty,
                  }),
                  title: Text(request.institution.name),
                  subtitle: Text(
                    request.reviewNotes == null
                        ? 'Requested ${_date(request.requestedAt)}'
                        : 'Requested ${_date(request.requestedAt)} · ${request.reviewNotes}',
                  ),
                  trailing: Chip(label: Text(_titleCase(request.status))),
                ),
              ),
          const SizedBox(height: 20),
          const Text(
            'Available institutes',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (data.institutions.isEmpty)
            const Text('There are no active institutes available to request.')
          else
            for (final institution in data.institutions)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(institution.name),
                  subtitle: Text(
                    '${institution.shortName} · ${institution.slug}',
                  ),
                  trailing: activeIds.contains(institution.id)
                      ? const Chip(label: Text('Assigned'))
                      : _requestAction(
                          institution,
                          latestRequests[institution.id],
                        ),
                ),
              ),
        ],
      );
    },
  );

  Widget _requestAction(
    Institution institution,
    InstitutionAccessRequest? latestRequest,
  ) {
    if (latestRequest?.status == 'pending') {
      return const Chip(label: Text('Pending'));
    }
    return OutlinedButton(
      onPressed: () => _submit(institution),
      child: Text(
        latestRequest?.status == 'rejected'
            ? 'Request again'
            : 'Request access',
      ),
    );
  }

  String _date(DateTime value) =>
      '${value.toLocal().year}-${value.toLocal().month.toString().padLeft(2, '0')}-${value.toLocal().day.toString().padLeft(2, '0')}';

  String _titleCase(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
}

class _InstituteAccessData {
  const _InstituteAccessData({
    required this.institutions,
    required this.requests,
    required this.assignments,
  });

  final List<Institution> institutions;
  final List<InstitutionAccessRequest> requests;
  final List<ContributorInstitutionAssignment> assignments;
}
