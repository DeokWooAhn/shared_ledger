import '../../model/invite.dart';
import '../../model/ledger.dart';
import '../../model/product_event.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/product_events_repository.dart';

/// [ledgerId]에 [role]로 들어올 사람을 위한 초대 코드를 만든다. 관리자([createdBy])만 할 수 있다.
class CreateInviteUseCase {
  const CreateInviteUseCase(this._ledgers, this._events);

  final LedgerRepository _ledgers;
  final ProductEventsRepository _events;

  Future<Invite> call({
    required String ledgerId,
    required MemberRole role,
    required String createdBy,
  }) async {
    final invite = await _ledgers.createInvite(
      ledgerId: ledgerId,
      role: role,
      createdBy: createdBy,
    );
    _events.log(const InviteCreated());
    return invite;
  }
}
