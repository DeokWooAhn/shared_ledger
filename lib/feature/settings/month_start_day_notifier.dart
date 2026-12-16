import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/repository/settings_repository.dart';

/// 가계부 시작일을 바꾸지 못한 이유. 시트 안에 바로 보여 준다.
enum MonthStartDayFailure {
  /// 설정은 온라인에서만 바꾼다. 아무것도 바뀌지 않았다.
  offline,

  /// 그사이 가계부가 없어졌다.
  gone,
  save,
}

/// 가계부 시작일 시트 상태. 문구는 넣지 않는다.
@immutable
class MonthStartDayState {
  const MonthStartDayState({
    this.saving = false,
    this.failure,
    this.done = false,
  });

  final bool saving;

  /// 저장하지 못한 이유. 다시 저장하면 지운다.
  final MonthStartDayFailure? failure;

  /// 저장을 마쳤다. 시트가 닫힌다.
  final bool done;

  /// 저장 중이거나 이미 끝나 닫히는 중이다. 버튼을 막는다.
  bool get busy => saving || done;

  @override
  bool operator ==(Object other) =>
      other is MonthStartDayState &&
      other.saving == saving &&
      other.failure == failure &&
      other.done == done;

  @override
  int get hashCode => Object.hash(saving, failure, done);
}

final monthStartDayNotifierProvider =
    NotifierProvider.autoDispose<MonthStartDayNotifier, MonthStartDayState>(
      MonthStartDayNotifier.new,
    );

/// 가계부 시작일 시트의 Notifier. 가계부의 한 달의 시작일을 바꾼다(2026-12-15). 관리자만, 온라인에서만 된다.
///
/// 이미 적은 날짜는 옮기지 않고, 이번 달·다음 달의 지급 전·받기 전 고정 항목(자동 완료한 것 제외)의 예정일만
/// 새 기준으로 다시 정한다(`SetMonthStartDayUseCase`). 시작일과 예정일은 한 트랜잭션이라 실패하면 아무것도 바뀌지 않는다.
/// 바꾼 값은 구독 중인 가계부로 모든 탭에 바로 보인다.
class MonthStartDayNotifier extends Notifier<MonthStartDayState> {
  @override
  MonthStartDayState build() => const MonthStartDayState();

  /// 한 달의 시작일을 [startDay](1이면 달력대로, 2~28이면 월급날부터)로 바꾸고 이번 달·다음 달 예정일을 같은 트랜잭션에서
  /// 다시 정한다. 실패하면 시작일도 예정일도 그대로라 다시 저장하면 된다.
  /// 지금 값과 같으면 가계부는 쓰지 않고 예정일 다시 정하기만 한다. 관리자가 아니면 아무것도 하지 않는다(시트를 열 수 없다).
  Future<void> save(int startDay) async {
    final uid = ref.read(authUserProvider).value?.uid;
    final ledger = ref.read(currentLedgerProvider);
    if (state.busy || uid == null || ledger == null) return;
    if (!ledger.canChangeMonthStartDay(uid)) return;
    state = const MonthStartDayState(saving: true);
    // 저장 중에 시트를 닫아도 이 Notifier를 버리지 않는다. 다시 열면 같은 Notifier라 저장 중으로 보이고 두 번째 저장을
    // 막는다(두 저장이 겹치면 한쪽 시작일로 정한 예정일과 다른 쪽 시작일이 남을 수 있다). 끝나면 놓아준다.
    final keepAlive = ref.keepAlive();
    // 아무도 듣지 않는 공급자는 멈춰 있어 값을 기다리면 끝나지 않는다. 받는 동안 직접 듣는다.
    final templates = ref.listen(templatesProvider.future, (_, _) {});
    try {
      final problem = await ref
          .read(monthUseCasesProvider)
          .setMonthStartDay(
            ledger: ledger,
            startDay: startDay,
            uid: uid,
            templates: templates.read,
          );
      if (!ref.mounted) return;
      state = problem == null
          ? const MonthStartDayState(done: true)
          : const MonthStartDayState(failure: MonthStartDayFailure.save);
    } on SettingsWriteException catch (e) {
      if (!ref.mounted) return;
      state = MonthStartDayState(
        failure: switch (e.reason) {
          SettingsWriteFailure.offline => MonthStartDayFailure.offline,
          SettingsWriteFailure.notFound => MonthStartDayFailure.gone,
        },
      );
    } on Exception catch (e) {
      debugPrint('가계부 시작일 바꾸기 실패: $e');
      if (!ref.mounted) return;
      state = const MonthStartDayState(failure: MonthStartDayFailure.save);
    } finally {
      templates.close();
      keepAlive.close();
    }
  }
}
