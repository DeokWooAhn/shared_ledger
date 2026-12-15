import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/repository/installments_repository.dart';
import '../../domain/usecase/installment/plan_installment_fill_use_case.dart';

/// 보고 있는 달에 할부 회차로 채울 것. 채울 것이 없거나 채울 수 없으면 null.
/// 정하는 규칙은 `PlanInstallmentFillUseCase`다.
///
/// 그달 항목과 할부는 UseCase가 꺼낼 때만 구독한다(보기 전용이거나 채우지 않는 달에는 읽지 않는다).
/// 값이 바뀔 때만 알리므로, 홈 틀이 듣다가 [InstallmentFillNotifier.fill]로 넘긴다.
final installmentFillProvider = Provider<InstallmentFill?>((ref) {
  // 월급날 기준이면 공휴일을 받기 전의 이번 달은 하루 어긋날 수 있어 받은 뒤에 정한다.
  if (!ref.watch(todayHolidaysReadyProvider)) return null;
  return ref
      .watch(installmentUseCasesProvider)
      .planInstallmentFill(
        ledger: ref.watch(currentLedgerProvider),
        canWrite: ref.watch(myRoleProvider)?.canWrite ?? false,
        month: ref.watch(selectedMonthProvider),
        ledgerMonths: ref.watch(ledgerMonthsProvider),
        entries: () => switch (ref.watch(monthLedgerProvider)) {
          AsyncData(:final value) => value,
          _ => null,
        },
        installments: () => switch (ref.watch(installmentsProvider)) {
          AsyncData(:final value) => value,
          _ => null,
        },
        holidays: ref.watch(todayHolidaysProvider),
      );
});

/// 그달 할부 회차를 채우는 Notifier. 홈 틀이 떠 있는 동안 계속 살아 있게 autoDispose를 쓰지 않는다.
final installmentFillNotifierProvider =
    NotifierProvider<InstallmentFillNotifier, bool>(
      InstallmentFillNotifier.new,
    );

/// 보고 있는 달에 빠진 할부 회차(추가 지출)를 만든다. 상태는 채우는 중인지다.
///
/// 실패는 화면에 알리지 않는다. 오프라인이면 다음에 그달을 다시 열 때 채우고, 그동안 그 회차는 보이지 않는다.
/// 고정 지출 채우기([MonthFillNotifier])와 같은 모양이고, 둘은 서로 다른 트랜잭션으로 따로 채운다.
class InstallmentFillNotifier extends Notifier<bool> {
  // 채우는 중에 들어온 가장 최근 요청. 지금 채우기가 끝나면 이어서 채운다.
  InstallmentFill? _waiting;

  @override
  bool build() => false;

  /// [fill]의 할부로 그달 회차 항목을 만든다. 이미 있는 것은 저장소가 건너뛴다.
  ///
  /// 채우는 중에 다른 달로 옮기거나 할부를 더하면 새 요청이 온다. 그동안 [installmentFillProvider]는
  /// 다시 바뀌지 않을 수 있어서 버리지 않고, 가장 최근 요청 하나만 남겨 두었다가 끝난 뒤 채운다.
  /// 작성자는 채울 때마다 다시 읽어서, 그사이 로그인한 사람이 바뀌어도 이전 사용자로 쓰지 않는다.
  Future<void> fill(InstallmentFill fill) async {
    if (ref.read(authUserProvider).value?.uid == null) return;
    if (state) {
      _waiting = fill;
      return;
    }
    state = true;
    var next = fill;
    try {
      while (true) {
        // 로그인한 사람은 채울 때마다 다시 읽는다. 기다리던 요청을 이전 사용자의 uid로 쓰지 않는다.
        final uid = ref.read(authUserProvider).value?.uid;
        if (uid == null) break;
        await _fillOnce(next, uid);
        final waiting = _waiting;
        _waiting = null;
        if (!ref.mounted || waiting == null || waiting == next) break;
        next = waiting;
      }
    } finally {
      if (ref.mounted) state = false;
    }
  }

  Future<void> _fillOnce(InstallmentFill fill, String uid) async {
    try {
      await ref
          .read(installmentUseCasesProvider)
          .fillMonthInstallments(fill, uid: uid);
    } on InstallmentWriteException catch (e) {
      debugPrint('그달 할부 회차를 채우지 못해 다음에 다시 열 때 채움: ${e.reason}');
    } on Exception catch (e) {
      debugPrint('그달 할부 회차 채우기 실패: $e');
    }
  }
}
