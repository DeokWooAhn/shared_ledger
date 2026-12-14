import '../../repository/ledger_repository.dart';
import '../../repository/settings_repository.dart';
import 'create_invite_use_case.dart';
import 'create_ledger_use_case.dart';
import 'join_ledger_use_case.dart';
import 'leave_ledger_use_case.dart';
import 'rename_ledger_use_case.dart';
import 'select_current_ledger_use_case.dart';
import 'watch_my_ledgers_use_case.dart';

/// 가계부 UseCase 묶음. 가계부 공급자, 가계부 시작 화면, 초대·이름 바꾸기 시트, 설정 탭의 가계부 나가기가 읽는다.
class LedgerUseCases {
  /// [settings]는 참여한 뒤 내 이름표 이름을 바꾸는 데 쓴다.
  /// [wait]는 참여를 다시 시도하기 전에 기다리는 함수다. 테스트가 시간을 쓰지 않게 바꿔 넣는다.
  LedgerUseCases(
    LedgerRepository ledgers,
    SettingsRepository settings, {
    Future<void> Function(Duration)? wait,
  }) : watchMyLedgers = WatchMyLedgersUseCase(ledgers),
       selectCurrentLedger = const SelectCurrentLedgerUseCase(),
       createLedger = CreateLedgerUseCase(ledgers),
       joinLedger = JoinLedgerUseCase(ledgers, settings, wait: wait),
       createInvite = CreateInviteUseCase(ledgers),
       renameLedger = RenameLedgerUseCase(ledgers),
       leaveLedger = LeaveLedgerUseCase(ledgers);

  final WatchMyLedgersUseCase watchMyLedgers;
  final SelectCurrentLedgerUseCase selectCurrentLedger;
  final CreateLedgerUseCase createLedger;
  final JoinLedgerUseCase joinLedger;
  final CreateInviteUseCase createInvite;
  final RenameLedgerUseCase renameLedger;
  final LeaveLedgerUseCase leaveLedger;
}
