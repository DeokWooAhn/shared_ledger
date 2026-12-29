import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/model/invite.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/member.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/keep_all.dart';
import 'invite_notifier.dart';
import 'member_role_label.dart';

/// 초대 코드가 언제까지 유효한지 보여주는 문구. 예: '10월 28일 오후 3:05까지 쓸 수 있어요'
String inviteExpiryText(DateTime expiresAt) {
  final local = expiresAt.toLocal();
  final period = local.hour < 12 ? '오전' : '오후';
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.month}월 ${local.day}일 $period $hour:$minute까지 쓸 수 있어요';
}

/// 상대가 들어온 뒤 이름표가 닉네임으로 바뀌기를 기다리는 시간. 참여와 이름표 바꾸기는 따로 저장돼 보통 1초 안팎이 걸린다.
const joinedNameTimeout = Duration(seconds: 3);

/// 초대 코드 만들기 시트. 들어올 사람의 역할을 고르고 코드를 만든다. 설정 탭에서 연다.
class InviteSheet extends ConsumerStatefulWidget {
  const InviteSheet({required this.ledgerId, required this.uid, super.key});

  final String ledgerId;
  final String uid;

  @override
  ConsumerState<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<InviteSheet> {
  // 복사했다는 표시는 화면에서만 쓰는 상태라 위젯이 갖는다.
  bool _copied = false;

  // 상대가 들어오기 전 빈자리의 이름표 이름. 기본값('상대')이거나 전에 나간 사람의 이름이라, 이 이름에서 바뀌어야
  // 들어온 사람의 닉네임이다.
  String? _nameBeforeJoin;

  // 상대가 들어온 뒤 닉네임을 기다리는 동안만 있다.
  Timer? _waitingForName;

  @override
  void initState() {
    super.initState();
    _nameBeforeJoin = _otherSlotName();
  }

  @override
  void dispose() {
    _waitingForName?.cancel();
    super.dispose();
  }

  // 내 자리가 아닌 이름표의 이름. 이름표를 아직 받지 못했으면 null.
  String? _otherSlotName() {
    final slot = ref.read(mySlotProvider)?.other;
    final members = ref.read(membersProvider).value ?? const <Member>[];
    return members.where((member) => member.slot == slot).firstOrNull?.name;
  }

  // 상대가 들어왔을 때와 그 뒤 이름표가 바뀔 때 부른다. 닉네임이 왔으면 바로 알리고, 아니면 [joinedNameTimeout]까지 기다린다.
  void _announceWhenNamed() {
    final name = _otherSlotName();
    if (name != null && name != _nameBeforeJoin) return _announceJoined(name);
    _waitingForName ??= Timer(joinedNameTimeout, () => _announceJoined(null));
  }

  // 시트를 닫고 들어온 것을 알린다. 기다리는 사이 사용자가 시트를 닫기 시작했으면 아래 화면까지 닫지 않는다.
  void _announceJoined(String? name) {
    _waitingForName?.cancel();
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text(keepAll('${partnerSubject(name)} 가계부에 들어왔어요.'))),
    );
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(inviteNotifierProvider);
    final notifier = ref.read(inviteNotifierProvider.notifier);
    final invite = state.invite;
    // 시트를 띄워 둔 채 상대가 들어오면 시트를 닫고 알린다(2026-12-09). 앱을 보고 있을 때는 참여 푸시 알림이
    // 화면에 뜨지 않는다. 두 명이 차면 더 초대할 수 없으니 코드를 보여 줄 까닭도 없다.
    ref.listen(
      currentLedgerProvider.select(
        (ledger) =>
            ledger != null && ledger.id == widget.ledgerId && ledger.isFull,
      ),
      (wasFull, isFull) {
        // 처음 값(null)과 이미 차 있던 경우는 건너뛴다. 비어 있다가 찬 순간만 알린다.
        if ((wasFull ?? true) || !isFull) return;
        _announceWhenNamed();
      },
    );
    // 들어온 직후의 이름표는 아직 닉네임이 아니다. 기다리는 동안 바뀌면 그 이름으로 알린다.
    ref.listen(membersProvider, (_, _) {
      if (_waitingForName?.isActive ?? false) {
        _announceWhenNamed();
      } else {
        _nameBeforeJoin ??= _otherSlotName();
      }
    });
    return SafeArea(
      // QR까지 들어가면 작은 화면에서 넘친다. 다른 설정 시트(SettingSheet)처럼 스크롤되게 둔다.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: invite == null
              ? [
                  Text(
                    keepAll('초대 코드 만들기'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    keepAll('상대가 들어오면 받을 역할을 골라 주세요.'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<MemberRole>(
                    key: const Key('invite-role'),
                    segments: [
                      for (final role in [MemberRole.editor, MemberRole.viewer])
                        ButtonSegment(
                          value: role,
                          label: Text(memberRoleLabel(role)),
                        ),
                    ],
                    selected: {state.role},
                    onSelectionChanged: state.pending
                        ? null
                        : (selection) => notifier.selectRole(selection.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    keepAll(
                      state.role == MemberRole.editor
                          ? '편집자는 항목을 적고 고칠 수 있어요.'
                          : '보기 전용은 보기만 할 수 있어요.',
                    ),
                    style: theme.textTheme.labelSmall,
                  ),
                  if (state.failed) ...[
                    const SizedBox(height: 12),
                    Text(
                      keepAll('초대 코드를 만들지 못했어요.\n잠시 후 다시 시도해 주세요.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('confirm-invite'),
                    onPressed: state.pending
                        ? null
                        : () => notifier.create(
                            ledgerId: widget.ledgerId,
                            createdBy: widget.uid,
                          ),
                    child: const Text('만들기'),
                  ),
                ]
              : [
                  Text(
                    keepAll('초대 코드를 만들었어요'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  Center(child: InviteQr(code: invite.code)),
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: SelectableText(
                        invite.code,
                        key: const Key('invite-code-value'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          letterSpacing: 3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    keepAll(inviteExpiryText(invite.expiresAt)),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: context.appColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    key: const Key('copy-invite'),
                    onPressed: () => _copy(invite.code),
                    icon: Icon(_copied ? Icons.check : Icons.copy),
                    label: Text(_copied ? '복사했어요' : '코드 복사하기'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('닫기'),
                  ),
                ],
        ),
      ),
    );
  }
}

/// 초대 코드를 QR로 그린다. 상대가 카메라로 비추면 코드를 적지 않고 들어온다.
///
/// **테마 색을 쓰지 않고 흰 바탕에 검은 무늬로 그린다.** 다크 모드에서 어두운 바탕에 밝은 무늬로 그리면
/// 명암이 뒤집혀 읽지 못하는 카메라가 있다. Apple 로그인 단추의 검정·흰색과 같은 예외다.
class InviteQr extends StatelessWidget {
  const InviteQr({required this.code, super.key});

  /// QR에 담을 초대 코드. 코드 글자 그대로라 읽는 쪽이 지금 검사 함수를 그대로 쓴다.
  final String code;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
    ),
    child: QrImageView(
      key: const Key('invite-qr'),
      data: inviteLink(code),
      version: QrVersions.auto,
      size: 184,
      // QR 둘레의 여백(조용한 구역)이 없으면 읽지 못한다.
      padding: const EdgeInsets.all(14),
      backgroundColor: Colors.white,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Colors.black,
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Colors.black,
      ),
      semanticsLabel: '초대 코드 QR',
    ),
  );
}
