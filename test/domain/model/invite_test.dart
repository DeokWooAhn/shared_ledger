import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/invite.dart';
import 'package:shared_ledger/domain/model/ledger.dart';

void main() {
  test('초대 코드는 헷갈리는 글자 없이 10자이고, 보안 규칙이 받는 모양이다', () {
    final random = Random(1);
    for (var i = 0; i < 200; i++) {
      final code = generateInviteCode(random);
      expect(code, hasLength(inviteCodeLength));
      expect(code, matches(RegExp(r'^[A-Za-z0-9]{8,32}$')));
      expect(code, isNot(matches(RegExp('[01OIL]'))));
      expect(isInviteCodeShaped(code), isTrue);
    }
  });

  test('입력한 초대 코드는 공백·하이픈을 빼고 대문자로 맞춘다', () {
    expect(normalizeInviteCode(' abcd-efgh 23 '), 'ABCDEFGH23');
    expect(normalizeInviteCode(''), '');
  });

  test('초대 코드 모양이 아니면 서버에 묻지 않는다', () {
    expect(isInviteCodeShaped('ABCDEFGH23'), isTrue);
    expect(isInviteCodeShaped('ABC'), isFalse);
    expect(isInviteCodeShaped('ABCD/EFGH23'), isFalse);
    expect(isInviteCodeShaped('가나다라마바사아'), isFalse);
  });

  group('초대 링크', () {
    test('코드로 링크를 만들고, 경로에서 코드를 도로 꺼낸다', () {
      expect(
        inviteLink('ABCDEFGH23'),
        'https://simple-shared-ledger.web.app/invite/ABCDEFGH23',
      );
      expect(inviteCodeInPath('/invite/ABCDEFGH23'), 'ABCDEFGH23');
      // 손으로 친 주소도 손으로 적은 코드처럼 정리해서 본다.
      expect(inviteCodeInPath('/invite/abcd-efgh23'), 'ABCDEFGH23');
    });

    test('초대 링크가 아닌 경로는 걸러서 입장 화면으로 보내지 않는다', () {
      expect(inviteCodeInPath('/invite/ABC'), isNull);
      expect(inviteCodeInPath('/invite/'), isNull);
      expect(inviteCodeInPath('/'), isNull);
      expect(inviteCodeInPath('/settings'), isNull);
      // 코드가 더 붙어 있으면 그 자리의 코드가 아니다.
      expect(inviteCodeInPath('/invite/ABCDEFGH23/extra'), isNull);
    });
  });

  group('QR에서 읽은 글자', () {
    test('우리 초대 링크면 그 안의 코드를 꺼낸다', () {
      expect(
        inviteCodeFromScan(
          'https://simple-shared-ledger.web.app/invite/ABCDEFGH23',
        ),
        'ABCDEFGH23',
      );
      // 남의 주소에 같은 경로가 있어도 받지 않는다.
      expect(
        inviteCodeFromScan('https://example.com/invite/ABCDEFGH23'),
        isNull,
      );
      // 우리 주소라도 초대 링크가 아니면 null이다.
      expect(
        inviteCodeFromScan('https://simple-shared-ledger.web.app/'),
        isNull,
      );
    });

    test('초대 코드만 꺼내고, 다른 QR은 걸러서 서버에 묻지 않는다', () {
      expect(inviteCodeFromScan('ABCDEFGH23'), 'ABCDEFGH23');
      // 우리가 만든 QR은 코드 글자 그대로지만, 손으로 적을 때처럼 정리해서 본다.
      expect(inviteCodeFromScan(' abcd-efgh 23 '), 'ABCDEFGH23');
      // 아무 QR이나 읽히므로 초대 코드가 아니면 null이다.
      expect(inviteCodeFromScan('https://example.com'), isNull);
      expect(inviteCodeFromScan('ABC'), isNull);
      expect(inviteCodeFromScan(''), isNull);
      expect(inviteCodeFromScan('가나다라마바사아'), isNull);
    });
  });

  group('초대 코드 입력 검사', () {
    test('비었거나 모양이 다르면 문제를 돌려주고, 공백·하이픈·소문자는 정리해서 본다', () {
      expect(inviteCodeProblemOf(''), InviteCodeProblem.empty);
      expect(inviteCodeProblemOf('   '), InviteCodeProblem.empty);
      expect(inviteCodeProblemOf('abc'), InviteCodeProblem.malformed);
      expect(inviteCodeProblemOf('ABCDEFGH23'), isNull);
      expect(inviteCodeProblemOf(' abcd-efgh 23 '), isNull);
    });
  });

  test('유효기간이 지나면 만료다', () {
    final invite = Invite(
      code: 'ABCDEFGH23',
      ledgerId: 'l1',
      role: MemberRole.editor,
      expiresAt: DateTime(2026, 10, 28, 12),
    );
    expect(invite.isExpiredAt(DateTime(2026, 10, 28, 11, 59)), isFalse);
    expect(invite.isExpiredAt(DateTime(2026, 10, 28, 12)), isTrue);
  });
}
