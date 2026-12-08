import '../../model/ledger.dart';
import '../../model/member.dart';
import '../../repository/member_photo_repository.dart';

/// [uid]의 이름표 사진을 지운다. 관리자·편집자가 자기 자리에서만 지우고 온라인에서만 된다.
///
/// 내 자리가 아니거나 보기 전용이면 쓰지 않고 [MemberPhotoProblem.notAllowed]를 돌려준다([memberPhotoProblemOf]).
/// 이미 사진이 없으면 저장소가 아무것도 쓰지 않는다. 쓰지 못하면 [MemberPhotoWriteException]을 던진다.
class RemoveMemberPhotoUseCase {
  const RemoveMemberPhotoUseCase(this._photos);

  final MemberPhotoRepository _photos;

  Future<MemberPhotoProblem?> call({
    required Ledger ledger,
    required String uid,
  }) async {
    final problem = memberPhotoProblemOf(ledger, uid);
    if (problem != null) return problem;
    final slot = ledger.slotOf(uid);
    if (slot == null) return MemberPhotoProblem.notAllowed;
    await _photos.remove(ledgerId: ledger.id, slot: slot, uid: uid);
    return null;
  }
}
