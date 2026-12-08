import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../core/widget/member_avatar.dart';
import '../../domain/model/member.dart';
import 'member_photo_notifier.dart';
import 'member_photo_sheet.dart';
import 'prepare_member_photo.dart';
import 'rename_notifier.dart';
import 'setting_sheet.dart';

/// '프로필 편집' 시트. 내 이름표의 사진과 이름을 한자리에서 고친다. 설정 탭에서 자기 자리에 대해서만 연다.
///
/// 사진은 고르는 즉시 올라가고, 이름은 '확인'을 눌러야 저장된다. 시트는 이름을 저장해야 닫힌다.
/// 사진을 여러 번 바꿔도 시트는 열려 있다.
///
/// 사진을 바꾸지 못하면 대개 지금 사진이 그대로지만, 앞선 시도가 서버에 닿았으면 잠시 뒤 바뀔 수 있다
/// (`MemberPhotoRepository.save`). 그사이 가계부·로그인·자리가 바뀌면 시트를 닫는다.
class ProfileSheet extends ConsumerStatefulWidget {
  const ProfileSheet({
    required this.args,
    required this.initialName,
    super.key,
  });

  final MemberPhotoArgs args;

  /// 처음 입력란에 넣을 지금 이름.
  final String initialName;

  @override
  ConsumerState<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends ConsumerState<ProfileSheet> {
  // 입력란 글자는 화면에만 필요한 상태라 위젯이 갖고, 저장할 때 Notifier에 넘긴다(RenameSheet와 같다).
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );

  // 닫기가 두 번(저장 끝남 + 가계부 바뀜) 불려 시트 아래 화면까지 닫지 않게 한다.
  bool _closing = false;

  RenameTarget get _nameTarget => MemberNameTarget(widget.args.slot);

