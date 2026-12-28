import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/providers/providers.dart';
import 'core/providers/usecases.dart';
import 'domain/model/auth_user.dart';
import 'domain/model/invite.dart';
import 'domain/model/ledger.dart';
import 'domain/model/ledger_entries.dart';
import 'domain/model/member.dart';
import 'core/widget/keep_all.dart';
import 'domain/model/year_month.dart';
import 'core/widget/loading_screen.dart';
import 'feature/months/months_sheet.dart';
import 'feature/ledger/join_ledger_screen.dart';
import 'feature/ledger/qr_scan_screen.dart';
import 'feature/ledger/create_ledger_screen.dart';
import 'feature/auth/nickname_screen.dart';
import 'feature/auth/sign_in_screen.dart';
import 'feature/entries/calendar_screen.dart';
import 'feature/entries/entries_screen.dart';
import 'feature/entries/entries_notifier.dart';
import 'feature/entries/entry_row.dart';
import 'feature/entries/entry_form_notifier.dart';
import 'feature/entries/entry_form_screen.dart';
import 'feature/home/home_shell.dart';
import 'feature/ledger/ledger_start_screen.dart';
import 'feature/notifications/notifications_screen.dart';
import 'feature/settings/activity_screen.dart';
import 'feature/settings/invite_sheet.dart';
import 'feature/settings/setting_sheet.dart';
import 'feature/settings/categories_screen.dart';
import 'feature/settings/delete_account_screen.dart';
import 'feature/settings/payment_methods_screen.dart';
import 'feature/settings/settings_screen.dart';
import 'feature/settings/start_settings_screen.dart';
import 'feature/settings/trash_screen.dart';
import 'feature/stats/stats_screen.dart';
import 'feature/summary/summary_screen.dart';

abstract final class Routes {
  static const loading = '/loading';
  static const signIn = '/sign-in';

  /// 닉네임 설정. 가계부 없이 들어왔으면 가계부 시작 전에 여기서 내 이름을 정한다.
  static const nickname = '/nickname';

  static const start = '/start';

  /// 가계부 시작의 만들기·입장 화면. 시작 화면 위로 쌓여 뒤로 가면 시작 화면으로 돌아온다.
  static const startCreate = '$start/create';
  static const startJoin = '$start/join';

  /// 초대 코드 QR을 카메라로 읽는 화면. 입장 화면 위로 쌓이고, 읽은 코드를 돌려주며 닫힌다.
  static const startScan = '$startJoin/scan';

  /// 초대 링크로 들어오는 경로(`/invite/<코드>`). 기본 카메라로 QR을 비추거나 링크를 눌렀을 때 앱이 받는다.
  /// 그릴 화면은 없다. [inviteRedirect]가 코드를 들고 입장 화면으로 보낸다.
  static const invite = '$invitePathPrefix:code';

  /// 가계부가 없을 때의 설정 화면(앱 테마, 로그아웃·회원 탈퇴). 가계부 시작 화면의 톱니바퀴로 연다.
  static const startSettings = '$start/settings';

  /// 가계부가 없을 때의 회원 탈퇴 페이지. 가계부에서 모두 나간 뒤에도 탈퇴할 수 있게 둔다.
  static const startDeleteAccount = '$startSettings/delete-account';

  // 홈의 탭. 가계부가 있으면 홈 탭에서 시작한다.
  static const home = '/';
  static const entries = '/entries';
  static const stats = '/stats';
  static const settings = '/settings';

  /// 홈 탭 안의 알림 내역. 홈 머리말의 알림 단추로 열고, 탭 막대는 그대로 보인다.
  static const notifications = '/notifications';

  /// 항목 입력·수정. 탭 막대를 가리는 전체 화면이고, 무엇을 열지는 [EntryFormArgs]를 `extra`로 넘긴다.
  static const entry = '/entry';

  /// 달력. 내역 탭 머리말 오른쪽의 달력 단추로 열고, 입력 화면처럼 탭 막대를 가리는 전체 화면이다.
  /// 닫기 단추 없이 뒤로가기(iOS는 왼쪽 끝 밀기)로 닫는다.
  static const calendar = '/calendar';

