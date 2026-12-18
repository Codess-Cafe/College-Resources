import 'package:codess_study_hub/data/models/catalog_request.dart';
import 'package:codess_study_hub/data/repositories/catalog_request_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockCatalogRequestRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = MockCatalogRequestRepository(SharedPreferences.getInstance());
  });
  tearDown(() => repository.dispose());

  test('stores a request for a new college and lists it for that student',
      () async {
    final request = await repository.submit(
      'student-1',
      college: '  Walchand   College ',
      department: 'Computer Science',
      semester: 3,
      subject: ' Data Structures ',
    );
    expect(request.college, 'Walchand College');
    expect(request.newCollege, isTrue);
    expect(request.newDepartment, isTrue);
    expect(request.subject, 'Data Structures');
    expect(request.status, CatalogRequestStatus.pending);
    expect(await repository.listMine('student-1'), hasLength(1));
    expect(await repository.listMine('student-2'), isEmpty);
  });

  test('accepts a new department and an empty subject at a listed college',
      () async {
    final request = await repository.submit(
      'student-1',
      college: 'dtu',
      department: 'Chemical Engineering',
      semester: 2,
      subject: '   ',
    );
    expect(request.college, 'DTU');
    expect(request.subject, isNull);
  });

  test('requires a subject when the college and department are listed',
      () async {
    expect(
      repository.submit(
        'student-1',
        college: 'DTU',
        department: 'Computer Science',
        semester: 4,
      ),
      throwsFormatException,
    );
  });

  test('rejects a request when the college and department are listed and no subject is given', () async {
    expect(
      repository.submit(
        'student-1',
        college: 'dtu',
        department: 'Computer Science',
        semester: 1,
      ),
      throwsFormatException,
    );
  });

  test('rejects a subject that is already offered', () async {
    expect(
      repository.submit(
        'student-1',
        college: 'DTU',
        department: 'Computer Science',
        semester: 4,
        subject: 'database management systems',
      ),
      throwsFormatException,
    );
  });

  test('accepts a new subject for a listed college and department', () async {
    final request = await repository.submit(
      'student-1',
      college: 'dtu',
      department: 'computer science',
      semester: 4,
      subject: 'Quantum Computing',
    );
    expect(request.college, 'DTU');
    expect(request.department, 'Computer Science');
    expect(request.newCollege, isFalse);
    expect(request.newDepartment, isFalse);
  });

  test('works out that a typed college is new', () async {
    final request = await repository.submit(
      'student-1',
      college: 'Nowhere Institute',
      department: 'Computer Science',
      semester: 1,
    );
    expect(request.newCollege, isTrue);
    expect(request.newDepartment, isTrue);
  });

  test('rejects a semester outside 1 to 8', () async {
    expect(
      repository.submit(
        'student-1',
        college: 'New College',
        department: 'Computer Science',
        semester: 9,
      ),
      throwsFormatException,
    );
  });

  test('the same pending request twice is stored once', () async {
    Future<CatalogRequest> send() => repository.submit(
      'student-1',
      college: 'New College',
      department: 'Computer Science',
      semester: 1,
    );
    final first = await send();
    final second = await send();
    expect(second.id, first.id);
    expect(await repository.listMine('student-1'), hasLength(1));
  });

  test('limits each student to five pending requests', () async {
    for (var index = 1; index <= 5; index++) {
      await repository.submit(
        'student-1',
        college: 'College $index',
        department: 'Computer Science',
        semester: 1,
      );
    }
    await expectLater(
      repository.submit(
        'student-1',
        college: 'College 6',
        department: 'Computer Science',
        semester: 1,
      ),
      throwsFormatException,
    );
    await repository.submit(
      'student-2',
      college: 'College 6',
      department: 'Computer Science',
      semester: 1,
    );
  });
}
