import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';

void main() {
  test('내 이름표 이름은 로그인 이름의 앞뒤 공백을 빼고 10자까지, 없으면 나', () {
    expect(ownerMemberName(' 하늘 '), '하늘');
    expect(ownerMemberName('가나다라마바사아자차카'), '가나다라마바사아자차');
    expect(ownerMemberName('가나다라마바사아자 차카'), '가나다라마바사아자');
    expect(ownerMemberName(null), '나');
    expect(ownerMemberName('   '), '나');
  });

  test('닉네임 칸에 미리 채울 이름은 내 이름표 이름과 같게 자르고, 없으면 비운다', () {
    expect(suggestedNickname(' 하늘 '), '하늘');
    expect(suggestedNickname('가나다라마바사아자차카'), '가나다라마바사아자차');
    expect(suggestedNickname('가나다라마바사아자 차카'), '가나다라마바사아자');
    // '나'로 채우지 않는다.
    expect(suggestedNickname(null), '');
    expect(suggestedNickname('   '), '');
  });

  test('미리 채울 이름은 저장 검사처럼 UTF-16 단위로 10까지 자르고, 이모지를 반으로 가르지 않는다', () {
    // 이모지 하나는 UTF-16 두 단위다. 6개(12단위)면 5개만 남는다.
    expect(suggestedNickname('😀' * 6), '😀' * 5);
    // 9단위 뒤의 이모지는 반만 들어갈 수 없어 통째로 뺀다.
    expect(suggestedNickname('가나다라마바사아자😀차'), '가나다라마바사아자');
    expect(suggestedNickname('하늘😀바다😀구름😀별'), '하늘😀바다😀구름');
    for (final name in [
      '😀' * 6,
      '가나다라마바사아자😀차',
      '하늘😀바다😀구름😀별',
      '가나다라마바사아자차카',
    ]) {
      final suggested = suggestedNickname(name);
      expect(
        nameProblemOf(suggested, maxLength: memberNameMaxLength),
        isNull,
        reason: '$name → $suggested',
      );
      // 짝을 잃은 서로게이트(U+D800~U+DFFF)가 남지 않는다.
      expect(
        suggested.runes.where((rune) => rune >= 0xD800 && rune <= 0xDFFF),
        isEmpty,
      );
    }
  });

  test('두 사람을 나란히 보여 줄 때는 내 자리를 앞에 둔다', () {
    expect(slotsMineFirst(MemberSlot.owner), [
      MemberSlot.owner,
      MemberSlot.partner,
    ]);
    expect(slotsMineFirst(MemberSlot.partner), [
      MemberSlot.partner,
      MemberSlot.owner,
    ]);
    // 내 자리를 모르면(구성원이 아님) 관리자 자리부터.
    expect(slotsMineFirst(null), [MemberSlot.owner, MemberSlot.partner]);
  });

  test('내 자리를 앞에 둔 목록은 바꿀 수 없다', () {
    for (final mine in [...MemberSlot.values, null]) {
      expect(() => slotsMineFirst(mine).clear(), throwsUnsupportedError);
    }
  });

  test('동그라미에는 이름의 첫 글자를 보여준다', () {
    expect(const Member(slot: MemberSlot.owner, name: ' 하늘').initial, '하');
    expect(const Member(slot: MemberSlot.partner, name: '😀바다').initial, '😀');
  });

  test('이름표를 받지 못했으면 역할 이름(관리자·상대)으로 만든다', () {
    const sky = Member(slot: MemberSlot.owner, name: '하늘');

    expect(memberIn(const [sky], MemberSlot.owner), sky);
    expect(
      memberIn(const [sky], MemberSlot.partner),
      const Member(slot: MemberSlot.partner, name: '상대'),
    );
    expect(
      memberIn(const [], MemberSlot.owner),
      const Member(slot: MemberSlot.owner, name: '관리자'),
    );
  });

  group('프로필 사진', () {
    const photo = MemberPhoto(
      ledgerId: 'l1',
      uid: 'sky',
      revision: '0123456789abcdef0123456789abcdef',
    );

    test('사진 포인터가 다르면 다른 이름표로 본다(새 사진을 다시 그린다)', () {
      const withPhoto = Member(
        slot: MemberSlot.owner,
        name: '하늘',
        photo: photo,
      );
      const other = MemberPhoto(
        ledgerId: 'l1',
        uid: 'sky',
        revision: 'fedcba9876543210fedcba9876543210',
      );

      expect(
        withPhoto,
        const Member(slot: MemberSlot.owner, name: '하늘', photo: photo),
      );
      expect(
        withPhoto,
        isNot(const Member(slot: MemberSlot.owner, name: '하늘')),
      );
      expect(
        withPhoto,
        isNot(const Member(slot: MemberSlot.owner, name: '하늘', photo: other)),
      );
      expect(
        withPhoto.hashCode,
        const Member(slot: MemberSlot.owner, name: '하늘', photo: photo).hashCode,
      );
    });

    test('같은 사진이라도 다른 가계부의 포인터면 다른 값이다', () {
      expect(
        photo,
        isNot(
          const MemberPhoto(
            ledgerId: 'l2',
            uid: 'sky',
            revision: '0123456789abcdef0123456789abcdef',
          ),
        ),
      );
    });

    test('사진이 없는 이름표와 사진이 있는 이름표 모두 이름 첫 글자를 갖고 있다', () {
      expect(const Member(slot: MemberSlot.owner, name: '하늘').photo, isNull);
      expect(
        const Member(slot: MemberSlot.owner, name: '하늘', photo: photo).initial,
        '하',
      );
    });

    test('revision은 32자리 소문자 16진수만, uid는 경로에 쓸 수 있는 모양만 받는다', () {
      expect(
        memberPhotoRevisionPattern.hasMatch('0123456789abcdef0123456789abcdef'),
        isTrue,
      );
      expect(memberPhotoRevisionPattern.hasMatch('A' * 32), isFalse);
      expect(memberPhotoRevisionPattern.hasMatch('a' * 31), isFalse);
      expect(memberPhotoRevisionPattern.hasMatch('a' * 33), isFalse);
      expect(memberPhotoUidPattern.hasMatch('Sky_1-a'), isTrue);
      expect(memberPhotoUidPattern.hasMatch('a' * 128), isTrue);
      expect(memberPhotoUidPattern.hasMatch('a' * 129), isFalse);
      expect(memberPhotoUidPattern.hasMatch('sky/other'), isFalse);
      expect(memberPhotoUidPattern.hasMatch(''), isFalse);
    });
  });

  group('상대를 부르는 말', () {
    test('닉네임에 님을 붙이고, 이미 님으로 끝나면 그대로 둔다', () {
      expect(partnerCallName('하늘'), '하늘님');
      expect(partnerSubject('하늘'), '하늘님이');
      expect(partnerSubject('바다'), '바다님이');
      expect(partnerSubject('달님'), '달님이');
    });

    test('이름을 모르거나 기본값이면 상대라고 부른다', () {
      for (final name in [null, '', ' ', defaultPartnerName]) {
        expect(partnerCallName(name), '상대');
        expect(partnerSubject(name), '상대가');
      }
    });
  });
}
