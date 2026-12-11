import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'member_photo_notifier.dart';
import 'prepare_member_photo.dart';

/// 사진 보관함에서 한 장을 고른 결과.
@immutable
sealed class PickedPhoto {
  const PickedPhoto();
}

/// 고른 사진 파일의 내용.
final class PhotoPicked extends PickedPhoto {
  const PhotoPicked(this.bytes);

  final Uint8List bytes;
}

/// 고르지 않고 닫았다. 실패가 아니다.
final class PhotoPickCanceled extends PickedPhoto {
  const PhotoPickCanceled();
}

/// 사진 보관함에 접근할 수 없다(사용자가 거절했거나 기기가 제한).
final class PhotoPickDenied extends PickedPhoto {
  const PhotoPickDenied();
}

/// 고른 파일이 [pickedPhotoMaxBytes]보다 커서 읽지 않았다.
final class PhotoPickTooLarge extends PickedPhoto {
  const PhotoPickTooLarge();
}

/// 고르기가 오류로 끝났다.
final class PhotoPickFailed extends PickedPhoto {
  const PhotoPickFailed();
}

/// 사진 보관함 선택기. 화면 테스트는 바이트를 돌려주는 가짜로 바꾼다([memberPhotoPickerProvider]).
abstract interface class MemberPhotoPicker {
  /// 사진 보관함에서 한 장을 고른다. 카메라는 쓰지 않는다.
  Future<PickedPhoto> pick();

  /// 지난번 고르는 도중 앱이 다시 시작돼 남은 결과가 있었는지(Android). 남은 결과는 쓰지 않고 버린다.
  Future<bool> hadInterruptedPick();
}

/// 사진 보관함 선택기 자리. 앱은 image_picker를 쓰고, 화면 테스트는 가짜를 넣는다.
final memberPhotoPickerProvider = Provider<MemberPhotoPicker>(
  (ref) => ImagePickerMemberPhotoPicker(),
);

/// image_picker로 사진 보관함에서 고른다. Android는 시스템 사진 선택기라 저장소 권한을 묻지 않는다.
///
/// 기기에서 먼저 512px·품질 85로 줄여 받고, 위치 같은 메타데이터는 요청하지 않는다. 올리기 전에
/// [prepareMemberPhoto]가 다시 PNG로 만든다.
class ImagePickerMemberPhotoPicker implements MemberPhotoPicker {
  ImagePickerMemberPhotoPicker([ImagePicker? picker])
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedPhoto> pick() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (file == null) return const PhotoPickCanceled();
      if (await file.length() > pickedPhotoMaxBytes) {
        return const PhotoPickTooLarge();
      }
      return PhotoPicked(await file.readAsBytes());
    } on PlatformException catch (e) {
      // 오류 코드만 남긴다. 파일 이름·경로는 남기지 않는다.
      debugPrint('사진 고르기 실패: ${e.code}');
      return e.code == 'photo_access_denied'
          ? const PhotoPickDenied()
          : const PhotoPickFailed();
    } on Exception catch (e) {
      debugPrint('사진 고르기 실패: ${e.runtimeType}');
      return const PhotoPickFailed();
    }
  }

  @override
  Future<bool> hadInterruptedPick() async {
    // 고르는 동안 앱이 종료되는 일은 Android에만 있다.
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return !(await _picker.retrieveLostData()).isEmpty;
    } on PlatformException catch (e) {
      debugPrint('지난 사진 고르기 결과를 확인하지 못했다: ${e.code}');
      return false;
    }
  }
}

/// 사진 시트의 실패 안내.
String memberPhotoFailureMessage(MemberPhotoFailure failure) =>
    switch (failure) {
      MemberPhotoFailure.offline =>
        '인터넷에 연결된 뒤에 다시 시도해 주세요.\n사진은 연결돼 있을 때만 바꿀 수 있어요.',
      MemberPhotoFailure.notAllowed =>
        '이 가계부에서 내 사진을 바꿀 수 없어요.\n역할이 바뀌었는지 확인해 주세요.',
      MemberPhotoFailure.unconfirmed =>
        '사진이 바뀌었는지 아직 확인하지 못했어요.\n잠시 뒤 화면의 사진이 저절로 바뀔 수 있어요.',
      MemberPhotoFailure.changed => '그사이 가계부나 역할이 바뀌었어요.\n시트를 닫고 다시 열어 주세요.',
      MemberPhotoFailure.tooLarge => '사진이 너무 커요.\n다른 사진을 골라 주세요.',
      MemberPhotoFailure.unreadable => '이 사진은 열 수 없어요.\n다른 사진을 골라 주세요.',
      MemberPhotoFailure.accessDenied =>
        '사진 보관함에 접근할 수 없어요.\n기기 설정에서 이 앱의 사진 접근을 허용했는지 확인해 주세요.',
      MemberPhotoFailure.pickFailed => '사진을 고르지 못했어요.\n다시 시도해 주세요.',
      MemberPhotoFailure.pickInterrupted =>
        '사진을 고르는 중에 앱이 다시 시작됐어요.\n사진을 다시 골라 주세요.',
      MemberPhotoFailure.failed => '사진을 바꾸지 못했어요.\n잠시 후 다시 시도해 주세요.',
    };
