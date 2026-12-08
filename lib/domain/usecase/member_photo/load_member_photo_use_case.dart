import 'dart:typed_data';

import '../../model/member.dart';
import '../../repository/member_photo_repository.dart';

/// [slot] 자리 이름표가 가리키는 프로필 사진 [photo]를 받는다. 파일이 없거나 읽을 권한이 없으면 null이다.
///
/// 연결 문제 같은 다른 실패는 그대로 던진다(공급자가 다시 시도한다).
class LoadMemberPhotoUseCase {
  const LoadMemberPhotoUseCase(this._photos);

  final MemberPhotoRepository _photos;

  Future<Uint8List?> call({
    required MemberSlot slot,
    required MemberPhoto photo,
  }) => _photos.download(slot: slot, photo: photo);
}
