import 'package:flutter/material.dart';

import '../../core/widget/sub_page.dart';
import '../../core/widget/tab_page.dart';
import 'app_info_section.dart';
import 'setting_list.dart';
import 'settings_screen.dart';

/// 가계부가 없을 때의 설정 화면. 가계부 시작 화면 오른쪽 위 톱니바퀴로 들어온다.
///
/// 가계부 없이 쓸 수 있는 것만 둔다: 내 기기 설정(앱 테마), 앱 정보(개인정보처리방침),
/// 맨 아래 '계정' 묶음(로그아웃·회원 탈퇴, 2026-12-21).
/// 가계부가 없어도 탈퇴할 길은 남겨야 한다(앱 안 탈퇴, 2026-12-17).
class StartSettingsScreen extends StatelessWidget {
  const StartSettingsScreen({required this.openDeleteAccount, super.key});

  /// 회원 탈퇴 페이지를 연다.
  final OpenSettingPage openDeleteAccount;

  @override
  Widget build(BuildContext context) {
    return TabPage(
      header: const SubPageTitle('설정', backTooltip: '가계부 시작으로 돌아가기'),
      children: [
        // 이 기기에만 적용된다.
        const SettingGroup(title: '내 기기 설정', children: [ThemeModeRow()]),
        const SizedBox(height: 24),
        const AppInfoSection(),
        const SizedBox(height: 24),
        AccountSection(openDeleteAccount: () => openDeleteAccount(context)),
      ],
    );
  }
}
