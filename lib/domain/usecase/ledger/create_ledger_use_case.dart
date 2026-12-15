import '../../model/auth_user.dart';
import '../../model/ledger.dart';
import '../../model/member.dart';
import '../../model/year_month.dart';
import '../../repository/ledger_repository.dart';

/// [owner]를 관리자로 하는 가계부를 만들고 id를 돌려준다. 이름 검사는 화면의 폼이 끝낸 뒤 부른다.
///
/// 이름은 앞뒤 공백을 뺀다. 이름표의 내 이름은 [memberName](이번 로그인에서 닉네임 화면에서 정한 이름)이고,
/// 없으면 로그인 이름이다. 어느 쪽이든 [ownerMemberName]으로 자르고, 설정 탭에서 바꾼다.
/// 처음 쓸 달 [firstMonth]의 가계부를 같이 만든다(그 달만 홈·내역 탭과 달 고르기에 보인다).
/// 한 달의 시작일은 [monthStartDay]다(기본 1, 달력대로). 화면은 고를 수 있는 값만 보여서, 범위 밖이면
/// 프로그래머 오류로 [ArgumentError]를 던진다([monthStartDayProblemOf]).
class CreateLedgerUseCase {
  const CreateLedgerUseCase(this._ledgers);

  final LedgerRepository _ledgers;

  Future<String> call({
    required String name,
    required AuthUser owner,
    required YearMonth firstMonth,
    String? memberName,
    int monthStartDay = ledgerCalendarStartDay,
  }) {
    if (monthStartDayProblemOf(monthStartDay) != null) {
      throw ArgumentError.value(monthStartDay, 'monthStartDay', '1~28만 된다');
    }
    return _ledgers.create(
      name: name.trim(),
      ownerUid: owner.uid,
      ownerName: ownerMemberName(memberName ?? owner.displayName),
      firstMonth: firstMonth,
      monthStartDay: monthStartDay,
    );
  }
}