  /// 설정 탭 안의 분류·결제수단 목록, 휴지통, 변경 기록, 회원 탈퇴. 탭 막대는 그대로 보인다.
  static const categories = '$settings/categories';
  static const paymentMethods = '$settings/payment-methods';
  static const trash = '$settings/trash';
  static const activity = '$settings/activity';
  static const deleteAccount = '$settings/delete-account';

  /// [tab] 탭의 경로.
  static String of(HomeTab tab) => switch (tab) {
    HomeTab.home => home,
    HomeTab.entries => entries,
    HomeTab.stats => stats,
    HomeTab.settings => settings,
  };
}

Widget _tabScreen(HomeTab tab) => switch (tab) {
  HomeTab.home => const _HomeSummary(),
  HomeTab.entries => const EntriesScreen(
    openForm: _openEntryForm,
    openCalendar: _openCalendar,
    openMonths: _openMonths,
  ),
  HomeTab.stats => const StatsScreen(),
  HomeTab.settings => const SettingsScreen(
    openCategories: _openCategories,
    openPaymentMethods: _openPaymentMethods,
    openTrash: _openTrash,
    openActivity: _openActivity,
    openDeleteAccount: _openDeleteAccount,
  ),
};

// 홈·설정 탭의 하위 경로. 탭 막대를 다시 누르면 그 탭의 첫 화면으로 돌아간다.
List<RouteBase> _tabRoutes(HomeTab tab) => switch (tab) {
  HomeTab.home => [
    GoRoute(
      path: _subPath(Routes.notifications),
      builder: (_, _) => const NotificationsScreen(),
    ),
  ],
  HomeTab.settings => [
    GoRoute(
      path: _subPath(Routes.categories),
      builder: (_, _) => const CategoriesScreen(),
    ),
    GoRoute(
      path: _subPath(Routes.paymentMethods),
      builder: (_, _) => const PaymentMethodsScreen(),
    ),
    GoRoute(
      path: _subPath(Routes.trash),
      builder: (_, _) => const TrashScreen(openMonths: _openMonths),
    ),
    GoRoute(
      path: _subPath(Routes.activity),
      builder: (_, _) => const ActivityScreen(),
    ),
    GoRoute(
      path: _subPath(Routes.deleteAccount),
      builder: (_, _) => const DeleteAccountScreen(),
    ),
  ],
  HomeTab.entries || HomeTab.stats => const [],
};

// 하위 GoRoute의 path는 앞의 탭 경로를 뺀 나머지다. 예: '/settings/categories' → 'categories'
String _subPath(String location) =>
    location.substring(location.lastIndexOf('/') + 1);

void _openCategories(BuildContext context) =>
    unawaited(context.push<void>(Routes.categories));

void _openPaymentMethods(BuildContext context) =>
    unawaited(context.push<void>(Routes.paymentMethods));

void _openTrash(BuildContext context) =>
    unawaited(context.push<void>(Routes.trash));

void _openActivity(BuildContext context) =>
    unawaited(context.push<void>(Routes.activity));

void _openNotifications(BuildContext context) =>
    unawaited(context.push<void>(Routes.notifications));

void _openDeleteAccount(BuildContext context) =>
    unawaited(context.push<void>(Routes.deleteAccount));

// 홈에서 설정의 초대·기록과 내역의 항목 상세·수정을 재사용한다.
class _HomeSummary extends ConsumerWidget {
  const _HomeSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (TickerMode.valuesOf(context).enabled) {
      ref.listen(entriesNotifierProvider.select((s) => s.failure), (
        _,
        failure,
      ) {
        // 내역 탭이 먼저 알린 경우 중복해서 띄우지 않는다.
        if (failure == null ||
            ref.read(entriesNotifierProvider).failure == null) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(keepAll(entriesFailureMessage(failure)))),
        );
        ref.read(entriesNotifierProvider.notifier).failureShown();
      });
    }
    return SummaryScreen(
      openMonths: _openMonths,
      openNotifications: _openNotifications,
      openActivity: _openActivity,
      activityLabel: activityActionLabel,
      openInvite: (context, ledgerId, uid) => unawaited(
        showSettingSheet<void>(
          context,
          (_) => InviteSheet(ledgerId: ledgerId, uid: uid),
        ),
      ),
      buildRow: (entry, month) => Consumer(
        builder: (sheet, ref, _) {
          final members = ref.watch(membersProvider).asData?.value ?? const [];
          final methods =
              ref.watch(paymentMethodsProvider).asData?.value ?? const [];
          final unsent = ref.watch(monthLedgerProvider).asData?.value.unsentIds;
          final canWrite = ref.watch(myRoleProvider)?.canWrite ?? false;
          return EntryRow(
            entry: entry,
            month: month,
            member: memberIn(members, entryMemberSlot(entry.memberId)),
            methods: {for (final method in methods) method.id: method},
            unsent: unsent?.contains(entry.id) ?? false,
            showKind: true,
            onTap: canWrite
                ? () {
                    Navigator.of(sheet).pop();
                    unawaited(
                      editEntryWithUndo(context, _openEntryForm, entry, month),
                    );
                  }
                : null,
          );
        },
      ),
    );
  }
}

