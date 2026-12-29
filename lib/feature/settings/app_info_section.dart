import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widget/keep_all.dart';
import '../../domain/model/invite.dart';
import 'setting_list.dart';

/// 공개된 개인정보처리방침 주소. 초대 링크와 같은 Firebase Hosting에 있다(`public/privacy/index.html`).
final privacyPolicyUri = Uri.https(inviteLinkHost, '/privacy/');

/// 웹 페이지를 여는 함수 자리. 열지 못하면 false를 돌려준다. 앱은 url_launcher를 쓰고, 화면 테스트는 가짜를 넣는다.
final webPageOpenerProvider = Provider<Future<bool> Function(Uri uri)>(
  (ref) => _openWebPage,
);

// 휴대폰에서는 앱을 벗어나지 않는 브라우저 화면(iOS는 Safari 화면, Android는 Custom Tabs)으로 연다.
Future<bool> _openWebPage(Uri uri) async {
  try {
    return await launchUrl(uri);
  } on PlatformException catch (e) {
    debugPrint('웹 페이지 열기 실패: ${e.code}');
    return false;
  }
}

/// '앱 정보' 묶음. 개인정보처리방침을 연다. 가계부가 없을 때의 설정 화면도 같이 쓴다.
class AppInfoSection extends ConsumerWidget {
  const AppInfoSection({super.key});

  // 여는 동안 스크롤해 이 줄이 목록에서 버려질 수 있으므로 알림은 미리 잡은 messenger로 띄운다.
  Future<void> _openPrivacyPolicy(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await ref.read(webPageOpenerProvider)(privacyPolicyUri);
    if (opened) return;
    messenger.showSnackBar(
      SnackBar(
        key: const Key('privacy-policy-failure'),
        content: Text(keepAll('개인정보처리방침을 열지 못했어요.\n잠시 후 다시 시도해 주세요.')),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingGroup(
      title: '앱 정보',
      children: [
        SettingLinkRow(
          key: const Key('open-privacy-policy'),
          identifier: 'open-privacy-policy',
          icon: Icons.policy_outlined,
          title: '개인정보처리방침',
          onTap: () => _openPrivacyPolicy(context, ref),
        ),
      ],
    );
  }
}
