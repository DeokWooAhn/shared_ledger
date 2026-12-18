import 'package:flutter/material.dart';

import '../../core/widget/tab_page.dart';
import 'setting_list.dart';
import 'settings_screen.dart';

/// 가계부가 없을 때의 설정 화면. 가계부 시작 화면 오른쪽 위 톱니바퀴로 들어온다.
///
/// 가계부 없이 쓸 수 있는 것만 둔다: 내 기기 설정(앱 테마)과 맨 아래 작은 '계정'.
/// 로그아웃·탈퇴는 그 계정 화면에 있다. 가계부가 없어도 탈퇴할 길은 남겨야 한다(앱 안 탈퇴, 2026-12-17).
class StartSettingsScreen extends StatelessWidget {
  const StartSettingsScreen({required this.openAccount, super.key});

  /// 계정 화면(로그인 방법·로그아웃·탈퇴)을 연다.
  final OpenSettingPage openAccount;

  @override
  Widget build(BuildContext context) {
    return TabPage(
      header: const SubPageTitle('설정', backTooltip: '가계부 시작으로 돌아가기'),
      children: [
        // 이 기기에만 적용된다.
        const SettingGroup(title: '내 기기 설정', children: [ThemeModeRow()]),
        const SizedBox(height: 12),
        AccountLink(onTap: () => openAccount(context)),
      ],
    );
  }
}
