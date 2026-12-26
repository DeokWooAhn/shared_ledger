import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/ledger/firestore_ledger_repository.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';

void main() {
  group('서버에서 읽기', () {
    final offline = throwsA(
      isA<SettingsWriteException>().having(
        (e) => e.reason,
        'reason',
        SettingsWriteFailure.offline,
      ),
    );

    test('읽은 값을 그대로 돌려준다', () async {
      expect(await readFromServer(() async => 'value'), 'value');
    });

    test('서버에 닿지 못하면 연결 문제로 실패한다', () async {
      for (final code in ['unavailable', 'deadline-exceeded']) {
        await expectLater(
          readFromServer<void>(
            () async =>
                throw FirebaseException(plugin: 'cloud_firestore', code: code),
          ),
          offline,
        );
      }
    });

    test('답이 오지 않으면 기다리다 연결 문제로 실패한다', () async {
      await expectLater(
        readFromServer(
          () => Completer<void>().future,
          timeout: const Duration(milliseconds: 1),
        ),
        offline,
      );
    });

    test('연결과 상관없는 실패는 그대로 던진다', () async {
      await expectLater(
        readFromServer<void>(
          () async => throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        ),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
    });
  });

  test('새 가계부 ID는 만든 사람 uid로 시작한다(보안 규칙이 이 모양만 받는다)', () {
    expect(
      newLedgerId('me', 'aB3dE5gH7jK9mN1pQ3sT'),
      'me_aB3dE5gH7jK9mN1pQ3sT',
    );
  });

  test('새 가계부 문서는 보안 규칙이 받는 필드만, 나를 관리자로 담는다', () {
    final data = newLedgerData(
      name: '우리 가계부',
      ownerUid: 'me',
      firstMonth: const YearMonth(2026, 11),
    );

    // firestore.rules의 ledgers create 규칙과 같은 필드 목록.
    expect(data.keys.toSet(), {
      'name',
      'ownerUid',
      'roles',
      'memberUids',
      'months',
      'createdAt',
      'updatedAt',
    });
    expect(data['name'], '우리 가계부');
    // 새 가계부는 처음 고른 달 하나로 시작한다(규칙의 createsMonths). 따로 모으지 않는다.
    expect(data['months'], ['2026-11']);
    expect(data['ownerUid'], 'me');
    expect(data['roles'], isEmpty);
    expect(data['memberUids'], ['me']);
    expect(data['createdAt'], isA<FieldValue>());
    expect(data['updatedAt'], isA<FieldValue>());
  });

  test('Firestore 문서를 가계부로 바꾸고, 알 수 없는 값은 건너뛴다', () {
    final ledger = ledgerFromFirestore('l1', {
      'name': '우리 가계부',
      'ownerUid': 'owner',
      'roles': {'a': 'editor', 'b': 'owner', 'c': 'unknown'},
      'memberUids': ['owner', 'a'],
    });

    expect(ledger.id, 'l1');
    expect(ledger.name, '우리 가계부');
    expect(ledger.ownerUid, 'owner');
    expect(ledger.roles, {'a': MemberRole.editor});

    final broken = ledgerFromFirestore('l2', {'name': 3, 'ownerUid': null});
    expect(broken.name, '');
    expect(broken.ownerUid, '');
    expect(broken.roles, isEmpty);
  });

  test('관리자 자리(ownerSlot)를 읽고, 없거나 모르는 값이면 처음 자리(owner)다', () {
    Ledger read(Object? ownerSlot) => ledgerFromFirestore('l1', {
      'name': '우리 가계부',
      'ownerUid': 'owner',
      'ownerSlot': ?ownerSlot,
    });

    expect(read('partner').ownerSlot, MemberSlot.partner);
    expect(read('owner').ownerSlot, MemberSlot.owner);
    expect(read(null).ownerSlot, MemberSlot.owner);
    expect(read('someone').ownerSlot, MemberSlot.owner);
  });

  group('가계부 나가기에 쓰는 값', () {
    test('초대로 들어온 사람은 규칙(leavesSelf)대로 자기 역할과 uid만 뺀다', () {
      const ledger = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'owner',
        roles: {'me': MemberRole.editor},
      );

      final update = ledgerLeaveUpdate(ledger, 'me');

      expect(update.keys.toSet(), {
        FieldPath(const ['roles', 'me']),
        'memberUids',
        'updatedAt',
      });
      expect(update[FieldPath(const ['roles', 'me'])], isA<FieldValue>());
      expect(update['memberUids'], isA<FieldValue>());
    });

    test('관리자는 규칙(ownerHandsOver)대로 남은 사람을 관리자로 하고 그 사람의 자리를 관리자 자리로 적는다', () {
      const ledger = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'me',
        roles: {'partner': MemberRole.viewer},
      );

      final update = ledgerLeaveUpdate(ledger, 'me');

      expect(update.keys.toSet(), {
        'ownerUid',
        'roles',
        'memberUids',
        'ownerSlot',
        'updatedAt',
      });
      expect(update['ownerUid'], 'partner');
      expect(update['roles'], isEmpty);
      expect(update['memberUids'], ['partner']);
      expect(update['ownerSlot'], 'partner');
    });

    test('넘겨받은 관리자가 다시 넘기면 관리자 자리는 owner로 돌아간다', () {
      const ledger = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'me',
        roles: {'newcomer': MemberRole.editor},
        ownerSlot: MemberSlot.partner,
      );

      expect(ledgerLeaveUpdate(ledger, 'me')['ownerSlot'], 'owner');
    });

    test('혼자인 관리자는 규칙(ownerClosesAlone)대로 구성원만 비운다', () {
      const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');

      final update = ledgerLeaveUpdate(ledger, 'me');

      expect(update.keys.toSet(), {'memberUids', 'updatedAt'});
      expect(update['memberUids'], isEmpty);
    });

    test('구성원이 아니면 나갈 수 없다', () {
      const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'owner');

      expect(() => ledgerLeaveUpdate(ledger, 'me'), throwsStateError);
    });
  });

  test('항목 있는 달 목록은 달 모양만 읽고, 목록이 없으면 아직 모으지 않은 가계부(null)다', () {
    expect(
      ledgerFromFirestore('l1', {
        'months': ['2026-10', '2025-12', '2026-13', 202611, '10월'],
      }).months,
      {const YearMonth(2026, 10), const YearMonth(2025, 12)},
    );
    expect(ledgerFromFirestore('l2', {'months': <String>[]}).months, isEmpty);
    expect(ledgerFromFirestore('l3', {}).months, isNull);
    expect(ledgerFromFirestore('l4', {'months': '2026-10'}).months, isNull);
  });

  test('그달을 달 목록에 더하는 값은 arrayUnion 하나다(규칙의 recordsMonths)', () {
    final data = recordMonthUpdate(const YearMonth(2026, 3));

    expect(data.keys, ['months']);
    expect(data['months'], FieldValue.arrayUnion(['2026-03']));
  });

  test('만든 때는 서버 시간이 있을 때만 읽고, 방금 만들어 아직 없으면 null이다', () {
    final createdAt = DateTime.utc(2026, 10, 1, 3);
    expect(
      ledgerFromFirestore('l1', {
        'createdAt': Timestamp.fromDate(createdAt),
      }).createdAt?.toUtc(),
      createdAt,
    );
    expect(ledgerFromFirestore('l2', {'createdAt': null}).createdAt, isNull);
    expect(
      ledgerFromFirestore('l3', {'createdAt': '2026-10-01'}).createdAt,
      isNull,
    );
  });

  group('한 달의 시작일(monthStartDay)', () {
    test('달력대로(1)면 새 문서에 쓰지 않고, 월급날부터(2~28)면 그 날을 쓴다', () {
      final calendar = newLedgerData(
        name: '우리 가계부',
        ownerUid: 'me',
        firstMonth: const YearMonth(2026, 12),
      );
      expect(calendar.containsKey('monthStartDay'), isFalse);

      final payday = newLedgerData(
        name: '우리 가계부',
        ownerUid: 'me',
        firstMonth: const YearMonth(2026, 12),
        monthStartDay: 25,
      );
      expect(payday['monthStartDay'], 25);
    });

    test('없거나 1~28 밖이거나 숫자가 아니면 달력대로(1)로 읽는다', () {
      int read(Object? value) => ledgerFromFirestore('l1', {
        'name': '우리 가계부',
        'ownerUid': 'me',
        'monthStartDay': value,
      }).monthStartDay;

      expect(read(25), 25);
      expect(read(2), 2);
      expect(read(28), 28);
      expect(read(null), 1);
      expect(read(0), 1);
      expect(read(29), 1);
      expect(read('25'), 1);
      expect(read(25.5), 1);
      expect(ledgerFromFirestore('l2', {'name': '우리 가계부'}).monthStartDay, 1);
    });

    test('바꿀 때는 규칙(ownerManages)이 받는 시작일과 고친 시간만 쓰고, 달력대로로 돌리면 필드를 지운다', () {
      final payday = ledgerMonthStartDayUpdate(25);
      expect(payday.keys.toSet(), {'monthStartDay', 'updatedAt'});
      expect(payday['monthStartDay'], 25);
      expect(payday['updatedAt'], FieldValue.serverTimestamp());

      expect(
        ledgerMonthStartDayUpdate(1)['monthStartDay'],
        FieldValue.delete(),
      );
    });
  });

  test('가계부 이름을 바꿀 때는 규칙(ownerManages)이 받는 이름과 고친 시간만 쓴다', () {
    final update = ledgerRenameUpdate(' 하늘바다 가계부 ');

    expect(update.keys.toSet(), {'name', 'updatedAt'});
    expect(update['name'], '하늘바다 가계부');
    expect(update['updatedAt'], FieldValue.serverTimestamp());
  });

  test('새 초대 문서는 보안 규칙이 받는 필드만 담는다', () {
    final expiresAt = DateTime.utc(2026, 10, 28, 6);
    final data = newInviteData(
      ledgerId: 'l1',
      role: MemberRole.viewer,
      createdBy: 'me',
      expiresAt: expiresAt,
    );

    // firestore.rules의 invites create 규칙과 같은 필드 목록.
    expect(data.keys.toSet(), {
      'ledgerId',
      'role',
      'createdBy',
      'createdAt',
      'expiresAt',
    });
    expect(data['ledgerId'], 'l1');
    expect(data['role'], 'viewer');
    expect(data['createdBy'], 'me');
    expect(data['createdAt'], isA<FieldValue>());
    expect(data['expiresAt'], Timestamp.fromDate(expiresAt));
  });

  test('초대 문서를 읽고, 모양이 다르면 null이다', () {
    final expiresAt = Timestamp.fromDate(DateTime.utc(2026, 10, 28));
    final invite = inviteFromFirestore('ABCDEFGH23', {
      'ledgerId': 'l1',
      'role': 'editor',
      'expiresAt': expiresAt,
    });
    expect(invite?.code, 'ABCDEFGH23');
    expect(invite?.ledgerId, 'l1');
    expect(invite?.role, MemberRole.editor);
    expect(invite?.expiresAt, expiresAt.toDate());

    expect(
      inviteFromFirestore('X', {
        'ledgerId': 'l1',
        'role': 'owner',
        'expiresAt': expiresAt,
      }),
      isNull,
    );
    expect(
      inviteFromFirestore('X', {'ledgerId': 'l1', 'role': 'editor'}),
      isNull,
    );
  });

  test('참여할 때는 보안 규칙이 받는 필드만, 내 uid로 바꾼다', () {
    final update = joinLedgerUpdate(
      uid: 'me',
      role: MemberRole.viewer,
      code: 'ABCDEFGH23',
    );

    // firestore.rules의 joinsWithInvite가 바꿀 수 있게 한 필드: roles.<내 uid>, memberUids, inviteCode, updatedAt.
    expect(update.keys.toSet(), {
      FieldPath(const ['roles', 'me']),
      'memberUids',
      'inviteCode',
      'updatedAt',
    });
    expect(update[FieldPath(const ['roles', 'me'])], 'viewer');
    expect(update['memberUids'], isA<FieldValue>());
    expect(update['inviteCode'], 'ABCDEFGH23');
    expect(update['updatedAt'], isA<FieldValue>());
  });
}
