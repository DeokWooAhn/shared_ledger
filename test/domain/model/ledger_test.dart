import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/model/member.dart';

void main() {
  const shared = Ledger(
    id: 'l1',
    name: '우리 가계부',
    ownerUid: 'owner',
    roles: {'partner': MemberRole.viewer},
  );
  const solo = Ledger(id: 'l2', name: '우리 가계부', ownerUid: 'owner');

  test('관리자는 owner 이름표, 초대로 들어온 사람은 partner 이름표다', () {
    expect(shared.slotOf('owner'), MemberSlot.owner);
    expect(shared.slotOf('partner'), MemberSlot.partner);
    expect(shared.slotOf('stranger'), isNull);
    expect(shared.uidOf(MemberSlot.owner), 'owner');
    expect(shared.uidOf(MemberSlot.partner), 'partner');
    expect(solo.uidOf(MemberSlot.partner), isNull);
  });

  test('관리자를 넘겨받은 사람은 앉아 있던 partner 자리에 그대로 있고, 새로 들어온 사람은 owner 자리에 앉는다', () {
    // 처음 관리자(owner 자리)가 나가며 partner 자리의 사람에게 관리자를 넘긴 뒤, 새 사람이 초대로 들어온 가계부.
    const handedOver = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'partner',
      roles: {'newcomer': MemberRole.editor},
      ownerSlot: MemberSlot.partner,
    );

    expect(handedOver.slotOf('partner'), MemberSlot.partner);
    expect(handedOver.slotOf('newcomer'), MemberSlot.owner);
    expect(handedOver.uidOf(MemberSlot.partner), 'partner');
    expect(handedOver.uidOf(MemberSlot.owner), 'newcomer');
    // 들어오기 전에는 owner 자리가 비어 있다.
    const alone = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'partner',
      ownerSlot: MemberSlot.partner,
    );
    expect(alone.uidOf(MemberSlot.owner), isNull);
  });

  test('나가면 초대로 들어온 사람은 그냥 나가고, 관리자는 넘기며, 혼자인 관리자는 가계부를 닫는다', () {
    expect(shared.leaveOutcomeOf('partner'), LeaveOutcome.memberLeaves);
    expect(shared.leaveOutcomeOf('owner'), LeaveOutcome.handsOver);
    expect(solo.leaveOutcomeOf('owner'), LeaveOutcome.closes);
    expect(shared.leaveOutcomeOf('stranger'), isNull);
  });

  test('관리자·구성원의 역할을 알려주고, 구성원이 아니면 null이다', () {
    expect(shared.roleOf('owner'), MemberRole.owner);
    expect(shared.roleOf('partner'), MemberRole.viewer);
    expect(shared.roleOf('stranger'), isNull);
  });

  test('보기 전용만 쓸 수 없고, 구성원 관리는 관리자만 할 수 있다', () {
    expect(MemberRole.owner.canWrite, isTrue);
    expect(MemberRole.editor.canWrite, isTrue);
    expect(MemberRole.viewer.canWrite, isFalse);
    expect(MemberRole.owner.canManageMembers, isTrue);
    expect(MemberRole.editor.canManageMembers, isFalse);
  });

  test('memberUids는 관리자를 맨 앞에 두고 모든 구성원을 담는다', () {
    expect(shared.memberUids, ['owner', 'partner']);
  });

  test('두 명이 다 차면 가득 찬 가계부다', () {
    expect(ledgerMaxMembers, 2);
    expect(solo.isFull, isFalse);
    expect(shared.isFull, isTrue);
  });

  test('초대 코드는 자리가 남은 가계부의 관리자만 만들 수 있다', () {
    expect(solo.canInvite('owner'), isTrue);
    expect(shared.canInvite('owner'), isFalse);
    expect(shared.canInvite('partner'), isFalse);
    expect(solo.canInvite('stranger'), isFalse);
  });

  test('가계부 이름은 관리자만 바꿀 수 있다 (규칙의 ownerManages)', () {
    const edited = Ledger(
      id: 'l3',
      name: '우리 가계부',
      ownerUid: 'owner',
      roles: {'partner': MemberRole.editor},
    );
    expect(edited.canRename('owner'), isTrue);
    expect(edited.canRename('partner'), isFalse);
    expect(shared.canRename('partner'), isFalse);
    expect(shared.canRename('stranger'), isFalse);
  });

  test('항목 있는 달 목록에 없는 달만 더하고, 목록을 아직 모으지 않았으면 더하지 않는다', () {
    final ledger = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {const YearMonth(2026, 10)},
    );

    expect(ledger.needsToRecord(const YearMonth(2026, 11)), isTrue);
    expect(ledger.needsToRecord(const YearMonth(2026, 10)), isFalse);
    expect(
      const Ledger(
        id: 'l2',
        name: '우리 가계부',
        ownerUid: 'me',
      ).needsToRecord(const YearMonth(2026, 11)),
      isFalse,
    );
  });

  group('프로필 사진 권한', () {
    const editorLedger = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'owner',
      roles: {'partner': MemberRole.editor},
    );

    test('관리자와 편집자는 자기 자리만 고친다', () {
      expect(editorLedger.canEditOwnProfile('owner', MemberSlot.owner), isTrue);
      expect(
        editorLedger.canEditOwnProfile('owner', MemberSlot.partner),
        isFalse,
      );
      expect(
        editorLedger.canEditOwnProfile('partner', MemberSlot.partner),
        isTrue,
      );
      expect(
        editorLedger.canEditOwnProfile('partner', MemberSlot.owner),
        isFalse,
      );
    });

    test('보기 전용도 자기 자리는 고치고, 구성원이 아닌 사람은 어느 자리도 못 고친다', () {
      // 보기 전용은 금액·항목을 못 쓰지만 자기 이름표는 자기 것이다(2026-12-08).
      expect(shared.canEditOwnProfile('partner', MemberSlot.partner), isTrue);
      expect(shared.canEditOwnProfile('partner', MemberSlot.owner), isFalse);
      for (final slot in MemberSlot.values) {
        expect(shared.canEditOwnProfile('stranger', slot), isFalse);
      }
      expect(shared.canEditOwnProfile('owner', MemberSlot.owner), isTrue);
    });

    test(
      '관리자를 넘겨받아 partner 자리에 앉은 관리자는 partner 자리, 새 편집자는 owner 자리의 사진을 바꾼다',
      () {
        const handedOver = Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner',
          roles: {'newcomer': MemberRole.editor},
          ownerSlot: MemberSlot.partner,
        );

        expect(
          handedOver.canEditOwnProfile('partner', MemberSlot.partner),
          isTrue,
        );
        expect(
          handedOver.canEditOwnProfile('partner', MemberSlot.owner),
          isFalse,
        );
        expect(
          handedOver.canEditOwnProfile('newcomer', MemberSlot.owner),
          isTrue,
        );
        expect(
          handedOver.canEditOwnProfile('newcomer', MemberSlot.partner),
          isFalse,
        );
      },
    );

    test('사진 검사는 권한, 빈 사진, 512 KiB 상한을 본다', () {
      expect(memberPhotoProblemOf(editorLedger, 'partner', bytes: 1), isNull);
      expect(
        memberPhotoProblemOf(
          editorLedger,
          'partner',
          bytes: memberPhotoMaxBytes,
        ),
        isNull,
      );
      expect(
        memberPhotoProblemOf(
          editorLedger,
          'partner',
          bytes: memberPhotoMaxBytes + 1,
        ),
        MemberPhotoProblem.tooLarge,
      );
      expect(
        memberPhotoProblemOf(editorLedger, 'partner', bytes: 0),
        MemberPhotoProblem.empty,
      );
      // 보기 전용도 자기 자리는 된다.
      expect(memberPhotoProblemOf(shared, 'partner', bytes: 1), isNull);
      expect(
        memberPhotoProblemOf(shared, 'stranger', bytes: 1),
        MemberPhotoProblem.notAllowed,
      );
    });

    test('지울 때(크기 없음)는 권한만 본다', () {
      expect(memberPhotoProblemOf(editorLedger, 'owner'), isNull);
      expect(
        memberPhotoProblemOf(shared, 'stranger'),
        MemberPhotoProblem.notAllowed,
      );
    });

    test('경로에 쓸 수 없는 모양의 uid는 관리자여도 사진을 올리지 못한다(규칙이 받지 않는다)', () {
      const slashed = Ledger(id: 'l3', name: '우리 가계부', ownerUid: 'bad/uid');

      expect(slashed.canEditOwnProfile('bad/uid', MemberSlot.owner), isTrue);
      expect(
        memberPhotoProblemOf(slashed, 'bad/uid', bytes: 1),
        MemberPhotoProblem.notAllowed,
      );
    });
  });
}
