import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/invite.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/domain/repository/ledger_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/usecase/ledger/create_ledger_use_case.dart';
import 'package:shared_ledger/domain/usecase/ledger/join_ledger_use_case.dart';
import 'package:shared_ledger/domain/usecase/ledger/ledger_use_cases.dart';

import '../../../../testing/fakes.dart';

const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const partnerLedger = Ledger(
  id: 'l-partner',
  name: '바다네 가계부',
  ownerUid: 'partner',
);

void main() {
  group('내 가계부', () {
    test('내가 속한 가계부 목록을 지켜본다', () async {
      final useCases = LedgerUseCases(
        FakeLedgerRepository([mine, partnerLedger]),
        FakeSettingsRepository(),
      );

      expect(await useCases.watchMyLedgers('me').first, [mine]);
    });

    test('지금 볼 가계부는 목록의 맨 앞(먼저 만든 것)이고, 없으면 null이다', () {
      final useCases = LedgerUseCases(
        FakeLedgerRepository(),
        FakeSettingsRepository(),
      );

      expect(useCases.selectCurrentLedger(const [mine, partnerLedger]), mine);
      expect(useCases.selectCurrentLedger(const []), isNull);
    });
  });

  group('가계부 만들기', () {
    test('이름의 앞뒤 공백을 빼고, 이름표의 내 이름은 로그인 이름이다', () async {
      final ledgers = FakeLedgerRepository();
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());

      final id = await useCases.createLedger(
        name: ' 하늘바다 가계부 ',
        owner: const AuthUser(uid: 'me', displayName: ' 가나다라마바사아자차카 '),
        firstMonth: const YearMonth(2026, 11),
      );

      expect(id, const LedgerCreated('ledger-1'));
      expect(ledgers.created, [
        (
          name: '하늘바다 가계부',
          ownerUid: 'me',
          ownerName: '가나다라마바사아자차',
          firstMonth: const YearMonth(2026, 11),
        ),
      ]);
    });

    test('한 달의 시작일은 처음에 달력대로(1)이고, 월급날을 고르면 그 날로 만든다', () async {
      final ledgers = FakeLedgerRepository();
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());

      await useCases.createLedger(
        name: '우리 가계부',
        owner: const AuthUser(uid: 'me'),
        firstMonth: const YearMonth(2026, 12),
      );
      await useCases.createLedger(
        name: '우리 가계부',
        owner: const AuthUser(uid: 'me'),
        firstMonth: const YearMonth(2026, 12),
        monthStartDay: 25,
      );

      expect(ledgers.createdStartDays, [1, 25]);
    });

    test('한 달의 시작일이 0이나 29면 저장소를 부르지 않고 입력 문제를 돌려준다', () async {
      final ledgers = FakeLedgerRepository();
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());

      for (final startDay in [0, 29]) {
        final result = await useCases.createLedger(
          name: '우리 가계부',
          owner: const AuthUser(uid: 'me'),
          firstMonth: const YearMonth(2026, 12),
          monthStartDay: startDay,
        );
        expect(
          result,
          const LedgerCreateRejected(MonthStartDayProblem.outOfRange),
        );
      }
      expect(ledgers.created, isEmpty);
    });

    test('로그인 이름이 없으면 이름표의 내 이름은 나다', () async {
      final ledgers = FakeLedgerRepository();

      await LedgerUseCases(ledgers, FakeSettingsRepository()).createLedger(
        name: '우리 가계부',
        owner: const AuthUser(uid: 'me'),
        firstMonth: const YearMonth(2026, 10),
      );

      expect(ledgers.created.single.ownerName, '나');
    });

    test('정한 닉네임을 넘기면 로그인 이름 대신 그것을 이름표의 내 이름으로 쓰고, 10자를 넘으면 자른다', () async {
      final ledgers = FakeLedgerRepository();

      await LedgerUseCases(ledgers, FakeSettingsRepository()).createLedger(
        name: '우리 가계부',
        owner: const AuthUser(uid: 'me', displayName: '옛이름'),
        firstMonth: const YearMonth(2026, 10),
        memberName: ' 가나다라마바사아자차카 ',
      );

      expect(ledgers.created.single.ownerName, '가나다라마바사아자차');
    });
  });

  group('초대 코드로 참여', () {
    test('모양이 다르면 서버에 묻지 않고 문제를 돌려준다', () async {
      final ledgers = FakeLedgerRepository();
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());

      expect(
        await useCases.joinLedger(input: ' ', uid: 'me'),
        InviteCodeProblem.empty,
      );
      expect(
        await useCases.joinLedger(input: 'abc', uid: 'me'),
        InviteCodeProblem.malformed,
      );
      expect(ledgers.joins, isEmpty);
    });

    test('정리한 코드로 참여하고, 들어가면 null이다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );

      final problem = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).joinLedger(input: 'abcd-efgh 23', uid: 'me');

      expect(problem, isNull);
      expect(ledgers.joins, [(code: 'ABCDEFGH23', uid: 'me')]);
    });

    test('들어가면 내가 앉은 자리의 이름표를 닉네임으로 바꾸고, 10자를 넘으면 자른다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository();

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: ' 가나다라마바사아자차카 ');

      expect(problem, isNull);
      expect(settings.renamedMembers, [
        (
          ledgerId: partnerLedger.id,
          slot: MemberSlot.partner,
          name: '가나다라마바사아자차',
          uid: 'me',
        ),
      ]);
    });

    test('관리자를 넘긴 가계부면 관리자 자리의 다른 쪽(owner)에 앉아 그 이름표를 바꾼다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: const Ledger(
            id: 'l-handed',
            name: '넘겨받은 가계부',
            ownerUid: 'partner',
            ownerSlot: MemberSlot.partner,
          ),
          role: MemberRole.viewer,
        );
      final settings = FakeSettingsRepository();

      await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(settings.renamedMembers.single.slot, MemberSlot.owner);
      expect(settings.renamedMembers.single.ledgerId, 'l-handed');
    });

    test('자리를 읽는 사이 설정에서 내 이름표를 먼저 바꿨으면 닉네임으로 덮지 않고, 참여는 성공한다', () async {
      final settings = FakeSettingsRepository();
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: const Ledger(
            id: 'l-joined',
            name: '들어갈 가계부',
            ownerUid: 'owner',
          ),
          role: MemberRole.editor,
        )
        // 자리 읽기가 늦게 끝나는 동안 설정 탭에서 이름을 바꾼다.
        ..beforeNextSlotRead = () => settings.renameMember(
          ledgerId: 'l-joined',
          slot: MemberSlot.partner,
          name: '직접 정한 이름',
          uid: 'me',
        );

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      expect(settings.renamedMembers.map((r) => r.name), ['직접 정한 이름']);
      expect(
        settings.members.singleWhere((m) => m.slot == MemberSlot.partner).name,
        '직접 정한 이름',
      );
    });

    test('닉네임이 없거나 비어 있으면 이름표를 바꾸지 않는다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..joinable['ABCDEFGH24'] = (
          ledger: const Ledger(id: 'l-other', name: '다른 가계부', ownerUid: 'x'),
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository();
      final useCases = LedgerUseCases(ledgers, settings);

      expect(await useCases.joinLedger(input: 'ABCDEFGH23', uid: 'me'), isNull);
      expect(
        await useCases.joinLedger(
          input: 'ABCDEFGH24',
          uid: 'me',
          memberName: '   ',
        ),
        isNull,
      );

      expect(ledgers.joins, hasLength(2));
      expect(settings.renamedMembers, isEmpty);
    });

    test('참여한 뒤 내 자리를 읽지 못하면 참여는 된 것으로 돌려주고 이름표는 그대로 둔다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..failNextSlotRead = true;
      final settings = FakeSettingsRepository();

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      expect(ledgers.slotReads, [(ledgerId: partnerLedger.id, uid: 'me')]);
      expect(await ledgers.watchMyLedgers('me').first, [
        isA<Ledger>().having((l) => l.id, 'id', partnerLedger.id),
      ]);
      expect(settings.renamedMembers, isEmpty);
    });

    test('참여한 사이 관리자가 나가 관리자를 넘겨받았으면 내가 앉은 자리(slotOf)의 이름표를 바꾼다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      // 나는 partner 자리에 앉았다. 자리를 읽기 전에 관리자가 나가 관리자 자리가 partner로 넘어온다.
      ledgers.beforeNextSlotRead = () async {
        await ledgers.leave(ledgerId: partnerLedger.id, uid: 'partner');
      };
      final settings = FakeSettingsRepository();

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      final handed = (await ledgers.watchMyLedgers('me').first).single;
      expect((handed.ownerUid, handed.ownerSlot), ('me', MemberSlot.partner));
      // 관리자 자리의 반대편(owner)이 아니라 내 자리(partner)다.
      expect(settings.renamedMembers, [
        (
          ledgerId: partnerLedger.id,
          slot: MemberSlot.partner,
          name: '하늘',
          uid: 'me',
        ),
      ]);
    });

    test('이름표를 바꾸지 못해도(연결 없음) 참여는 된 것으로 돌려준다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository()..offline = true;

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      expect(await ledgers.watchMyLedgers('me').first, [
        isA<Ledger>().having((l) => l.id, 'id', partnerLedger.id),
      ]);
      expect(settings.renamedMembers, isEmpty);
    });

    test('이름표 바꾸기가 다른 오류(권한 거부 등)로 실패해도 참여는 된 것으로 돌려준다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        );
      final settings = FakeSettingsRepository()..failNextWrite = true;

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      expect(ledgers.joins, hasLength(1));
      expect(await ledgers.watchMyLedgers('me').first, [
        isA<Ledger>().having((l) => l.id, 'id', partnerLedger.id),
      ]);
      expect(settings.renamedMembers, isEmpty);
    });

    test('내 자리 찾기가 오류로 실패해도 참여는 된 것으로 돌려주고 이름표는 그대로 둔다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..beforeNextSlotRead = () async =>
            throw const FakeFailure('slot read failed');
      final settings = FakeSettingsRepository();

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, isNull);
      expect(ledgers.joins, hasLength(1));
      expect(settings.renamedMembers, isEmpty);
    });

    test('참여하지 못하면 이름표를 바꾸지 않는다', () async {
      final ledgers = FakeLedgerRepository()
        ..nextJoinFailure = JoinFailure.expired;
      final settings = FakeSettingsRepository();

      final problem = await LedgerUseCases(
        ledgers,
        settings,
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me', memberName: '하늘');

      expect(problem, InviteCodeProblem.expired);
      expect(settings.renamedMembers, isEmpty);
    });

    test('참여하지 못한 이유를 입력란 문제로 바꿔 돌려준다', () async {
      final ledgers = FakeLedgerRepository();
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());
      Future<InviteCodeProblem?> joinFailing(JoinFailure failure) {
        ledgers.nextJoinFailure = failure;
        return useCases.joinLedger(input: 'ABCDEFGH23', uid: 'me');
      }

      expect(
        await joinFailing(JoinFailure.notFound),
        InviteCodeProblem.notFound,
      );
      expect(await joinFailing(JoinFailure.expired), InviteCodeProblem.expired);
      expect(
        await joinFailing(JoinFailure.unavailable),
        InviteCodeProblem.unavailable,
      );
    });

    test('예상하지 못한 오류는 그대로 던진다', () async {
      final useCases = LedgerUseCases(
        FakeLedgerRepository()..failNextJoin = true,
        FakeSettingsRepository(),
      );

      await expectLater(
        useCases.joinLedger(input: 'ABCDEFGH23', uid: 'me'),
        throwsA(isA<FakeFailure>()),
      );
    });

    // 초대 링크로 앱이 막 켜지면 서버에 닿기 전에 참여를 시도해 '입장하지 못했어요'가 떴다(2026-12-10).
    test('서버에 아직 닿지 않았으면 기다렸다가 다시 시도해 들어간다', () async {
      final ledgers = FakeLedgerRepository()
        ..joinable['ABCDEFGH23'] = (
          ledger: partnerLedger,
          role: MemberRole.editor,
        )
        ..offlineJoins = 2;
      final waits = <Duration>[];

      final problem = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
        wait: (delay) async => waits.add(delay),
      ).joinLedger(input: 'ABCDEFGH23', uid: 'me');

      expect(problem, isNull);
      expect(waits, joinRetryDelays.take(2));
      expect(ledgers.joins, hasLength(3));
      expect(await ledgers.watchMyLedgers('me').first, [
        isA<Ledger>().having((l) => l.id, 'id', partnerLedger.id),
      ]);
    });

    test('다시 시도해도 서버에 닿지 않으면 그 실패를 던진다', () async {
      final ledgers = FakeLedgerRepository()
        ..offlineJoins = joinRetryDelays.length + 1;
      final waits = <Duration>[];

      await expectLater(
        LedgerUseCases(
          ledgers,
          FakeSettingsRepository(),
          wait: (delay) async => waits.add(delay),
        ).joinLedger(input: 'ABCDEFGH23', uid: 'me'),
        throwsA(
          isA<JoinLedgerException>().having(
            (e) => e.reason,
            'reason',
            JoinFailure.offline,
          ),
        ),
      );
      expect(waits, joinRetryDelays);
      expect(ledgers.joins, hasLength(joinRetryDelays.length + 1));
    });
  });

  test('고른 역할로 초대 코드를 만든다', () async {
    final ledgers = FakeLedgerRepository([mine]);

    final invite = await LedgerUseCases(
      ledgers,
      FakeSettingsRepository(),
    ).createInvite(ledgerId: 'l1', role: MemberRole.viewer, createdBy: 'me');

    expect(invite.role, MemberRole.viewer);
    expect(ledgers.invites, [
      (ledgerId: 'l1', role: MemberRole.viewer, createdBy: 'me'),
    ]);
  });

  group('가계부 이름 바꾸기', () {
    test('바꾸면 저장소에 쓴다', () async {
      final ledgers = FakeLedgerRepository([mine]);

      final problem = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).renameLedger(ledger: mine, name: ' 하늘바다 가계부 ', uid: 'me');

      expect(problem, isNull);
      expect(ledgers.renames, [(ledgerId: 'l1', name: ' 하늘바다 가계부 ')]);
    });

    test('비었거나 40자를 넘으면 쓰지 않고 문제를 돌려준다', () async {
      final ledgers = FakeLedgerRepository([mine]);
      final useCases = LedgerUseCases(ledgers, FakeSettingsRepository());

      expect(
        await useCases.renameLedger(ledger: mine, name: '  ', uid: 'me'),
        NameProblem.missing,
      );
      expect(
        await useCases.renameLedger(ledger: mine, name: '가' * 41, uid: 'me'),
        NameProblem.tooLong,
      );
      expect(ledgers.renames, isEmpty);
    });

    test('앞뒤 공백을 뺀 이름이 지금 이름과 같으면 쓰지 않는다', () async {
      final ledgers = FakeLedgerRepository([mine]);

      final problem = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).renameLedger(ledger: mine, name: '우리 가계부 ', uid: 'me');

      expect(problem, isNull);
      expect(ledgers.renames, isEmpty);
    });

    test('연결이 없으면 저장소의 실패를 그대로 던진다', () async {
      final useCases = LedgerUseCases(
        FakeLedgerRepository([mine])..offline = true,
        FakeSettingsRepository(),
      );

      await expectLater(
        useCases.renameLedger(ledger: mine, name: '새 이름', uid: 'me'),
        throwsA(
          isA<SettingsWriteException>().having(
            (e) => e.reason,
            'reason',
            SettingsWriteFailure.offline,
          ),
        ),
      );
    });
  });

  group('가계부 나가기', () {
    test('초대로 들어온 사람은 나가고 관리자는 그대로다', () async {
      final ledgers = FakeLedgerRepository([
        const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner',
          roles: {'me': MemberRole.editor},
        ),
      ]);

      final outcome = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).leaveLedger(ledgerId: 'l1', uid: 'me');

      expect(outcome, LeaveOutcome.memberLeaves);
      expect(await ledgers.watchMyLedgers('me').first, isEmpty);
      final [left] = await ledgers.watchMyLedgers('partner').first;
      expect(left.ownerUid, 'partner');
      expect(left.roles, isEmpty);
    });

    test('관리자가 나가면 남은 사람이 관리자가 되고, 그 사람의 이름표 자리는 그대로다', () async {
      final ledgers = FakeLedgerRepository([
        const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          roles: {'partner': MemberRole.viewer},
        ),
      ]);

      final outcome = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).leaveLedger(ledgerId: 'l1', uid: 'me');

      expect(outcome, LeaveOutcome.handsOver);
      final [left] = await ledgers.watchMyLedgers('partner').first;
      expect(left.roleOf('partner'), MemberRole.owner);
      expect(left.slotOf('partner'), MemberSlot.partner);
    });

    test('혼자 쓰던 관리자가 나가면 가계부가 없어진다', () async {
      final ledgers = FakeLedgerRepository([mine]);

      final outcome = await LedgerUseCases(
        ledgers,
        FakeSettingsRepository(),
      ).leaveLedger(ledgerId: 'l1', uid: 'me');

      expect(outcome, LeaveOutcome.closes);
      expect(await ledgers.watchMyLedgers('me').first, isEmpty);
    });

    test('연결이 없으면 저장소의 실패를 그대로 던진다', () async {
      final ledgers = FakeLedgerRepository([mine])..offline = true;

      await expectLater(
        LedgerUseCases(
          ledgers,
          FakeSettingsRepository(),
        ).leaveLedger(ledgerId: 'l1', uid: 'me'),
        throwsA(
          isA<SettingsWriteException>().having(
            (e) => e.reason,
            'reason',
            SettingsWriteFailure.offline,
          ),
        ),
      );
      expect(await ledgers.watchMyLedgers('me').first, [mine]);
    });
  });
}