// 머리말의 달 이름. 달을 골라도 보던 탭에 그대로 있다.
void _openMonths(BuildContext context) => unawaited(showMonthsSheet(context));

void _openCreateLedger(BuildContext context) =>
    unawaited(context.push<void>(Routes.startCreate));

void _openJoinLedger(BuildContext context) =>
    unawaited(context.push<void>(Routes.startJoin));

// QR 스캔 화면을 열고 읽은 초대 코드를 돌려준다. 그만두면 null이다.
Future<String?> _openQrScan(BuildContext context) =>
    context.push<String>(Routes.startScan);

void _openStartSettings(BuildContext context) =>
    unawaited(context.push<void>(Routes.startSettings));

void _openStartDeleteAccount(BuildContext context) =>
    unawaited(context.push<void>(Routes.startDeleteAccount));

void _openCalendar(BuildContext context) =>
    unawaited(context.push<void>(Routes.calendar));

// 항목 입력 화면을 열고, 닫힐 때의 결과(저장·휴지통·고정 지출 그만하기)를 돌려준다.
Future<EntryFormOutcome?> _openEntryForm(
  BuildContext context,
  EntryFormArgs args,
) => context.push<EntryFormOutcome>(Routes.entry, extra: args);

// + 버튼. 새 항목은 결과를 기다릴 일이 없다.
void _addEntry(BuildContext context, EntryKind kind, YearMonth month) =>
    unawaited(
      _openEntryForm(context, EntryFormArgs.add(kind: kind, month: month)),
    );

/// 로그인·가계부 상태에 따라 보여 줄 화면 단계.
///
/// 가계부 없이 들어왔으면 먼저 닉네임을 정하고([needsNickname]) 가계부 시작([noLedger])으로 간다.
enum AppGate { loading, failed, signedOut, needsNickname, noLedger, ready }

/// [nicknameChosen]은 이번 로그인에서 닉네임을 정했는지, [hadLedger]는 이번 로그인에서 가계부를 가졌던 적이 있는지다
/// (`nicknameSessionProvider`). 가계부를 가졌다가 모두 나간 사람은 닉네임 화면을 다시 거치지 않는다.
AppGate appGate({
  required AsyncValue<AuthUser?> user,
  required AsyncValue<List<Ledger>> ledgers,
  required bool nicknameChosen,
  required bool hadLedger,
}) {
  if (!user.hasValue && !user.hasError) return AppGate.loading;
  if (user.value == null) return AppGate.signedOut;
  if (ledgers.hasError) return AppGate.failed;
  final list = ledgers.value;
  if (list == null) return AppGate.loading;
  if (list.isNotEmpty) return AppGate.ready;
  // 로그인 직후에는 새 계정의 목록을 받는 동안 로그아웃 때의 빈 목록이 남아 있다. 그것으로 닉네임·시작 화면을 열지 않는다.
  // 목록이 비어 있지 않으면 다시 읽는 중이어도 위에서 ready다(보던 화면이 로딩 화면으로 튀지 않게).
  if (ledgers.isLoading) return AppGate.loading;
  return nicknameChosen || hadLedger ? AppGate.noLedger : AppGate.needsNickname;
}

