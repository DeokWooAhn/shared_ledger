import 'dart:math';

import 'ledger.dart';

/// 초대 코드를 쓸 수 있는 기간. `firestore.rules`는 만든 때부터 7일 이내만 받는다.
const inviteValidity = Duration(days: 7);

/// 초대 코드 길이. 규칙은 영문·숫자 8~32자를 받는다.
const inviteCodeLength = 10;

/// 초대 코드에 쓰는 글자. 서로 헷갈리는 0·O, 1·I·L은 뺐다.
const inviteCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// 가계부에 들어올 사람에게 주는 초대 코드.
class Invite {
  const Invite({
    required this.code,
    required this.ledgerId,
    required this.role,
    required this.expiresAt,
  });

  final String code;
  final String ledgerId;

  /// 들어오면 받을 역할. 편집자나 보기 전용이다.
  final MemberRole role;
  final DateTime expiresAt;

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);
}

/// 추측하기 어려운 초대 코드를 만든다. 실제 앱에서는 [Random.secure]를 넘긴다.
String generateInviteCode(Random random) => String.fromCharCodes([
  for (var i = 0; i < inviteCodeLength; i++)
    inviteCodeAlphabet.codeUnitAt(random.nextInt(inviteCodeAlphabet.length)),
]);

/// 사람이 입력한 초대 코드를 정리한다. 공백·하이픈을 빼고 대문자로 바꾼다.
String normalizeInviteCode(String input) =>
    input.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

/// 정리한 코드가 초대 코드 모양인지. 아니면 서버에 묻지 않고 바로 안내한다.
bool isInviteCodeShaped(String code) =>
    RegExp(r'^[A-Z0-9]{8,32}$').hasMatch(code);

/// 초대 링크의 도메인. Firebase Hosting의 기본 주소다.
///
/// 기본 카메라로 비추면 앱이 있으면 앱이 열리고(App Links·Universal Links), 없으면 이 주소의 안내 페이지가 열린다.
/// 앱과 도메인을 묶는 파일은 `public/.well-known/`에 있고, 바꾸면 그 파일들도 같이 바꾼다.
const inviteLinkHost = 'simple-shared-ledger.web.app';

/// 초대 링크의 경로 앞부분. 앱 안의 경로(`Routes.invite`)와 같은 모양이라 들어온 링크를 그대로 받는다.
const invitePathPrefix = '/invite/';

/// [code]로 들어오는 초대 링크. QR에 담고, 사람이 눌러도 되는 주소다.
String inviteLink(String code) =>
    'https://$inviteLinkHost$invitePathPrefix$code';

/// 경로에서 초대 코드를 꺼낸다. `/invite/<코드>`가 아니거나 코드 모양이 아니면 null이다.
///
/// 앱으로 들어온 링크(`Routes.invite`)와 QR에서 읽은 주소가 같은 함수를 쓴다.
String? inviteCodeInPath(String path) {
  if (!path.startsWith(invitePathPrefix)) return null;
  final code = normalizeInviteCode(path.substring(invitePathPrefix.length));
  return isInviteCodeShaped(code) ? code : null;
}

/// QR에서 읽은 글자에서 초대 코드를 꺼낸다. 초대 코드 모양이 아니면 null이다.
///
/// 카메라는 아무 QR이나 읽으므로, 읽자마자 이것으로 걸러 엉뚱한 글자로 서버에 묻지 않는다.
/// 우리가 만든 QR에는 초대 링크가 담기지만([inviteLink]), 코드 글자만 적힌 QR도 그대로 받는다.
String? inviteCodeFromScan(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri != null && uri.host == inviteLinkHost) {
    return inviteCodeInPath(uri.path);
  }
  final code = normalizeInviteCode(raw);
  return isInviteCodeShaped(code) ? code : null;
}

/// 초대 코드 입력란 아래에 보여 줄 문제. 입력 검사와 참여 실패를 한곳에서 다룬다.
enum InviteCodeProblem {
  empty,
  malformed,

  /// 코드가 없거나 관리자가 지웠다.
  notFound,
  expired,

  /// 두 명이 다 찼거나 가계부가 없어졌다.
  unavailable,
}

/// 입력한 초대 코드를 서버에 묻기 전에 검사한다. 문제가 없으면 null.
InviteCodeProblem? inviteCodeProblemOf(String input) {
  final code = normalizeInviteCode(input);
  if (code.isEmpty) return InviteCodeProblem.empty;
  if (!isInviteCodeShaped(code)) return InviteCodeProblem.malformed;
  return null;
}
