import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/feature/entries/entry_tabs.dart';
import 'package:shared_ledger/feature/entries/entries_screen.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/app.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/core/providers/repositories.dart';
import 'package:shared_ledger/core/widget/keep_all.dart';
import 'package:shared_ledger/core/widget/month_header.dart';
import 'package:shared_ledger/di.dart' show themeModeOverrides;
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/settings/app_info_section.dart';
import 'package:shared_ledger/feature/settings/member_photo_sheet.dart';

import 'fakes.dart';
import 'provider_container.dart';

// 앱 전체를 띄우는 위젯 테스트의 도우미. 작성 기준은 testing 스킬.

/// 디자인과 같은 휴대폰 화면 크기. 테스트 기본값(800×600)은 넓은 화면 배치가 된다.
const phoneSize = Size(390, 844);
const tabletSize = Size(1024, 768);

/// 가짜 저장소를 끼운 앱 전체를 띄운다.
///
/// 앱 테마는 실제 시작점처럼 [themeMode]에서 한 번 읽은 뒤 띄운다(`themeModeOverrides`).
/// 첫 프레임을 보는 테스트는 [settleAfterPump]를 false로 넘겨 띄운 직후에 확인한다.
Future<void> pumpApp(
  WidgetTester tester, {
  required FakeAuthRepository auth,
  required FakeLedgerRepository ledgers,
  FakeSettingsRepository? settings,
  FakeMemberPhotoRepository? memberPhotos,
  FakeMemberPhotoPicker? photoPicker,
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
  FakeInstallmentsRepository? installments,
  FakeActivityRepository? activity,
  FakeHolidaysRepository? holidays,
  FakeEntryPreferencesRepository? entryPreferences,
  FakeThemeModeRepository? themeMode,
  FakePushRepository? push,
  FakeNotificationsRepository? notifications,
  FakeDeletionFeedbackRepository? deletionFeedback,
  FakeProductEventsRepository? productEvents,
  FakeWebPageOpener? webPages,
  Size size = phoneSize,
  bool settleAfterPump = true,
}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  final fakes = linkActivity(
    ledgers: ledgers,
    settings: settings,
    memberPhotos: memberPhotos,
    entries: entries,
    templates: templates,
    installments: installments,
    activity: activity,
  );
  final themeOverrides = await themeModeOverrides(
    repository: themeMode ?? FakeThemeModeRepository(),
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      overrides: [
        ...themeOverrides,
        authRepositoryProvider.overrideWithValue(auth),
        ledgerRepositoryProvider.overrideWithValue(ledgers),
        settingsRepositoryProvider.overrideWithValue(fakes.settings),
        memberPhotoRepositoryProvider.overrideWithValue(fakes.memberPhotos),
        // 실제 사진 보관함 대신 테스트가 정한 결과를 돌려준다(플러그인을 부르지 않는다).
        memberPhotoPickerProvider.overrideWithValue(
          photoPicker ?? FakeMemberPhotoPicker(),
        ),
        // 실제 브라우저 대신 연 주소만 적어 둔다.
        webPageOpenerProvider.overrideWithValue(
          (webPages ?? FakeWebPageOpener()).open,
        ),
        entryPreferencesRepositoryProvider.overrideWithValue(
          entryPreferences ?? FakeEntryPreferencesRepository(),
        ),
        entriesRepositoryProvider.overrideWithValue(fakes.entries),
        templatesRepositoryProvider.overrideWithValue(fakes.templates),
        installmentsRepositoryProvider.overrideWithValue(fakes.installments),
        activityRepositoryProvider.overrideWithValue(fakes.activity),
        holidaysRepositoryProvider.overrideWithValue(
          holidays ?? FakeHolidaysRepository(),
        ),
        pushRepositoryProvider.overrideWithValue(push ?? FakePushRepository()),
        notificationsRepositoryProvider.overrideWithValue(
          notifications ?? FakeNotificationsRepository(),
        ),
        deletionFeedbackRepositoryProvider.overrideWithValue(
          deletionFeedback ?? FakeDeletionFeedbackRepository(),
        ),
        productEventsRepositoryProvider.overrideWithValue(
          productEvents ?? FakeProductEventsRepository(),
        ),
        clockProvider.overrideWithValue(() => testNow),
      ],
      child: const SharedLedgerApp(),
    ),
  );
  if (settleAfterPump) await settle(tester);
}

/// 키보드가 올라온 상태를 흉내 낸다. 테스트에는 실제 키보드가 없어서 화면 아래 여백으로 알린다.
void showKeyboard(WidgetTester tester) {
  tester.view.viewInsets = FakeViewPadding(
    bottom: 300 * tester.view.devicePixelRatio,
  );
  addTearDown(tester.view.reset);
}

Future<void> openTab(WidgetTester tester, HomeTab tab) async {
  await tester.tap(find.byKey(tab.key));
  await settle(tester);
}

/// 닉네임 화면에서 [name]을 적고 저장해 가계부 시작(초대 코드를 들고 있으면 입장 화면)으로 넘어간다.
/// 가계부가 없는 채로 로그인하면 이 화면부터 나온다.
Future<void> saveNickname(WidgetTester tester, [String name = '하늘']) async {
  await tester.enterText(find.byKey(const Key('nickname-field')), name);
  await tester.tap(find.byKey(const Key('nickname-save')));
  // 닉네임 화면이 다음 화면으로 바뀌는 전환이 끝날 때까지 그린다. 덜 끝나면 두 화면이 함께 보인다.
  await settleRoute(tester);
}

