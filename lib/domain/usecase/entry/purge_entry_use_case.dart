import '../../model/holidays.dart';
import '../../model/ledger.dart';
import '../../model/ledger_entries.dart';
import '../../model/ledger_period.dart';
import '../../model/trashed_entry.dart';
import '../../model/year_month.dart';
import '../../repository/entries_repository.dart';

/// 휴지통에 있는 [month]의 [entry]를 완전히 지운다. 지웠으면 true다. 되살릴 수 없다.
///
/// 반복 설정이 남아 있는 이번 달 이후의 고정 지출·고정 수입은 지우면 다시 만들어져서 지우지 않고 false를 돌려준다([staysInTrash]).
/// [templateIds]는 지금 있는 반복 설정 id다. 이번 달은 오늘이 든 가계부 달이다([ledgerMonthOf], 가계부의 한 달의 시작일
/// [startDay]로 정하고, 월급날 기준이면 [holidays]를 본다).
/// 온라인에서만 되고, 못 하면 [EntryWriteException]을 던진다.
class PurgeEntryUseCase {
  const PurgeEntryUseCase(this._entries, this._now);

  final EntriesRepository _entries;
  final DateTime Function() _now;

  Future<bool> call({
    required String ledgerId,
    required YearMonth month,
    required LedgerEntry entry,
    required Set<String> templateIds,
    required String uid,
    int startDay = ledgerCalendarStartDay,
    Holidays holidays = const Holidays(),
  }) async {
    if (staysInTrash(
      entry,
      month: month,
      thisMonth: ledgerMonthOf(_now(), startDay, holidays: holidays),
      templateIds: templateIds,
    )) {
      return false;
    }
    await _entries.purge(
      ledgerId: ledgerId,
      month: month,
      kind: entry.kind,
      id: entry.id,
      uid: uid,
    );
    return true;
  }
}
