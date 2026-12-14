import '../../repository/entries_repository.dart';
import 'plan_auto_settle_use_case.dart';

/// [request]의 고정 지출·고정 수입을 예정일이 되어 저절로 완료하고 완료한 개수를 돌려준다. 고친 사람은 [uid]다.
///
/// 오늘은 생성자의 시간으로 정해 저장소가 다시 확인하게 넘긴다. 그사이 완료했거나 이미 자동 완료한 것은 저장소가 건너뛴다.
/// 변경 기록은 남기지 않는다. 온라인에서만 되고, 연결이 없으면 [EntryWriteException]을 던진다.
class AutoSettleUseCase {
  const AutoSettleUseCase(this._entries, this._now);

  final EntriesRepository _entries;
  final DateTime Function() _now;

  Future<int> call(AutoSettle request, {required String uid}) =>
      _entries.autoSettle(
        ledgerId: request.ledgerId,
        month: request.month,
        targets: request.targets,
        today: _now(),
        uid: uid,
      );
}