/// [gate]에 맞지 않는 화면이면 옮길 경로를, 맞으면 null을 돌려준다.
String? redirectFor(AppGate gate, String location) {
  final target = switch (gate) {
    AppGate.loading || AppGate.failed => Routes.loading,
    AppGate.signedOut => Routes.signIn,
    AppGate.needsNickname => Routes.nickname,
    AppGate.noLedger => Routes.start,
    AppGate.ready => null,
  };
  // 가계부 시작은 그 위의 만들기·입장·설정 화면(`/start/…`)까지 한 묶음이다. 닉네임도 같은 모양으로 본다.
  bool under(String root, String location) =>
      location == root || location.startsWith('$root/');
  if (target != null) {
    final there = target == Routes.start || target == Routes.nickname
        ? under(target, location)
        : location == target;
    return there ? null : target;
  }
  const entryRoutes = {Routes.loading, Routes.signIn};
  return entryRoutes.contains(location) ||
          under(Routes.start, location) ||
          under(Routes.nickname, location)
      ? Routes.home
      : null;
}

/// 초대 링크와 들고 있던 초대 코드까지 보고 옮길 경로를 정한다.
///
/// 초대 링크에는 화면이 없다. 코드를 들고 입장 화면으로 보내되, 로그인 전이면 로그인부터,
/// 닉네임을 아직 정하지 않았으면 닉네임 화면부터 거친다.
/// 그것들을 마치면 시작 화면 대신 입장 화면으로 보내서, 코드를 적지 않고 들어가게 한다.
///
/// [onInviteLink]는 코드 모양이 틀려도 참이다. 코드로 거르면 망가진 링크가 그릴 것 없는 경로에 남는다.
String? inviteRedirect({
  required AppGate gate,
  required String location,
  required bool onInviteLink,
  required bool hasPendingCode,
}) {
  if (onInviteLink) {
    return redirectFor(gate, Routes.startJoin) ?? Routes.startJoin;
  }
  final target = redirectFor(gate, location);
  return target == Routes.start && hasPendingCode ? Routes.startJoin : target;
}

final appGateProvider = Provider<AppGate>(
  (ref) => appGate(
    user: ref.watch(authUserProvider),
    ledgers: ref.watch(myLedgersProvider),
    nicknameChosen: ref.watch(
      nicknameSessionProvider.select((s) => s.nickname != null),
    ),
    hadLedger: ref.watch(nicknameSessionProvider.select((s) => s.hadLedger)),
  ),
);

