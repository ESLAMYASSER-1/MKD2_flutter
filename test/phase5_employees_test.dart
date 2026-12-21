import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';
import 'package:shop_manager/features/authentication/domain/pin_credential.dart';
import 'package:shop_manager/features/employees/application/employee_directory_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late EmployeeDirectoryService service;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = EmployeeDirectoryService(db: db, newId: () => 'id-${++counter}');
    await db
        .into(db.localUserProfiles)
        .insert(
          LocalUserProfilesCompanion.insert(
            id: 'U1',
            fullName: const Value('أحمد المالك'),
            username: const Value('ahmed'),
            email: const Value('owner@shop.test'),
            role: const Value('owner'),
          ),
        );
    await db
        .into(db.localUserProfiles)
        .insert(
          LocalUserProfilesCompanion.insert(
            id: 'U2',
            fullName: const Value('سارة'),
            username: const Value('sara'),
            role: const Value('employee'),
            canPurchase: const Value(true),
          ),
        );
    await db
        .into(db.localUserProfiles)
        .insert(
          LocalUserProfilesCompanion.insert(
            id: 'U3',
            fullName: const Value('موظف موقوف'),
            role: const Value('employee'),
            isActive: const Value(false),
          ),
        );
  });

  tearDown(() => db.close());

  test('searches by name, username, role and active flag', () async {
    expect((await service.employees(query: 'سارة')).single.id, 'U2');
    expect((await service.employees(query: 'owner@shop')).single.id, 'U1');
    expect(await service.employees(query: 'employee'), hasLength(2));
    expect(await service.employees(activeOnly: true), hasLength(2));
    expect(await service.employees(), hasLength(3));
  });

  test(
    'the Owner edits permissions and one outbox event records them',
    () async {
      await service.updateEmployee(
        employeeId: 'U2',
        actorId: 'U1',
        actorIsOwner: true,
        permissions: {
          PermissionFlag.canExpense: true,
          PermissionFlag.canPurchase: false,
        },
        branchId: 'B1',
      );

      final row = await service.employee('U2');
      expect(row.canExpense, isTrue);
      expect(row.canPurchase, isFalse);
      expect(row.branchId, 'B1');

      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.eventType, 'sync_user_profile');
      final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
      expect(payload['p_employee_id'], 'U2');
      expect(payload['p_branch_id'], 'B1');
      expect(payload['p_is_active'], true);
      expect(payload['p_sync_protocol_version'], 1);
      final flags = payload['p_flags'] as Map<String, dynamic>;
      expect(flags['can_expense'], true);
      expect(flags['can_purchase'], false);
    },
  );

  test('a non-Owner cannot edit employees', () async {
    await expectLater(
      service.updateEmployee(
        employeeId: 'U2',
        actorId: 'U2',
        actorIsOwner: false,
        permissions: {PermissionFlag.canExpense: true},
      ),
      throwsA(isA<PermissionFailure>()),
    );
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('deactivating the current account is blocked', () async {
    await expectLater(
      service.updateEmployee(
        employeeId: 'U1',
        actorId: 'U1',
        actorIsOwner: true,
        isActive: false,
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await service.updateEmployee(
      employeeId: 'U2',
      actorId: 'U1',
      actorIsOwner: true,
      isActive: false,
    );
    expect((await service.employee('U2')).isActive, isFalse);
  });

  test('the local PIN is hashed, verified and cleared', () async {
    await service.setLocalPin(employeeId: 'U2', pin: '1234');
    final hash = (await service.employee('U2')).pinHash;
    expect(hash, isNotNull);
    final credential = PinCredential.tryParse(hash)!;
    expect(credential.verify('1234'), isTrue);
    expect(credential.verify('9999'), isFalse);

    await service.clearLocalPin('U2');
    expect((await service.employee('U2')).pinHash, isNull);

    await expectLater(
      service.setLocalPin(employeeId: 'U2', pin: '12'),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.setLocalPin(employeeId: 'U2', pin: 'abcd'),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('permission states mirror the profile columns', () async {
    final states = await service.permissionStates('U2');
    expect(
      states.singleWhere((s) => s.flag == PermissionFlag.canPurchase).granted,
      isTrue,
    );
    expect(
      states.singleWhere((s) => s.flag == PermissionFlag.canExpense).granted,
      isFalse,
    );
  });

  test('an unknown employee is rejected', () async {
    await expectLater(
      service.updateEmployee(
        employeeId: 'MISSING',
        actorId: 'U1',
        actorIsOwner: true,
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });
}
