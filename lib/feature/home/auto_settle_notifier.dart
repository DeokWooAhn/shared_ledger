import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/repository/entries_repository.dart';
import '../../domain/usecase/month/plan_auto_settle_use_case.dart';

/// 보고 있는 달에서 예정일이 되어 저절로 완료할 고정 지출·고정 수입. 없거나 할 수 없으면 null.
/// 정하는 규칙은 `PlanAutoSettleUseCase`다.
///
/// 그달 항목은 UseCase가 꺼낼 때만 구독한다(보기 전용이거나 오가지 않는 달에는 읽지 않는다).
/// 값이 바뀔 때만 알리므로, 홈 틀이 홈·내역 탭에서 듣다가 [AutoSettleNotifier.settle]로 넘긴다.
/// 오늘은 계산할 때마다 읽는다. 앱이 다시 앞으로 오면 홈 틀이 이 공급자를 다시 계산하게 한다.
final autoSettleProvider = Provider<AutoSettle?>(
  (ref) => ref
      .watch(monthUseCasesProvider)
      .planAutoSettle(
        ledger: ref.watch(currentLedgerProvider),
        canWrite: ref.watch(myRoleProvider)?.canWrite ?? false,
        month: ref.watch(selectedMonthProvider),
        ledgerMonths: ref.watch(ledgerMonthsProvider),
        entries: () => switch (ref.watch(monthLedgerProvider)) {
          AsyncData(:final value) => value,
          AsyncLoading() || AsyncError() => null,
        },
      ),
);

/// 예정일이 된 항목을 저절로 완료하는 Notifier. 홈 틀이 떠 있는 동안 계속 살아 있게 autoDispose를 쓰지 않는다.
final autoSettleNotifierProvider = NotifierProvider<AutoSettleNotifier, bool>(
  AutoSettleNotifier.new,
);

/// 보고 있는 달에서 예정일이 된 고정 지출·고정 수입을 저절로 완료한다(2026-12-11). 상태는 완료하는 중인지다.
///
/// 실패는 화면에 알리지 않는다. 오프라인이면 다음에 그달을 다시 열거나 앱으로 돌아올 때 완료한다. 변경 기록은 남기지 않는다.
/// 완료한 항목은 그달 구독([monthLedgerProvider])으로 홈·내역 탭에 들어온다.
/// 반복 설정으로 채우기(`MonthFillNotifier`)와 같은 모양이고, 둘은 서로 다른 트랜잭션으로 따로 쓴다.
class AutoSettleNotifier extends Notifier<bool> {
  // 완료하는 중에 들어온 가장 최근 요청과, 이어서 해도 되는지 그때 다시 묻는 함수. 지금 것이 끝나면 이어서 한다.
  ({AutoSettle request, bool Function() canRun})? _waiting;

  @override
  bool build() => false;

  /// [request]의 항목을 예정일로 완료한다. 그사이 완료했거나 이미 자동 완료한 것은 저장소가 건너뛴다.
  ///
  /// 완료하는 중에 다른 달로 옮기거나 항목이 바뀌면 새 요청이 온다. 그동안 [autoSettleProvider]는
  /// 다시 바뀌지 않을 수 있어서 버리지 않고, 가장 최근 요청 하나만 남겨 두었다가 끝난 뒤 한다.
  /// 고친 사람은 할 때마다 다시 읽어서, 그사이 로그인한 사람이 바뀌어도 이전 사용자로 쓰지 않는다.
  ///
  /// [canRun]은 남겨 둔 요청을 이어서 하기 직전에 다시 묻는다(홈 틀은 앱이 앞에 있고 홈·내역 탭인지 본다).
  /// 기다리는 사이 앱을 내렸거나 다른 탭으로 옮겼으면 하지 않고, 다시 돌아올 때 홈 틀이 새로 부른다.
  Future<void> settle(AutoSettle request, {bool Function()? canRun}) async {
    if (ref.read(authUserProvider).value?.uid == null) return;
    if (state) {
      _waiting = (request: request, canRun: canRun ?? () => true);
      return;
    }
    state = true;
    var next = request;
    try {
      while (true) {
        final uid = ref.read(authUserProvider).value?.uid;
        if (uid == null) break;
        final done = await _settleOnce(next, uid);
        final waiting = _waiting;
        _waiting = null;
        // 같은 요청이 다시 왔어도 이번 것이 실패했으면 버리지 않고 한 번 더 한다(오프라인 중에 앱으로 돌아온 경우).
        if (!ref.mounted ||
            waiting == null ||
            (waiting.request == next && done) ||
            !waiting.canRun()) {
          break;
        }
        next = waiting.request;
      }
    } finally {
      if (ref.mounted) state = false;
    }
  }

  // 해냈으면 true. 금액·제목은 로그에 남기지 않는다.
  Future<bool> _settleOnce(AutoSettle request, String uid) async {
    try {
      await ref.read(monthUseCasesProvider).autoSettle(request, uid: uid);
      return true;
    } on EntryWriteException catch (e) {
      debugPrint('예정일이 된 항목을 자동 완료하지 못해 다음에 다시 열 때 함: ${e.reason}');
    } on Exception catch (e) {
      debugPrint('예정일 자동 완료 실패: $e');
    }
    return false;
  }
}