final routerProvider = Provider<GoRouter>((ref) {
  final gate = ValueNotifier(AppGate.loading);
  // 초대 링크로 들어왔을 때 들고 있는 초대 코드. 로그인을 거치는 동안 남아 있다가 입장 화면에서 쓰고 비운다.
  // 화면이 그리는 상태가 아니라 이동 중에만 쓰는 값이라 공급자로 두지 않는다.
  String? pendingInvite;
  ref
    // 로그인했던 계정이 로그아웃하면(회원가입 취소·탈퇴 포함) 그 계정이 받은 초대 코드를 버린다.
    // 남겨 두면 이어서 로그인한 다른 계정이 그 코드로 저절로 들어간다. 로그인 전에 받은 코드는 로그인을 거쳐 남는다.
    ..listen(authUserProvider.select((user) => user.value?.uid), (
      previous,
      next,
    ) {
      if (previous != null && next == null) pendingInvite = null;
    })
    ..listen(appGateProvider, (_, next) {
      // 탈퇴하는 동안에는 가계부에서 모두 나가도 시작 화면(닉네임 화면)으로 옮기지 않는다. 계정이 지워지면 로그인 화면으로 간다.
      final leftAll = next == AppGate.noLedger || next == AppGate.needsNickname;
      if (leftAll && ref.read(deletingAccountProvider)) return;
      gate.value = next;
    }, fireImmediately: true)
    // 탈퇴하지 못하고 끝나면 그사이 미룬 화면 이동을 한다(가계부에서 나간 뒤 실패했으면 닉네임·시작 화면).
    ..listen(deletingAccountProvider, (_, deleting) {
      if (!deleting) gate.value = ref.read(appGateProvider);
    });
  ref.onDispose(gate.dispose);

  final router = GoRouter(
    initialLocation: Routes.loading,
    refreshListenable: gate,
    redirect: (_, state) {
      final path = state.uri.path;
      // 코드 모양이 틀려도 초대 경로는 비워 준다. 코드만 안 채워진 채 입장 화면으로 간다.
      final linkCode = inviteCodeInPath(path);
      if (linkCode != null) pendingInvite = linkCode;
      // 이미 가계부가 있으면 초대 링크를 쓸 일이 없다. 들고 있던 코드도 버린다.
      if (gate.value == AppGate.ready) pendingInvite = null;
      return inviteRedirect(
        gate: gate.value,
        location: state.matchedLocation,
        onInviteLink: path.startsWith(invitePathPrefix),
        hasPendingCode: pendingInvite != null,
      );
    },
    routes: [
      GoRoute(path: Routes.loading, builder: (_, _) => const LoadingScreen()),
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
      GoRoute(path: Routes.nickname, builder: (_, _) => const NicknameScreen()),
      // 초대 링크는 그릴 화면이 없다. 위 redirect가 곧바로 입장 화면으로 보낸다.
      GoRoute(path: Routes.invite, builder: (_, _) => const LoadingScreen()),
      GoRoute(
        path: Routes.start,
        builder: (_, _) => const LedgerStartScreen(
          openCreate: _openCreateLedger,
          openJoin: _openJoinLedger,
          openSettings: _openStartSettings,
        ),
        routes: [
          GoRoute(
            path: _subPath(Routes.startCreate),
            builder: (_, _) => const CreateLedgerScreen(),
          ),
          GoRoute(
            path: _subPath(Routes.startJoin),
            builder: (_, _) {
              // 초대 링크로 왔으면 코드를 채워 바로 들어간다. 한 번 쓰고 비운다.
              final code = pendingInvite;
              pendingInvite = null;
              return JoinLedgerScreen(openScan: _openQrScan, initialCode: code);
            },
            routes: [
              GoRoute(
                path: _subPath(Routes.startScan),
                builder: (_, _) => const QrScanScreen(),
              ),
            ],
          ),
          GoRoute(
            path: _subPath(Routes.startSettings),
            builder: (_, _) => const StartSettingsScreen(
              openDeleteAccount: _openStartDeleteAccount,
            ),
            routes: [
              GoRoute(
                path: _subPath(Routes.startDeleteAccount),
                builder: (_, _) => const DeleteAccountScreen(),
              ),
            ],
          ),
        ],
      ),
      // 탭마다 화면 상태를 지키는 홈. branch 순서가 HomeTab 순서와 같아야 한다.
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            HomeShell(navigationShell: navigationShell, onAddEntry: _addEntry),
        branches: [
          for (final tab in HomeTab.values)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: Routes.of(tab),
                  builder: (_, _) => _tabScreen(tab),
                  routes: _tabRoutes(tab),
                ),
              ],
            ),
        ],
      ),
      // 탭 밖(루트)에 둬서 탭 막대를 가린다. 열 항목 없이 들어오면 내역 탭으로 보낸다.
      // 입력 화면은 왼쪽 위 뒤로 단추로 닫으니 보통 화면처럼 옆에서 들어오고, iOS는 왼쪽 끝을 밀어 닫는다.
      GoRoute(
        path: Routes.entry,
        redirect: (_, state) =>
            state.extra is EntryFormArgs ? null : Routes.entries,
        pageBuilder: (_, state) => MaterialPage(
          key: state.pageKey,
          child: switch (state.extra) {
            final EntryFormArgs args => EntryFormScreen(args: args),
            _ => const SizedBox.shrink(),
          },
        ),
      ),
      // 닫기 단추가 없어서 보통 화면으로 연다. iOS는 왼쪽 끝을 밀어서, Android는 뒤로가기로 닫는다
      // (fullscreenDialog면 iOS에서 밀어 닫을 수 없다).
      GoRoute(
        path: Routes.calendar,
        pageBuilder: (_, state) => MaterialPage(
          key: state.pageKey,
          child: const CalendarScreen(openForm: _openEntryForm),
        ),
      ),
    ],
  );
  // 화면이 바뀔 때마다 경로의 틀을 남긴다. 탭을 바꾸는 것은 NavigatorObserver로 잡히지 않아서 라우터를 본다.
  String? viewed;
  void logScreenView() {
    final screen = router.state.fullPath;
    // 잠깐 거치는 불러오는 중 화면과, 화면은 그대로인데 다시 알려 온 것은 건너뛴다.
    if (screen == null || screen == Routes.loading || screen == viewed) return;
    viewed = screen;
    ref.read(productEventUseCasesProvider).logScreenView(screen);
  }

  router.routerDelegate.addListener(logScreenView);
  ref
    ..onDispose(() => router.routerDelegate.removeListener(logScreenView))
    ..onDispose(router.dispose);
  return router;
});
