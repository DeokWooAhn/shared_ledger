import '../../model/auth_user.dart';
import '../../model/ledger.dart';
import '../../model/member.dart';
import '../../model/product_event.dart';
import '../../model/year_month.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/product_events_repository.dart';

/// 가계부 만들기([CreateLedgerUseCase])의 결과.
sealed class CreateLedgerResult {
  const CreateLedgerResult();
}

/// 가계부를 만들었다. [id]는 새 가계부 id다.
final class LedgerCreated extends CreateLedgerResult {
  const LedgerCreated(this.id);

  final String id;

  @override
  bool operator ==(Object other) => other is LedgerCreated && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'LedgerCreated($id)';
}

/// 한 달의 시작일이 범위 밖이라 만들지 않았다([monthStartDayProblemOf]).
final class LedgerCreateRejected extends CreateLedgerResult {
  const LedgerCreateRejected(this.problem);

  final MonthStartDayProblem problem;

  @override
  bool operator ==(Object other) =>
      other is LedgerCreateRejected && other.problem == problem;

  @override
  int get hashCode => problem.hashCode;

  @override
  String toString() => 'LedgerCreateRejected($problem)';
}

/// [owner]를 관리자로 하는 가계부를 만들고 결과를 돌려준다. 이름 검사는 화면의 폼이 끝낸 뒤 부른다.
///
/// 이름은 앞뒤 공백을 뺀다. 이름표의 내 이름은 [memberName](이번 로그인에서 닉네임 화면에서 정한 이름)이고,
/// 없으면 로그인 이름이다. 어느 쪽이든 [ownerMemberName]으로 자르고, 설정 탭에서 바꾼다.
/// 처음 쓸 달 [firstMonth]의 가계부를 같이 만든다(그 달만 홈·내역 탭과 달 고르기에 보인다).
/// 한 달의 시작일은 [monthStartDay]다(기본 1, 달력대로). 범위 밖이면 저장소를 부르지 않고 그 문제를
/// [LedgerCreateRejected]로 돌려준다([monthStartDayProblemOf]). 만들면 [LedgerCreated]이고, 저장소의 실패는 그대로 던진다.
class CreateLedgerUseCase {
  const CreateLedgerUseCase(this._ledgers, this._events);

  final LedgerRepository _ledgers;
  final ProductEventsRepository _events;

  Future<CreateLedgerResult> call({
    required String name,
    required AuthUser owner,
    required YearMonth firstMonth,
    String? memberName,
    int monthStartDay = ledgerCalendarStartDay,
  }) async {
    final problem = monthStartDayProblemOf(monthStartDay);
    if (problem != null) return LedgerCreateRejected(problem);
    final id = await _ledgers.create(
      name: name.trim(),
      ownerUid: owner.uid,
      ownerName: ownerMemberName(memberName ?? owner.displayName),
      firstMonth: firstMonth,
      monthStartDay: monthStartDay,
    );
    _events.log(const LedgerCreatedEvent());
    return LedgerCreated(id);
  }
}
