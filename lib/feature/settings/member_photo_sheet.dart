import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/providers/providers.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/member_avatar.dart';
import '../../domain/model/member.dart';
import 'member_photo_notifier.dart';
import 'prepare_member_photo.dart';
import 'setting_sheet.dart';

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
      MemberPhotoFailure.tooLarge => '사진이 너무 커요. 다른 사진을 골라 주세요.',
      MemberPhotoFailure.unreadable => '이 사진은 열 수 없어요. 다른 사진을 골라 주세요.',
      MemberPhotoFailure.accessDenied =>
        '사진 보관함에 접근할 수 없어요.\n기기 설정에서 이 앱의 사진 접근을 허용했는지 확인해 주세요.',
      MemberPhotoFailure.pickFailed => '사진을 고르지 못했어요. 다시 시도해 주세요.',
      MemberPhotoFailure.pickInterrupted =>
        '사진을 고르는 중에 앱이 다시 시작됐어요.\n사진을 다시 골라 주세요.',
      MemberPhotoFailure.failed => '사진을 바꾸지 못했어요. 잠시 후 다시 시도해 주세요.',
    };

/// '내 프로필 사진' 시트. 사진 보관함에서 한 장을 골라 내 이름표의 사진으로 올리거나, 지금 사진을 지운다.
/// 설정 탭에서 관리자·편집자가 자기 자리에 대해서만 연다. 바꾸거나 지우면 닫힌다.
///
/// 사진을 바꾸지 못하면 대개 지금 사진이 그대로지만, 앞선 시도가 서버에 닿았으면 잠시 뒤 바뀔 수 있다
/// (`MemberPhotoRepository.save`). 그사이 가계부·로그인·자리가 바뀌면 시트를 닫는다.
class MemberPhotoSheet extends ConsumerStatefulWidget {
  const MemberPhotoSheet({required this.args, super.key});

  final MemberPhotoArgs args;

  @override
  ConsumerState<MemberPhotoSheet> createState() => _MemberPhotoSheetState();
}

class _MemberPhotoSheetState extends ConsumerState<MemberPhotoSheet> {
  // 닫기가 두 번(끝남 + 가계부 바뀜) 불려 시트 아래 화면까지 닫지 않게 한다.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _checkInterruptedPick();
  }

  // 지난번 고르던 사진이 남았으면 올리지 않고 다시 고르게 알린다.
  Future<void> _checkInterruptedPick() async {
    final picker = ref.read(memberPhotoPickerProvider);
    if (!await picker.hadInterruptedPick() || !mounted) return;
    ref
        .read(memberPhotoNotifierProvider(widget.args).notifier)
        .pickInterrupted();
  }

  // 이 시트가 아직 맨 위 경로인지. 뒤로 가기나 바깥 터치로 닫으면 내려가는 애니메이션 동안 위젯과 리스너가 살아 있어서
  // mounted만으로는 닫히는 중인지 알 수 없다. 그때 pop을 부르면 시트가 아니라 아래 화면이 닫히고,
  // 고르기·변환이 끝나 올리기를 시작하면 이미 닫은 시트에서 사진이 바뀐다.
  bool get _isCurrent => ModalRoute.isCurrentOf(context) ?? false;

  void _close() {
    if (_closing || !_isCurrent) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  // 고르고, PNG로 다시 만들고, 올린다. 고르는 동안 시트가 닫혔거나 닫히는 중이면 아무것도 하지 않는다.
  Future<void> _pick() async {
    final notifier = ref.read(
      memberPhotoNotifierProvider(widget.args).notifier,
    );
    if (!notifier.startPicking()) return;
    final picked = await ref.read(memberPhotoPickerProvider).pick();
    if (!mounted || !_isCurrent) return;
    switch (picked) {
      case PhotoPickCanceled():
        notifier.pickEnded();
      case PhotoPickDenied():
        notifier.pickEnded(failure: MemberPhotoFailure.accessDenied);
      case PhotoPickTooLarge():
        notifier.pickEnded(failure: MemberPhotoFailure.tooLarge);
      case PhotoPickFailed():
        notifier.pickEnded(failure: MemberPhotoFailure.pickFailed);
      case PhotoPicked(:final bytes):
        final prepared = await prepareMemberPhoto(bytes);
        if (!mounted || !_isCurrent) return;
        switch (prepared) {
          case PhotoRejected(:final problem):
            notifier.pickEnded(failure: preparePhotoFailure(problem));
          case PhotoReady(:final png):
            await notifier.save(png);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final provider = memberPhotoNotifierProvider(args);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    ref.listen(provider.select((s) => s.done), (_, done) {
      if (done) _close();
    });
    ref.listen(
      currentLedgerProvider.select(
        (ledger) =>
            ledger?.id == args.ledgerId &&
            (ledger?.canEditMemberPhoto(args.uid, args.slot) ?? false),
      ),
      (_, stillMine) {
        if (!stillMine) _close();
      },
    );
    ref.listen(authUserProvider.select((user) => user.value?.uid), (_, uid) {
      if (uid != args.uid) _close();
    });
    final me = memberIn(
      ref.watch(membersProvider).value ?? const [],
      args.slot,
    );
    final hasPhoto = me.photo != null;
    final failure = state.failure;
    final theme = Theme.of(context);
    return SettingSheet(
      title: '내 프로필 사진',
      children: [
        Center(child: MemberAvatar(member: me, size: 96)),
        Text(
          keepAll('같은 가계부의 두 사람에게 보여요.\n사진 보관함에서 한 장을 골라 주세요.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        if (failure != null)
          Semantics(
            liveRegion: true,
            child: Text(
              keepAll(memberPhotoFailureMessage(failure)),
              key: const Key('member-photo-failure'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        FilledButton(
          key: const Key('member-photo-pick'),
          onPressed: state.busy ? null : _pick,
          child: switch (state.pending) {
            MemberPhotoAction.pick => const _Busy('사진을 고르는 중'),
            MemberPhotoAction.save => const _Busy('사진을 올리는 중'),
            MemberPhotoAction.remove ||
            null => Text(hasPhoto ? '사진 바꾸기' : '사진 고르기'),
          },
        ),
        if (hasPhoto)
          TextButton(
            key: const Key('member-photo-remove'),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              minimumSize: const Size(64, 48),
            ),
            onPressed: state.busy ? null : notifier.remove,
            child: state.pending == MemberPhotoAction.remove
                ? const _Busy('사진을 지우는 중')
                : const Text('사진 지우기'),
          ),
      ],
    );
  }
}

/// 단추 안의 진행 표시. 화면 읽기 도구에는 [label]로 무엇을 하는 중인지 읽어 준다.
class _Busy extends StatelessWidget {
  const _Busy(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: const SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );
}
