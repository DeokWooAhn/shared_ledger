import '../../model/ledger.dart';
import '../../model/month_ledger.dart';
import '../../model/year_month.dart';

/// 보고 있는 달에서 예정일이 되어 저절로 완료할 것.
class AutoSettle {
  AutoSettle({
    required this.ledgerId,
    required this.month,
    required List<AutoSettleTarget> targets,
  }) : targets = List.unmodifiable(targets);

  final String ledgerId;
  final YearMonth month;

  /// 저절로 완료할 고정 지출·고정 수입(종류와 id). 밖에서 고칠 수 없다.
  ///
  /// 이 값은 공급자가 내놓고 `==`로 견줘서, 밖에서 고치면 요청과 [hashCode]가 같이 바뀐다.
  final List<AutoSettleTarget> targets;

  @override
  bool operator ==(Object other) =>
      other is AutoSettle &&
      other.ledgerId == ledgerId &&
      other.month == month &&
      _sameTargets(other.targets, targets);

  @override
  int get hashCode => Object.hash(ledgerId, month, Object.hashAll(targets));

  static bool _sameTargets(List<AutoSettleTarget> a, List<AutoSettleTarget> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 보고 있는 [month]에서 예정일이 되어 저절로 완료할 것을 정한다([autoSettleTargets]). 없거나 할 수 없으면 null.
///
/// 보기 전용이면(규칙이 막는다), 가계부가 없으면, 홈·내역 탭이 오가지 않는 달이면([ledgerMonths]에 없는 달),
/// 그달 항목을 아직 받지 못했으면 null이다. 반복 설정으로 채우기(`PlanMonthFillUseCase`)와 달리 지난 달도 본다.
/// 앞으로의 달은 예정일이 아직 오지 않아 대상이 없다. 오늘은 생성자의 시간으로 정한다.
///
/// 그달 항목([entries])은 앞의 조건을 지난 뒤에만 꺼낸다. 공급자가 그때만 구독하게 하려는 것이다.
class PlanAutoSettleUseCase {
  const PlanAutoSettleUseCase(this._now);

  final DateTime Function() _now;

  AutoSettle? call({
    required Ledger? ledger,
    required bool canWrite,
    required YearMonth month,
    required List<YearMonth>? ledgerMonths,
    required MonthLedger? Function() entries,
  }) {
    if (!canWrite || ledger == null) return null;
    // 보기만 하는 달(달력으로 지나가는 달)은 건드리지 않는다. 목록을 아직 모으지 않은 가계부(null)는 채우기처럼 본다.
    if (ledgerMonths != null && !ledgerMonths.contains(month)) return null;
    final got = entries();
    if (got == null) return null;
    final targets = autoSettleTargets(got, _now());
    if (targets.isEmpty) return null;
    return AutoSettle(
      ledgerId: ledger.id,
      month: month,
      targets: [for (final entry in targets) (kind: entry.kind, id: entry.id)],
    );
  }
}
