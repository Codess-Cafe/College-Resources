import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/catalog_request.dart';
import 'academic_repository.dart';

abstract interface class CatalogRequestRepository implements Listenable {
  /// Records a request. Throws [FormatException] with a message that is safe
  /// to show the student when the request is invalid or already covered.
  Future<CatalogRequest> submit(
    String userId, {
    required String college,
    required String department,
    required int semester,
    String? subject,
  });

  Future<List<CatalogRequest>> listMine(String userId);

  void dispose();
}

class MockCatalogRequestRepository extends ChangeNotifier
    implements CatalogRequestRepository {
  MockCatalogRequestRepository(this._preferences);

  static const maxPendingPerUser = 5;
  static const _key = 'catalog-requests:all';
  static const _catalogue = AcademicRepository();

  final Future<SharedPreferences> _preferences;
  Future<void> _queue = Future.value();

  static String _clean(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');
  static String _norm(String value) => _clean(value).toLowerCase();

  static void _checkLength(String value, String label, int max) {
    if (value.length < 2 || value.length > max) {
      throw FormatException('$label must be 2 to $max characters.');
    }
  }

  @override
  Future<CatalogRequest> submit(
    String userId, {
    required String college,
    required String department,
    required int semester,
    String? subject,
  }) {
    final job = _queue.then((_) async {
      var collegeName = _clean(college);
      var departmentName = _clean(department);
      final subjectText = subject == null ? '' : _clean(subject);
      final subjectName = subjectText.isEmpty ? null : subjectText;

      _checkLength(collegeName, 'College name', 100);
      _checkLength(departmentName, 'Department name', 100);
      if (subjectName != null) _checkLength(subjectName, 'Subject name', 120);
      if (semester < 1 || semester > 8) {
        throw const FormatException('Choose a semester from 1 to 8.');
      }

      // The student only types names. Work out what is already listed.
      final listedCollege = _catalogue.institutions
          .where((name) => _norm(name) == _norm(collegeName))
          .firstOrNull;
      final newCollege = listedCollege == null;
      collegeName = listedCollege ?? collegeName;

      var newDepartment = true;
      if (!newCollege) {
        final listedDepartment = _catalogue
            .programmes(collegeName)
            .where((name) => _norm(name) == _norm(departmentName))
            .firstOrNull;
        if (listedDepartment != null) {
          departmentName = listedDepartment;
          newDepartment = false;
          if (subjectName == null) {
            throw FormatException(
              '$collegeName and $departmentName are already listed. '
              'Add the subject you need.',
            );
          }
          final alreadyOffered = _catalogue
              .browseOfferings(collegeName, departmentName, semester)
              .any(
                (offering) =>
                    _norm(offering.subject.title) == _norm(subjectName) ||
                    _norm(offering.subject.code) == _norm(subjectName),
              );
          if (alreadyOffered) {
            throw FormatException(
              '$subjectName is already listed for $collegeName, '
              '$departmentName, semester $semester.',
            );
          }
        }
      }

      final preferences = await _preferences;
      final all = _readAll(preferences);
      final mine = all.where(
        (item) =>
            item.userId == userId && item.status == CatalogRequestStatus.pending,
      );
      final same = mine
          .where(
            (item) =>
                _norm(item.college) == _norm(collegeName) &&
                _norm(item.department) == _norm(departmentName) &&
                item.semester == semester &&
                _norm(item.subject ?? '') == _norm(subjectName ?? ''),
          )
          .firstOrNull;
      if (same != null) return same;
      if (mine.length >= maxPendingPerUser) {
        throw const FormatException(
          'You already have $maxPendingPerUser requests waiting for review. '
          'Wait for those first.',
        );
      }

      final request = CatalogRequest(
        id: const Uuid().v4(),
        userId: userId,
        college: collegeName,
        newCollege: newCollege,
        department: departmentName,
        newDepartment: newDepartment,
        semester: semester,
        subject: subjectName,
        status: CatalogRequestStatus.pending,
        createdAt: DateTime.now(),
      );
      final updated = [...all, request];
      if (!await preferences.setString(
        _key,
        jsonEncode([for (final item in updated) item.toJson()]),
      )) {
        throw StateError('Could not save the request.');
      }
      if (hasListeners) notifyListeners();
      return request;
    });
    _queue = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  @override
  Future<List<CatalogRequest>> listMine(String userId) async {
    await _queue;
    final all = _readAll(await _preferences);
    return [
      for (final item in all)
        if (item.userId == userId) item,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<CatalogRequest> _readAll(SharedPreferences preferences) {
    final stored = preferences.getString(_key);
    if (stored == null) return const [];
    try {
      return [
        for (final item in jsonDecode(stored) as List<dynamic>)
          CatalogRequest.fromJson(item as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }
}