  @override
  void initState() {
    super.initState();
    _checkInterruptedPick();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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
  // mounted만으로는 닫히는 중인지 알 수 없다. 그때 pop을 부르면 시트가 아니라 아래 화면이 닫힌다.
  bool get _isCurrent => ModalRoute.isCurrentOf(context) ?? false;

  void _close() {
    if (_closing || !_isCurrent) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _saveName() =>
      ref.read(renameNotifierProvider(_nameTarget).notifier).save(_name.text);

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
    final photoProvider = memberPhotoNotifierProvider(args);
    final photo = ref.watch(photoProvider);
    final photoNotifier = ref.read(photoProvider.notifier);
    final nameProvider = renameNotifierProvider(_nameTarget);
    final name = ref.watch(nameProvider);
    final nameNotifier = ref.read(nameProvider.notifier);

    // 이름을 저장하면 닫는다. 사진은 여러 번 바꿀 수 있어서 닫지 않는다.
    ref.listen(nameProvider.select((s) => s.done), (_, done) {
      if (done) _close();
    });
    ref.listen(
      currentLedgerProvider.select(
        (ledger) =>
            ledger?.id == args.ledgerId &&
            (ledger?.canEditOwnProfile(args.uid, args.slot) ?? false),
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
    final failure = photo.failure;
    final theme = Theme.of(context);
    return SettingSheet(
      title: '프로필 편집',
      children: [
        Center(
          child: _AvatarWithCamera(
            member: me,
            pending: photo.pending,
            onPick: photo.busy ? null : _pick,
            onRemove: photo.busy || me.photo == null
                ? null
                : photoNotifier.remove,
          ),
        ),
        if (failure != null)
          Semantics(
            liveRegion: true,
            child: Text(
              keepAll(memberPhotoFailureMessage(failure)),
              key: const Key('member-photo-failure'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        LabeledField(
          label: '이름',
          child: TextField(
            key: const Key('rename-field'),
            controller: _name,
            enabled: !name.busy,
            maxLength: _nameTarget.maxLength,
            decoration: InputDecoration(
              counterText: '',
              hintText: '예: 하늘',
              errorText: name.problem == null
                  ? null
                  : keepAll(
                      nameProblemMessage(
                        name.problem!,
                        maxLength: _nameTarget.maxLength,
                      ),
                    ),
            ),
            textInputAction: TextInputAction.done,
            onChanged: (_) => nameNotifier.nameEdited(),
            onSubmitted: (_) => _saveName(),
          ),
        ),
        if (name.failure case final nameFailure?) SheetFailureText(nameFailure),
        FilledButton(
          key: const Key('profile-confirm'),
          onPressed: name.busy ? null : _saveName,
          child: const Text('확인'),
        ),
      ],
    );
  }
}

/// 아바타와, 그 오른쪽 아래에 겹쳐 놓은 카메라 단추. 누르면 '앨범에서 선택'과 '기본 이미지' 메뉴가 열린다.
/// 사진을 고르거나 올리거나 지우는 동안에는 단추 자리에 진행 표시를 둔다.
class _AvatarWithCamera extends StatelessWidget {
  const _AvatarWithCamera({
    required this.member,
    required this.pending,
    required this.onPick,
    required this.onRemove,
  });

  static const _avatar = 96.0;

  /// 보이는 카메라 단추의 지름.
  static const button = 32.0;

  /// 카메라 단추를 누를 수 있는 넓이. 보이는 원보다 커야 작은 단추도 누르기 쉽다(최소 48×48).
  static const _touch = 48.0;

  /// 터치 영역이 보이는 원보다 큰 만큼. 단추를 아바타 모서리에 그대로 두려고 그만큼 상자를 넓힌다.
  static const _overflow = (_touch - button) / 2;

  final Member member;
  final MemberPhotoAction? pending;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: _avatar + _overflow,
      child: Stack(
        children: [
          MemberAvatar(member: member, size: _avatar),
          Positioned(
            right: 0,
            bottom: 0,
            child: SizedBox.square(
              dimension: _touch,
              child: Center(
                child: switch (pending) {
                  null => _CameraMenu(onPick: onPick, onRemove: onRemove),
                  final action => _PendingDot(action: action),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 카메라 단추 자리에 두는 진행 표시. 보이는 크기는 단추와 같다.
class _PendingDot extends StatelessWidget {
  const _PendingDot({required this.action});

  final MemberPhotoAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: switch (action) {
        MemberPhotoAction.pick => '사진을 고르는 중',
        MemberPhotoAction.save => '사진을 올리는 중',
        MemberPhotoAction.remove => '사진을 지우는 중',
      },
      child: Container(
        width: _AvatarWithCamera.button,
        height: _AvatarWithCamera.button,
        decoration: ShapeDecoration(
          color: theme.colorScheme.secondaryContainer,
          shape: CircleBorder(
            side: BorderSide(color: theme.colorScheme.surface, width: 2),
          ),
        ),
        child: const Center(
          child: SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }
}

class _CameraMenu extends StatelessWidget {
  const _CameraMenu({required this.onPick, required this.onRemove});

  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        MenuItemButton(
          key: const Key('member-photo-pick'),
          onPressed: onPick,
          leadingIcon: const Icon(Icons.photo_library_outlined, size: 20),
          child: const Text('앨범에서 선택'),
        ),
        MenuItemButton(
          key: const Key('member-photo-remove'),
          onPressed: onRemove,
          leadingIcon: const Icon(Icons.person_outline, size: 20),
          child: const Text('기본 이미지'),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        key: const Key('member-photo'),
        tooltip: '프로필 사진 바꾸기',
        iconSize: 18,
        padding: EdgeInsets.zero,
        // 원은 32로 그리고, 누를 수 있는 넓이만 48×48로 넓힌다(tapTargetSize가 보이는 크기는 두고 넓힌다).
        constraints: const BoxConstraints.tightFor(
          width: _AvatarWithCamera.button,
          height: _AvatarWithCamera.button,
        ),
        style: IconButton.styleFrom(
          backgroundColor: theme.colorScheme.secondaryContainer,
          foregroundColor: theme.colorScheme.onSecondaryContainer,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: CircleBorder(
            side: BorderSide(color: theme.colorScheme.surface, width: 2),
          ),
        ),
        icon: const Icon(Icons.photo_camera_outlined),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
