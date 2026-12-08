import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/member.dart';
import '../providers/member_photo_provider.dart';
import '../theme/app_theme.dart';

/// 두 사람의 프로필 동그라미. 이름표에 사진이 있으면 사진을 원 모양으로(가운데를 채워) 그리고,
/// 사진이 없거나 받는 중이거나 받지 못했으면 같은 회색 원에 이름의 첫 글자를 그린다.
///
/// 같은 사진은 여러 아바타가 한 번 받은 것을 같이 쓴다([memberPhotoProvider]). 화면 읽기 도구에는 이름을 읽어 준다.
class MemberAvatar extends ConsumerWidget {
  const MemberAvatar({required this.member, this.size = 32, super.key});

  final Member member;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = member.photo;
    final bytes = photo == null
        ? null
        : ref
              .watch(memberPhotoProvider((slot: member.slot, photo: photo)))
              .value;
    final initial = _Initial(member: member, size: size);
    return Semantics(
      label: member.name,
      excludeSemantics: true,
      child: bytes == null
          ? initial
          : ClipOval(
              child: Image.memory(
                bytes,
                key: const Key('member-avatar-photo'),
                width: size,
                height: size,
                fit: BoxFit.cover,
                // 아바타 크기만큼만 풀어 둔다. 받은 사진은 최대 320px이다.
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                gaplessPlayback: true,
                // 기기에서 풀 수 없는 사진이면 첫 글자로 둔다.
                errorBuilder: (_, _, _) => initial,
              ),
            ),
    );
  }
}

/// 사진이 없을 때의 회색 원과 이름 첫 글자.
class _Initial extends StatelessWidget {
  const _Initial({required this.member, required this.size});

  final Member member;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.appColors.avatar,
      ),
      // 원 크기가 정해져 있어 글자 크기 설정을 따르지 않는다. 이름은 화면 읽기 도구와 옆 글자로 전한다.
      child: Text(
        member.initial,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: size * 13 / 32,
          fontWeight: FontWeight.w700,
          height: 1,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