/// 가계부 시작 화면에서 [key]의 길(만들기·입장)을 눌러 그 화면을 연다.
Future<void> openStartPath(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await settleRoute(tester);
}

/// 내역 탭에서 [kind]가 보이는 칸(수입·지출·카드 지출)을 고른다. 이미 그 칸이면 그대로 둔다.
Future<void> showEntryTabOf(WidgetTester tester, EntryKind kind) async {
  final tab = EntryTab.values.firstWhere((t) => t.kinds.contains(kind));
  await tester.tap(
    find.descendant(
      of: find.byType(EntriesScreen),
      matching: find.byKey(EntryTabs.keyOf(tab)),
    ),
  );
  await settle(tester);
}

/// 지출은 바로, 수입은 종류 고르기 시트에서 [kind]를 고른다.
Future<void> chooseEntryKind(WidgetTester tester, EntryKind kind) async {
  if (kind != EntryKind.extra && kind != EntryKind.planned) {
    await tester.tap(find.byKey(const Key('entry-kind')));
    await settle(tester);
  }
  await tester.tap(find.byKey(Key('entry-kind-${kind.name}')));
  await settle(tester);
}

// 불러오는 중 화면의 진행 표시 때문에 pumpAndSettle 대신 몇 번만 그린다.
// 화면 전환(300ms)이 끝날 만큼 그려야 이전 화면의 Scaffold가 남아 스낵바가 두 번 보이지 않는다.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// 탭 위로 여는 전체 화면(항목·고정 지출 입력)이 열리고 닫히는 전환은 settle(400ms)보다 길다. 끝날 때까지 그린다.
Future<void> settleRoute(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await settle(tester);
  }
}

// 가계부 시작 화면은 스크롤되고 화면 밖 항목은 아직 만들어지지 않았을 수 있어서,
// 위젯이 나올 때까지 스크롤한 뒤 다룬다.
Future<void> scrollTo(WidgetTester tester, Key key) =>
    tester.scrollUntilVisible(
      find.byKey(key),
      200,
      scrollable: find.byType(Scrollable).first,
    );

Future<void> tapVisible(WidgetTester tester, Key key) async {
  await scrollTo(tester, key);
  // 화면 끝에 걸쳐 보이면 떠 있는 탭 막대에 가려 누르지 못하므로 끝까지 보이게 더 옮긴다.
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await settle(tester);
}

Future<void> enterVisible(WidgetTester tester, Key key, String text) async {
  await scrollTo(tester, key);
  await tester.enterText(find.byKey(key), text);
}

// 화면의 문장은 줄바꿈을 막는 글자를 넣어 그리므로(keepAll) 같은 방식으로 찾는다.
Finder findSentence(String text) => find.text(keepAll(text));

// 머리말(MonthHeader) 안에서만 찾는다.
Finder inMonthHeader(Finder finder) =>
    find.descendant(of: find.byType(MonthHeader), matching: finder);

/// 머리말의 달 이름을 밀어 달을 옮긴다. 왼쪽으로 밀면 다음 달, 오른쪽으로 밀면 이전 달이다.
/// 달 이름이 여러 개 그려진 화면이면 [title]로 고른다.
Future<void> swipeMonth(
  WidgetTester tester, {
  bool next = true,
  Finder? title,
}) async {
  await tester.fling(
    title ?? find.byKey(const Key('month-title')),
    Offset(next ? -200 : 200, 0),
    800,
  );
  await settle(tester);
}

// 머리말에 보이는 달 이름.
String? monthTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('month-title'))).data;

// 키를 단 금액 글자의 내용.
String? textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data;

/// 화면 테스트용 브라우저. 연 주소를 [opened]에 적고, [fails]면 열지 못한 것으로 답한다.
class FakeWebPageOpener {
  FakeWebPageOpener({this.fails = false});

  final bool fails;
  final List<Uri> opened = [];

  Future<bool> open(Uri uri) async {
    if (fails) return false;
    opened.add(uri);
    return true;
  }
}

/// 화면 테스트용 사진 보관함. [next]를 돌려주고(기본은 취소), [hold]가 있으면 그것이 끝나기를 기다린다.
class FakeMemberPhotoPicker implements MemberPhotoPicker {
  FakeMemberPhotoPicker({this.next = const PhotoPickCanceled()});

  PickedPhoto next;

  /// 값을 넣으면 고르는 동안 시트를 붙잡아 둔다(고르는 중 화면을 보는 테스트).
  Completer<void>? hold;

  /// true면 시트를 열 때 지난번 고르던 도중 앱이 다시 시작된 결과가 남아 있다(Android).
  bool interrupted = false;
  int picks = 0;

  @override
  Future<PickedPhoto> pick() async {
    picks++;
    await hold?.future;
    return next;
  }

  @override
  Future<bool> hadInterruptedPick() async {
    final found = interrupted;
    interrupted = false;
    return found;
  }
}
