import 'dart:typed_data';

import '../../model/ledger.dart';
import '../../model/member.dart';
import '../../repository/member_photo_repository.dart';

/// [uid]의 이름표 사진을 [png]로 바꾼다. 관리자·편집자가 자기 자리에서만 바꾸고 온라인에서만 된다.
///
/// 내 자리가 아니거나 보기 전용이거나 사진이 비었거나 [memberPhotoMaxBytes]보다 크면 쓰지 않고 그 문제를 돌려준다
/// ([memberPhotoProblemOf]). 쓰지 못하면 [MemberPhotoWriteException]을 던진다.
class SaveMemberPhotoUseCase {
  const SaveMemberPhotoUseCase(this._photos);

  final MemberPhotoRepository _photos;

  Future<MemberPhotoProblem?> call({
    required Ledger ledger,
    required String uid,
    required Uint8List png,
  }) async {
    final problem = memberPhotoProblemOf(ledger, uid, bytes: png.length);
    if (problem != null) return problem;
    final slot = ledger.slotOf(uid);
    if (slot == null) return MemberPhotoProblem.notAllowed;
    await _photos.save(ledgerId: ledger.id, slot: slot, png: png, uid: uid);
    return null;
  }
}
