import '../../repository/member_photo_repository.dart';
import 'load_member_photo_use_case.dart';
import 'remove_member_photo_use_case.dart';
import 'save_member_photo_use_case.dart';

/// 이름표 프로필 사진 UseCase 묶음. 사진 공급자(`memberPhotoProvider`)와 설정 탭의 사진 시트가 읽는다.
class MemberPhotoUseCases {
  MemberPhotoUseCases(MemberPhotoRepository photos)
    : loadMemberPhoto = LoadMemberPhotoUseCase(photos),
      saveMemberPhoto = SaveMemberPhotoUseCase(photos),
      removeMemberPhoto = RemoveMemberPhotoUseCase(photos);

  final LoadMemberPhotoUseCase loadMemberPhoto;
  final SaveMemberPhotoUseCase saveMemberPhoto;
  final RemoveMemberPhotoUseCase removeMemberPhoto;
}
