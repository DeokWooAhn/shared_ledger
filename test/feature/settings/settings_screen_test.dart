import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/entries/entries_screen.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/settings/categories_screen.dart';
import 'package:shared_ledger/feature/settings/member_photo_sheet.dart';
import 'package:shared_ledger/feature/settings/payment_methods_screen.dart';
import 'package:shared_ledger/feature/settings/profile_sheet.dart';
import 'package:shared_ledger/feature/settings/setting_list.dart';
import 'package:shared_ledger/feature/settings/setting_sheet.dart';
import 'package:shared_ledger/feature/settings/settings_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me', signInMethod: SignInMethod.google);
const october = YearMonth(2026, 10);

final mine = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: const {'partner-uid': MemberRole.editor},
  createdAt: DateTime(2026, 10, 1, 9),
);
const asEditor = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'partner-uid',
  roles: {'me': MemberRole.editor},
);
const asViewer = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'partner-uid',
  roles: {'me': MemberRole.viewer},
);

const principal = Category(
  id: 'c-principal',
  name: '대출원금',
  countsAsSaving: true,
);
const living = Category(id: 'c-living', name: '소비');
const oldCategory = Category(id: 'c-old', name: '예전 분류', hidden: true);
const account = PaymentMethod(
  id: 'p-account',
  name: '공동 통장',
  kind: PaymentKind.account,
);
const sharedCard = PaymentMethod(
  id: 'p-shared',
  name: '공용 카드',
  kind: PaymentKind.card,
);

FakeSettingsRepository settingsOf({
  List<Category> categories = const [principal, living, oldCategory],
  List<PaymentMethod> paymentMethods = const [account, sharedCard],
}) => FakeSettingsRepository(
  categories: categories,
  paymentMethods: paymentMethods,
);

// 공용 카드로 낸 10월 고정 지출과 추가 지출.
final cardMonth = MonthLedger(
  plannedExpenses: [
    PlannedExpense(
      id: 'phone',
      categoryId: 'c-living',
      memberId: 'partner',
      title: '통신비',
      paymentMethodId: 'p-shared',
      amount: 98000,
      paidOn: DateTime(2026, 10, 21),
    ),
  ],
  extraExpenses: const [
    ExtraExpense(
      id: 'market',
      memberId: 'owner',
      title: '마트 장보기',
      paymentMethodId: 'p-shared',
      amount: 40000,
    ),
  ],
);

const phoneBill = ExpenseTemplate(
  id: 'phone',
  title: '통신비',
  amount: 98000,
  categoryId: 'c-living',
  paymentMethodId: 'p-shared',
  memberId: 'partner',
  dueDay: 21,
);

/// 앱을 띄우고 설정 탭을 연다.
Future<void> pumpSettings(
  WidgetTester tester, {
  Ledger? ledger,
  FakeLedgerRepository? ledgers,
  FakeSettingsRepository? settings,
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
  FakeMemberPhotoRepository? memberPhotos,
  FakeMemberPhotoPicker? photoPicker,
  FakeActivityRepository? activity,
  FakeWebPageOpener? webPages,
  Size size = phoneSize,
}) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: ledgers ?? FakeLedgerRepository([ledger ?? mine]),
    settings: settings ?? settingsOf(),
    memberPhotos: memberPhotos,
    photoPicker: photoPicker,
    activity: activity,
    webPages: webPages,
    entries: entries ?? FakeEntriesRepository(),
    templates: templates ?? FakeTemplatesRepository(),
    size: size,
  );
  await openTab(tester, HomeTab.settings);
}

// 탭 아래에 다른 화면이 겹쳐 있을 수 있어서 맨 위 화면 안의 것만 찾는다.
Finder inSheet(Finder finder) =>
    find.descendant(of: find.byType(BottomSheet), matching: finder);

Finder inSettings(Finder finder) =>
    find.descendant(of: find.byType(SettingsScreen), matching: finder);

Finder inCategories(Finder finder) =>
    find.descendant(of: find.byType(CategoriesScreen), matching: finder);

Finder inMethods(Finder finder) =>
    find.descendant(of: find.byType(PaymentMethodsScreen), matching: finder);

Finder inEntryForm(Finder finder) =>
    find.descendant(of: find.byType(EntryFormScreen), matching: finder);

Finder inEntries(Finder finder) =>
    find.descendant(of: find.byType(EntriesScreen), matching: finder);

/// 화면 아래쪽에 걸친 위젯도 다 보이게 옮긴 뒤 누른다.
Future<void> tapShown(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

// 목록 화면을 여닫는 전환은 settle(400ms)보다 길다(Android 전환).
Future<void> openCategories(WidgetTester tester) async {
  await tapShown(tester, find.byKey(const Key('open-categories')));
  await settleRoute(tester);
}

Future<void> openMethods(WidgetTester tester) async {
  await tapShown(tester, find.byKey(const Key('open-payment-methods')));
  await settleRoute(tester);
}

/// 시트의 이름 칸에 [name]을 넣고 [saveKey]로 저장한다.
Future<void> saveInSheet(
  WidgetTester tester, {
  required Key fieldKey,
  required String name,
  required Key saveKey,
}) async {
  await tester.enterText(inSheet(find.byKey(fieldKey)), name);
  await tapShown(tester, inSheet(find.byKey(saveKey)));
}

// 입력 화면은 스크롤되므로 위젯이 화면 안에 들어오게 한 뒤 다룬다.
Future<void> showInEntryForm(WidgetTester tester, Key key) async {
  final finder = inEntryForm(find.byKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: inEntryForm(find.byType(Scrollable)).first,
    );
  }
  await tester.ensureVisible(finder);
  await settle(tester);
}

Future<void> tapInEntryForm(WidgetTester tester, Key key) async {
  await showInEntryForm(tester, key);
  await tester.tap(inEntryForm(find.byKey(key)));
  await settle(tester);
}

/// 내역 탭에서 [kind]가 보이는 칸을 고르고 + 버튼으로 입력 화면을 연다. 칸이 여는 종류가 아니면 종류 칸에서 고른다.
Future<void> openEntryForm(WidgetTester tester, EntryKind kind) async {
  await openTab(tester, HomeTab.entries);
  await showEntryTabOf(tester, kind);
  await tester.tap(find.byKey(const Key('add-entry')));
  await settleRoute(tester);
  if (kind != EntryTab.of(kind).addKind) await chooseEntryKind(tester, kind);
}

void main() {
  group('설정 탭', () {
    testWidgets('가계부 이름도 줄 아래 설명도 두지 않고, 로그인 방법 줄도 없다', (tester) async {
      await pumpSettings(tester);

      // 가계부 이름을 바꿀 일이 없어 카드째 뺐다(2026-12-09).
      expect(find.text('우리 가계부'), findsNothing);
      // 분류 개수·결제수단 이름·휴지통 건수는 줄 아래에 적지 않는다.
      expect(findSentence('2개'), findsNothing);
      expect(findSentence('공동 통장 · 공용 카드'), findsNothing);
      // 로그인 방법 줄과 계정 화면은 없앴다(2026-12-21).
      await scrollTo(tester, const Key('open-delete-account'));
      expect(find.text('로그인 방법'), findsNothing);
      expect(find.text('Google'), findsNothing);
      expect(find.byKey(const Key('open-account')), findsNothing);
    });

    testWidgets('맨 아래 \'계정\' 묶음에 로그아웃과 회원 탈퇴가 가계부 나가기 아래에 있다', (tester) async {
      await pumpSettings(tester);

      await scrollTo(tester, const Key('open-delete-account'));
      final group = find.ancestor(
        of: find.text('계정'),
        matching: find.byType(SettingGroup),
      );
      expect(group, findsOneWidget);
      for (final key in [
        const Key('sign-out'),
        const Key('open-delete-account'),
      ]) {
        expect(
          find.descendant(of: group, matching: find.byKey(key)),
          findsOneWidget,
        );
      }
      expect(
        tester.getTopLeft(find.byKey(const Key('sign-out'))).dy,
        greaterThan(
          tester.getTopLeft(find.byKey(const Key('leave-ledger'))).dy,
        ),
      );
      // 로그아웃은 그 자리에서 하므로 화살표가 없고, 회원 탈퇴는 페이지로 가서 화살표가 있다.
      expect(
        find.descendant(
          of: find.byKey(const Key('sign-out')),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('open-delete-account')),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
    });

    testWidgets('개인정보처리방침 줄을 누르면 공개된 주소를 연다', (tester) async {
      final webPages = FakeWebPageOpener();
      await pumpSettings(tester, webPages: webPages);

      await tapVisible(tester, const Key('open-privacy-policy'));

      // 스토어에 적는 주소와 같아야 한다.
      expect(webPages.opened.map((uri) => uri.toString()), [
        'https://simple-shared-ledger.web.app/privacy/',
      ]);
      expect(find.byKey(const Key('privacy-policy-failure')), findsNothing);
    });

    testWidgets('개인정보처리방침을 열지 못하면 안내한다', (tester) async {
      await pumpSettings(tester, webPages: FakeWebPageOpener(fails: true));

      await tapVisible(tester, const Key('open-privacy-policy'));

      expect(
        findSentence('개인정보처리방침을 열지 못했어요.\n잠시 후 다시 시도해 주세요.'),
        findsOneWidget,
      );
    });

    testWidgets('묶음 제목은 카드 밖에 있고, 내 자리와 상대 자리는 묶음이 다르다', (tester) async {
      await pumpSettings(tester);

      expect(find.text('내 프로필'), findsOneWidget);
      expect(find.text('함께 쓰는 사람'), findsOneWidget);
      expect(find.text('가계부 관리'), findsOneWidget);
      expect(find.text('기록 관리'), findsOneWidget);
      expect(
        find.ancestor(of: find.text('가계부 관리'), matching: find.byType(Card)),
        findsNothing,
      );
    });

    testWidgets('화면 읽기 도구는 설정 줄을 버튼으로 읽는다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpSettings(tester);

      final row = tester.getSemantics(find.byKey(const Key('open-categories')));
      expect(row.label, contains('분류'));
      expect(row.flagsCollection.isButton, isTrue);
      await scrollTo(tester, const Key('sign-out'));
      final signOut = tester.getSemantics(find.byKey(const Key('sign-out')));
      expect(signOut.label, contains('로그아웃'));
      expect(signOut.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    testWidgets('편집자가 내 이름을 바꾸면 항목 입력에 바뀐 이름이 보인다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(
        tester,
        ledger: asEditor,
        settings: settings,
        templates: FakeTemplatesRepository(const [phoneBill]),
      );

      // 편집자로 들어온 나는 partner 자리다.
      await tapShown(tester, find.byKey(const Key('member-partner')));
      await saveInSheet(
        tester,
        fieldKey: const Key('rename-field'),
        name: '파도',
        saveKey: const Key('profile-confirm'),
      );

      expect(settings.renamedMembers.single.slot, MemberSlot.partner);
      expect(inSettings(find.text('파도')), findsOneWidget);

      await openEntryForm(tester, EntryKind.extra);
      expect(
        inEntryForm(find.byKey(const Key('entry-member-partner'))),
        findsOneWidget,
      );
      expect(inEntryForm(find.text('파도')), findsOneWidget);
    });

    testWidgets('보기 전용은 상대 이름표를 못 누르지만, 내 이름은 바꾼다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(tester, ledger: asViewer, settings: settings);

      // 보기 전용으로 들어온 나는 partner 자리이고, owner 자리가 상대다.
      await tapShown(tester, find.byKey(const Key('member-owner')));
      expect(find.byType(ProfileSheet), findsNothing);

      // 금액·항목은 못 써도 자기 이름표는 자기 것이라 고칠 수 있다(2026-12-08).
      await tapShown(tester, find.byKey(const Key('member-partner')));
      await saveInSheet(
        tester,
        fieldKey: const Key('rename-field'),
        name: '파도',
        saveKey: const Key('profile-confirm'),
      );

      expect(settings.renamedMembers.single.slot, MemberSlot.partner);
      expect(inSettings(find.text('파도')), findsOneWidget);
    });

    testWidgets('설정 시트(초대·이름)는 떠 있는 탭 막대에 가리지 않게 앱 맨 위에 뜬다', (tester) async {
      await pumpSettings(
        tester,
        ledger: const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      );
      Finder sheetInShell() => find.descendant(
        of: find.byType(HomeShell),
        matching: find.byType(BottomSheet),
      );

      for (final key in [
        const Key('create-invite'),
        const Key('member-owner'),
      ]) {
        await tapShown(tester, find.byKey(key));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(sheetInShell(), findsNothing);
        await tester.tapAt(const Offset(195, 40));
        await settle(tester);
        expect(find.byType(BottomSheet), findsNothing);
      }
    });

    testWidgets('목록 화면에서 뒤로 가거나 설정 탭을 다시 누르면 설정 첫 화면으로 돌아온다', (tester) async {
      await pumpSettings(tester);

      await openCategories(tester);
      expect(find.byType(CategoriesScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('sub-page-back')));
      await settleRoute(tester);
      expect(find.byType(CategoriesScreen), findsNothing);

      await openMethods(tester);
      expect(find.byType(PaymentMethodsScreen), findsOneWidget);
      await openTab(tester, HomeTab.settings);
      await settleRoute(tester);
      expect(find.byType(PaymentMethodsScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('하위 화면의 머리말은 뒤로 단추와 제목이 한 줄에 있다', (tester) async {
      await pumpSettings(tester);

      await openCategories(tester);
      final back = tester.getRect(
        inCategories(find.byKey(const Key('sub-page-back'))),
      );
      final title = tester.getRect(
        inCategories(find.byKey(const Key('sub-page-title'))),
      );
      expect(title.center.dy, closeTo(back.center.dy, 2));
      expect(title.left, greaterThan(back.right));
      expect(inCategories(find.text('분류')), findsOneWidget);
    });
  });

  group('프로필 편집', () {
    // [row] 줄의 아바타가 사진을 그리는지.
    Finder photoIn(String row) => inSettings(
      find.descendant(
        of: find.byKey(Key(row)),
        matching: find.byKey(const Key('member-avatar-photo')),
      ),
    );

    /// [row] 줄의 아바타가 실제로 풀어 그린 사진의 가로÷세로. 사진이 없거나 풀지 못해 첫 글자를 그리면 null.
    /// 사진 키만 보면 풀지 못한 파일도 통과하므로(키는 남고 errorBuilder가 첫 글자를 그린다) 그려진 이미지를 본다.
    /// 이미지 코덱은 실제 시간으로 돌아서, [expected] 비율의 사진이 그려질 때까지 조금씩 기다린다.
    Future<double?> drawnAspectIn(
      WidgetTester tester,
      String row,
      double expected,
    ) async {
      double? aspect;
      for (var i = 0; i < 50; i++) {
        final raw = inSettings(
          find.descendant(
            of: find.byKey(Key(row)),
            matching: find.byType(RawImage),
          ),
        );
        final image = raw.evaluate().isEmpty
            ? null
            : tester.widget<RawImage>(raw).image;
        aspect = image == null ? null : image.width / image.height;
        if (aspect != null && (aspect - expected).abs() < 0.05) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      return aspect;
    }

    /// [row] 자리의 이름표를 눌러 '프로필 편집' 시트를 연다. 기본값은 내 자리다(ledger가 [mine]일 때).
    Future<void> openProfile(
      WidgetTester tester, [
      String row = 'member-owner',
    ]) => tapShown(tester, find.byKey(Key(row)));

    /// 아바타에 겹친 카메라 단추를 눌러 사진 메뉴를 펼친다.
    /// 메뉴는 시트 안이 아니라 앱 맨 위 겹칩에 뜨므로 메뉴 항목은 [inSheet] 없이 찾는다.
    Future<void> openPhotoMenu(WidgetTester tester) =>
        tapShown(tester, inSheet(find.byKey(const Key('member-photo'))));

    /// 펼친 메뉴의 항목 위젯. 누를 수 있는지(onPressed) 보려고 꺼낸다.
    MenuItemButton menuItem(WidgetTester tester, String key) =>
        tester.widget<MenuItemButton>(find.byKey(Key(key)));

    /// 펼친 메뉴에서 '앨범에서 선택'을 누르고, 고른 사진을 PNG로 다시 만들어 올릴 때까지 기다린다.
    /// 먼저 [openPhotoMenu]로 메뉴를 펼쳐야 한다.
    ///
    /// 이미지 코덱은 실제 시간으로 돌아서 runAsync 안에서 기다리고, 메뉴를 닫고 진행 표시를 그리는 것은
    /// 화면을 그려야 넘어가므로 그 사이사이에 pump한다(runAsync 안에서는 pump할 수 없다).
    Future<void> pickInSheet(
      WidgetTester tester,
      bool Function() finished,
    ) async {
      await tester.runAsync(
        () => tester.tap(find.byKey(const Key('member-photo-pick'))),
      );
      for (var i = 0; i < 100 && !finished(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await settle(tester);
    }

    testWidgets('내 이름표를 누르면 한 시트에서 이름과 사진을 고치고, 이름을 저장해야 닫힌다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(tester, settings: settings);

      // 설정 탭에 사진만 따로 바꾸는 줄은 없다. 사진은 이 시트 안에 있다.
      expect(inSettings(find.byKey(const Key('member-photo'))), findsNothing);
      await openProfile(tester);

      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(inSheet(find.text('프로필 편집')), findsOneWidget);
      expect(inSheet(find.text('이름')), findsOneWidget);
      expect(inSheet(find.byKey(const Key('member-photo'))), findsOneWidget);

      await saveInSheet(
        tester,
        fieldKey: const Key('rename-field'),
        name: '파도',
        saveKey: const Key('profile-confirm'),
      );

      expect(find.byType(ProfileSheet), findsNothing);
      expect(settings.renamedMembers.single.slot, MemberSlot.owner);
      expect(inSettings(find.text('파도')), findsOneWidget);
    });

    testWidgets('이름을 비우거나 연결이 없으면 시트 안에 알리고 닫지 않는다', (tester) async {
      final settings = settingsOf()..offline = true;
      await pumpSettings(tester, settings: settings);
      await openProfile(tester);

      await saveInSheet(
        tester,
        fieldKey: const Key('rename-field'),
        name: '  ',
        saveKey: const Key('profile-confirm'),
      );
      expect(findSentence('이름을 입력해 주세요.'), findsOneWidget);

      await saveInSheet(
        tester,
        fieldKey: const Key('rename-field'),
        name: '새 이름',
        saveKey: const Key('profile-confirm'),
      );
      expect(
        findSentence('인터넷에 연결된 뒤에 다시 시도해 주세요.\n설정은 연결돼 있을 때만 바꿀 수 있어요.'),
        findsOneWidget,
      );
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(settings.renamedMembers, isEmpty);
    });

    testWidgets('카메라 단추는 작게 그리되 48×48 이상으로 누를 수 있다', (tester) async {
      await pumpSettings(tester);
      await openProfile(tester);

      // 보이는 원은 32지만 터치 영역은 48×48 이상이어야 한다(작은 단추를 누르기 어렵지 않게).
      final size = tester.getSize(
        inSheet(find.byKey(const Key('member-photo'))),
      );
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('관리자가 사진을 고르면 내 이름표에 올리고, 시트는 열린 채 내 아바타가 사진으로 바뀐다', (
      tester,
    ) async {
      final photos = FakeMemberPhotoRepository();
      final activity = FakeActivityRepository();
      final picked = (await tester.runAsync(() => pngOf(600, 400)))!;
      await pumpSettings(
        tester,
        memberPhotos: photos,
        activity: activity,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );
      expect(photoIn('member-owner'), findsNothing);

      await openProfile(tester);
      await openPhotoMenu(tester);
      expect(find.text('앨범에서 선택'), findsOneWidget);
      // 사진이 없으면 되돌릴 기본 이미지가 이미 보이고 있어서 누를 수 없다.
      expect(menuItem(tester, 'member-photo-remove').onPressed, isNull);
      await pickInSheet(tester, () => photos.saved.isNotEmpty);

      // 사진은 여러 번 바꿀 수 있어서 올린 뒤에도 시트를 닫지 않는다.
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(photos.saved.single.slot, MemberSlot.owner);
      expect(photos.saved.single.uid, 'me');
      expect(photoIn('member-owner'), findsOneWidget);
      expect(photoIn('member-partner'), findsNothing);
      expect(activity.logged, isEmpty);
    });

    testWidgets('고르기를 취소하면 시트에 남고 아무것도 올리거나 알리지 않는다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final picker = FakeMemberPhotoPicker();
      await pumpSettings(tester, memberPhotos: photos, photoPicker: picker);

      await openProfile(tester);
      await openPhotoMenu(tester);
      await tapShown(tester, find.byKey(const Key('member-photo-pick')));

      expect(picker.picks, 1);
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(find.byKey(const Key('member-photo-failure')), findsNothing);
      expect(photos.saved, isEmpty);
    });

    testWidgets('사진 보관함 접근을 거절하면 기기 설정을 확인하라고 알리고 지금 사진은 그대로다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final settings = settingsOf();
      await pumpSettings(
        tester,
        settings: settings,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: const PhotoPickDenied()),
      );
      photos.putPhoto('l1', MemberSlot.owner, 'me', Uint8List.fromList([1]));
      await settle(tester);

      await openProfile(tester);
      await openPhotoMenu(tester);
      await tapShown(tester, find.byKey(const Key('member-photo-pick')));

      expect(
        findSentence('사진 보관함에 접근할 수 없어요.\n기기 설정에서 이 앱의 사진 접근을 허용했는지 확인해 주세요.'),
        findsOneWidget,
      );
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(photos.saved, isEmpty);
      expect(settings.photoOf('l1', MemberSlot.owner), isNotNull);
    });

    testWidgets('열 수 없는 파일을 고르면 다른 사진을 고르라고 알린다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      await pumpSettings(
        tester,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(
          next: PhotoPicked(Uint8List.fromList([1, 2, 3, 4])),
        ),
      );

      await openProfile(tester);
      await openPhotoMenu(tester);
      await pickInSheet(
        tester,
        () =>
            find.byKey(const Key('member-photo-failure')).evaluate().isNotEmpty,
      );

      expect(findSentence('이 사진은 열 수 없어요.\n다른 사진을 골라 주세요.'), findsOneWidget);
      expect(photos.saved, isEmpty);
    });

    testWidgets('연결이 없으면 시트 안에 알리고 닫지 않는다', (tester) async {
      final photos = FakeMemberPhotoRepository()..offline = true;
      final picked = (await tester.runAsync(() => pngOf(40, 40)))!;
      await pumpSettings(
        tester,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );

      await openProfile(tester);
      await openPhotoMenu(tester);
      await pickInSheet(
        tester,
        () =>
            find.byKey(const Key('member-photo-failure')).evaluate().isNotEmpty,
      );

      expect(
        findSentence('인터넷에 연결된 뒤에 다시 시도해 주세요.\n사진은 연결돼 있을 때만 바꿀 수 있어요.'),
        findsOneWidget,
      );
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(photoIn('member-owner'), findsNothing);
    });

    testWidgets('사진이 있을 때 새 사진을 올리면 바꾸기 전 파일을 지운다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      // 두 장을 가로세로 비율로 구분한다: 바꾸기 전은 가로가 두 배, 고른 사진은 정사각형.
      final (wide, picked) = (await tester.runAsync(
        () async => (await pngOf(80, 40), await pngOf(40, 40)),
      ))!;
      await pumpSettings(
        tester,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );
      final before = photos.putPhoto('l1', MemberSlot.owner, 'me', wide);
      await settle(tester);
      expect(await drawnAspectIn(tester, 'member-owner', 2), closeTo(2, 0.05));

      await openProfile(tester);
      await openPhotoMenu(tester);
      // 사진이 있으면 기본 이미지로 되돌릴 수 있다.
      expect(menuItem(tester, 'member-photo-remove').onPressed, isNotNull);
      await pickInSheet(tester, () => photos.saved.isNotEmpty);

      expect(photos.fileOf(MemberSlot.owner, before), isNull);
      expect(photos.fileCount, 1);
      expect(await drawnAspectIn(tester, 'member-owner', 1), closeTo(1, 0.05));
    });

    testWidgets('기본 이미지를 고르면 시트는 열린 채 내 아바타가 이름 첫 글자로 돌아간다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final activity = FakeActivityRepository();
      final png = (await tester.runAsync(() => pngOf(40, 40)))!;
      await pumpSettings(tester, memberPhotos: photos, activity: activity);
      photos.putPhoto('l1', MemberSlot.owner, 'me', png);
      await settle(tester);
      expect(await drawnAspectIn(tester, 'member-owner', 1), closeTo(1, 0.05));
      expect(inSettings(find.text('하')), findsNothing);

      await openProfile(tester);
      await openPhotoMenu(tester);
      await tapShown(tester, find.byKey(const Key('member-photo-remove')));

      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(photoIn('member-owner'), findsNothing);
      expect(inSettings(find.text('하')), findsWidgets);
      expect(activity.logged, isEmpty);
    });

    testWidgets('상대가 사진을 바꾸면 다시 열지 않아도 상대 아바타가 바뀐다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      // 두 장을 가로세로 비율로 구분한다: 처음은 정사각형, 바꾼 사진은 가로가 두 배.
      final (square, wide) = (await tester.runAsync(
        () async => (await pngOf(40, 40), await pngOf(80, 40)),
      ))!;
      await pumpSettings(tester, memberPhotos: photos);
      expect(photoIn('member-partner'), findsNothing);

      photos.putPhoto('l1', MemberSlot.partner, 'partner-uid', square);
      await settle(tester);
      expect(
        await drawnAspectIn(tester, 'member-partner', 1),
        closeTo(1, 0.05),
      );

      photos.putPhoto('l1', MemberSlot.partner, 'partner-uid', wide);
      await settle(tester);
      expect(
        await drawnAspectIn(tester, 'member-partner', 2),
        closeTo(2, 0.05),
      );

      // 상대가 지우면 첫 글자로 돌아간다.
      photos.settings?.setPhoto('l1', MemberSlot.partner, null);
      await settle(tester);
      expect(photoIn('member-partner'), findsNothing);
    });

    testWidgets('편집자는 자기 자리(partner)의 사진만 바꾼다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final picked = (await tester.runAsync(() => pngOf(40, 40)))!;
      await pumpSettings(
        tester,
        ledger: asEditor,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );

      await openProfile(tester, 'member-partner');
      await openPhotoMenu(tester);
      await pickInSheet(tester, () => photos.saved.isNotEmpty);

      expect(photos.saved.single.slot, MemberSlot.partner);
      expect(photoIn('member-partner'), findsOneWidget);
      expect(photoIn('member-owner'), findsNothing);
    });

    testWidgets('보기 전용도 자기 자리는 고치고, 상대 이름표는 눌러도 열리지 않는다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final picked = (await tester.runAsync(() => pngOf(40, 40)))!;
      await pumpSettings(
        tester,
        ledger: asViewer,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );

      // 보기 전용으로 들어온 나는 partner 자리이고, owner 자리가 상대다.
      await tapShown(tester, find.byKey(const Key('member-owner')));
      expect(find.byType(ProfileSheet), findsNothing);

      await openProfile(tester, 'member-partner');
      await openPhotoMenu(tester);
      await pickInSheet(tester, () => photos.saved.isNotEmpty);

      expect(photos.saved.single.slot, MemberSlot.partner);
      expect(photoIn('member-partner'), findsOneWidget);
      expect(photoIn('member-owner'), findsNothing);
    });

    testWidgets('지난번 고르던 도중 앱이 다시 시작됐으면 시트를 열 때 다시 고르라고 알리고 올리지 않는다', (
      tester,
    ) async {
      final photos = FakeMemberPhotoRepository();
      await pumpSettings(
        tester,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker()..interrupted = true,
      );

      await openProfile(tester);

      expect(
        findSentence('사진을 고르는 중에 앱이 다시 시작됐어요.\n사진을 다시 골라 주세요.'),
        findsOneWidget,
      );
      expect(photos.saved, isEmpty);
    });

    testWidgets('사진을 고르는 동안 가계부에서 내보내지면 시트를 닫고 올리지 않는다', (tester) async {
      final photos = FakeMemberPhotoRepository();
      final ledgers = FakeLedgerRepository([asEditor]);
      final picker = FakeMemberPhotoPicker(
        next: PhotoPicked(Uint8List.fromList([1])),
      )..hold = Completer<void>();
      await pumpSettings(
        tester,
        ledgers: ledgers,
        memberPhotos: photos,
        photoPicker: picker,
      );

      await openProfile(tester, 'member-partner');
      await openPhotoMenu(tester);
      await tester.tap(find.byKey(const Key('member-photo-pick')));
      await settle(tester);
      ledgers.replaceAll([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'partner-uid'),
      ]);
      await settle(tester);
      expect(find.byType(ProfileSheet), findsNothing);

      picker.hold?.complete();
      await settle(tester);
      expect(photos.saved, isEmpty);
    });

    testWidgets('올리는 중에 바깥을 눌러 시트를 닫고, 닫히는 동안 올리기가 끝나도 아래 화면은 그대로다', (
      tester,
    ) async {
      final hold = Completer<void>();
      final photos = FakeMemberPhotoRepository()..holdWrite = hold.future;
      final picked = (await tester.runAsync(() => pngOf(40, 40)))!;
      await pumpSettings(
        tester,
        memberPhotos: photos,
        photoPicker: FakeMemberPhotoPicker(next: PhotoPicked(picked)),
      );

      await openProfile(tester);
      await openPhotoMenu(tester);
      // 고른 사진을 PNG로 다시 만들고 올리기를 시작할 때까지(올리기는 hold에서 멈춘다).
      await pickInSheet(
        tester,
        () => find
            .byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.label == '사진을 올리는 중',
            )
            .evaluate()
            .isNotEmpty,
      );
      expect(find.byType(ProfileSheet), findsOneWidget);
      expect(photos.saved, isEmpty);

      // 바깥을 눌러 닫고, 내려가는 애니메이션이 끝나기 전에 올리기를 끝낸다.
      await tester.tapAt(const Offset(195, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ProfileSheet), findsOneWidget);
      hold.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await settleRoute(tester);

      expect(photos.saved, hasLength(1));
      expect(find.byType(ProfileSheet), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('고르는 중에 시트를 닫고, 닫히는 동안 고르기가 끝나도 올리지 않고 아래 화면은 그대로다', (
      tester,
    ) async {
      final photos = FakeMemberPhotoRepository();
      final picked = (await tester.runAsync(() => pngOf(40, 40)))!;
      final picker = FakeMemberPhotoPicker(next: PhotoPicked(picked))
        ..hold = Completer<void>();
      await pumpSettings(tester, memberPhotos: photos, photoPicker: picker);

      await openProfile(tester);
      await openPhotoMenu(tester);
      await tester.tap(find.byKey(const Key('member-photo-pick')));
      await settle(tester);

      // 바깥을 눌러 닫고, 내려가는 애니메이션이 끝나기 전에 고르기를 끝낸다.
      // PNG로 다시 만드는 이미지 코덱은 실제 시간으로 돌고, 그동안 애니메이션은 멈춰 있다.
      await tester.tapAt(const Offset(195, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ProfileSheet), findsOneWidget);
      await tester.runAsync(() async {
        picker.hold?.complete();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleRoute(tester);

      expect(photos.saved, isEmpty);
      expect(find.byType(ProfileSheet), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('분류', () {
    testWidgets('보이는 분류를 순서대로 두고, 숨긴 분류는 아래에 따로 모은다', (tester) async {
      await pumpSettings(tester);
      await openCategories(tester);

      expect(
        inCategories(find.byKey(const ValueKey('category-c-principal'))),
        findsOneWidget,
      );
      expect(inCategories(find.text('저축')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('hidden-categories')),
          matching: find.text('예전 분류'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('분류를 더하면 목록 맨 뒤에 보이고 항목 입력의 분류에서 고를 수 있다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(tester, settings: settings);
      await openCategories(tester);

      await tapShown(tester, find.byKey(const Key('add-category')));
      await tester.tap(inSheet(find.byKey(const Key('category-saving'))));
      await settle(tester);
      await saveInSheet(
        tester,
        fieldKey: const Key('category-name'),
        name: '비상금',
        saveKey: const Key('category-save'),
      );

      expect(settings.addedCategories.single.draft, (
        name: '비상금',
        countsAsSaving: true,
      ));
      expect(settings.addedCategories.single.order, 3);
      expect(inCategories(find.text('비상금')), findsOneWidget);

      await openEntryForm(tester, EntryKind.planned);
      expect(
        inEntryForm(find.byKey(const Key('entry-category-category-new-1'))),
        findsOneWidget,
      );
    });

    testWidgets('같은 이름은 숨긴 분류와도 겹칠 수 없다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(tester, settings: settings);
      await openCategories(tester);

      await tapShown(tester, find.byKey(const Key('add-category')));
      await saveInSheet(
        tester,
        fieldKey: const Key('category-name'),
        name: '예전 분류',
        saveKey: const Key('category-save'),
      );

      expect(findSentence('같은 이름이 이미 있어요.'), findsOneWidget);
      expect(settings.addedCategories, isEmpty);
    });

    testWidgets('분류를 숨기면 새 항목에서는 고를 수 없지만 지난 항목과 통계에는 그대로 보인다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(
        tester,
        settings: settings,
        entries: FakeEntriesRepository({october: cardMonth}),
      );
      await openCategories(tester);

      await tapShown(
        tester,
        inCategories(find.byKey(const ValueKey('category-c-living'))),
      );
      await tapShown(tester, inSheet(find.byKey(const Key('setting-hide'))));

      expect(find.byKey(const Key('setting-outcome')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('hidden-categories')),
          matching: find.text('소비'),
        ),
        findsOneWidget,
      );

      // 새 고정 지출에서는 고를 수 없다.
      await openEntryForm(tester, EntryKind.planned);
      expect(
        inEntryForm(find.byKey(const Key('entry-category-c-living'))),
        findsNothing,
      );
      await tester.tap(inEntryForm(find.byKey(const Key('entry-close'))));
      await settleRoute(tester);

      // 그 분류를 쓰던 항목을 고칠 때는 그대로 보인다.
      await tester.tap(inEntries(find.text('통신비')));
      await settleRoute(tester);
      expect(
        inEntryForm(find.byKey(const Key('entry-category-c-living'))),
        findsOneWidget,
      );
      await tester.tap(inEntryForm(find.byKey(const Key('entry-close'))));
      await settleRoute(tester);

      // 그달에 쓴 항목이 있어서 통계의 분류 소계에도 남는다.
      await openTab(tester, HomeTab.stats);
      await tester.ensureVisible(find.byKey(const Key('spending-section')));
      expect(
        find.descendant(
          of: find.byKey(const Key('spending-section')),
          matching: find.text('소비'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('숨긴 분류는 시트에서 다시 보이게 한다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(tester, settings: settings);
      await openCategories(tester);

      await tapShown(
        tester,
        inCategories(find.byKey(const ValueKey('category-c-old'))),
      );
      await tapShown(tester, inSheet(find.byKey(const Key('setting-show'))));

      expect(findSentence('다시 보이게 했어요.'), findsOneWidget);
      expect(find.byKey(const Key('hidden-categories')), findsNothing);
      expect(settings.categories.last.hidden, isFalse);
    });

    testWidgets('반복 설정이 쓰는 분류를 고치려 하면 숨겨도 고정 지출은 그대로 만들어진다고 알린다', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        templates: FakeTemplatesRepository(const [phoneBill]),
      );
      await openCategories(tester);

      await tapShown(
        tester,
        inCategories(find.byKey(const ValueKey('category-c-living'))),
      );

      expect(
        findSentence('고정 지출 1개가 이 분류를 써요.\n숨겨도 그 고정 지출은 이 분류로 계속 만들어져요.'),
        findsOneWidget,
      );
    });

    testWidgets('보기 전용은 분류를 보기만 한다', (tester) async {
      await pumpSettings(tester, ledger: asViewer);
      await openCategories(tester);

      expect(find.byKey(const Key('view-only-notice')), findsOneWidget);
      expect(find.byKey(const Key('add-category')), findsNothing);
      await tester.tap(
        inCategories(find.byKey(const ValueKey('category-c-living'))),
      );
      await settle(tester);
      expect(find.byType(BottomSheet), findsNothing);
    });
  });

  group('결제수단·카드', () {
    testWidgets('새 결제수단의 종류는 현금·계좌이체와 신용카드 둘뿐이다', (tester) async {
      await pumpSettings(
        tester,
        settings: settingsOf(paymentMethods: const [account]),
      );
      await openMethods(tester);

      await tapShown(tester, find.byKey(const Key('add-payment-method')));
      expect(
        inSheet(find.byKey(const Key('method-kind-account'))),
        findsOneWidget,
      );
      expect(inSheet(find.text('현금·계좌이체')), findsOneWidget);
      expect(
        inSheet(find.byKey(const Key('method-kind-card'))),
        findsOneWidget,
      );
      expect(
        inSheet(find.byKey(const Key('method-kind-autoTransfer'))),
        findsNothing,
      );
    });

    testWidgets('카드를 추가하면 그 카드로 카드 지출과 카드로 쓴 돈을 적고, 요약에 카드별로 보인다', (
      tester,
    ) async {
      final settings = settingsOf(paymentMethods: const [account]);
      final entries = FakeEntriesRepository();
      await pumpSettings(tester, settings: settings, entries: entries);
      await openMethods(tester);

      await tapShown(tester, find.byKey(const Key('add-payment-method')));
      await tester.tap(inSheet(find.byKey(const Key('method-kind-card'))));
      await settle(tester);
      expect(
        inSheet(find.byKey(const Key('method-card-note'))),
        findsOneWidget,
      );
      await saveInSheet(
        tester,
        fieldKey: const Key('method-name'),
        name: '하늘 카드',
        saveKey: const Key('method-save'),
      );

      expect(settings.addedPaymentMethods.single.draft, (
        name: '하늘 카드',
        kind: PaymentKind.card,
      ));
      expect(inMethods(find.text('하늘 카드')), findsOneWidget);

      // 카드 지출: 저번 달에 그 카드로 쓴 돈이 이번 달에 빠져나간다.
      await openEntryForm(tester, EntryKind.cardBill);
      await tester.enterText(
        inEntryForm(find.byKey(const Key('entry-amount'))),
        '320000',
      );
      await tapInEntryForm(tester, const Key('entry-card-method-new-1'));
      await tapInEntryForm(tester, const Key('entry-save'));
      await settleRoute(tester);
      expect(entries.added.single.draft.cardId, 'method-new-1');
      expect(inEntries(find.text('하늘 카드')), findsOneWidget);

      // 카드로 쓴 돈: 이번 달에 쓴 돈은 다음 달 청구 예정이다.
      await openEntryForm(tester, EntryKind.extra);
      await tester.enterText(
        inEntryForm(find.byKey(const Key('entry-amount'))),
        '45000',
      );
      await tester.enterText(
        inEntryForm(find.byKey(const Key('entry-title'))),
        '외식',
      );
      await tapInEntryForm(tester, const Key('entry-method-method-new-1'));
      expect(
        inEntryForm(find.byKey(const Key('entry-card-note'))),
        findsOneWidget,
      );
      await tapInEntryForm(tester, const Key('entry-save'));
      await settleRoute(tester);
      expect(entries.added.last.draft.paymentMethodId, 'method-new-1');

      await openTab(tester, HomeTab.home);
      await tester.ensureVisible(find.byKey(const Key('card-section')));
      await settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('card-method-new-1')),
          matching: find.text('45,000원'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('card-bills')),
          matching: find.text('320,000원'),
        ),
        findsOneWidget,
      );
      // 카드로 쓴 돈은 이번 달 현금 유출이 아니고, 카드 지출만 빠져나간다.
      expect(textOf(tester, const Key('cash-out')), '320,000원');
    });

    testWidgets('카드 이름을 바꾸면 항목·홈 탭에 바뀐 이름으로 보인다', (tester) async {
      final settings = settingsOf();
      await pumpSettings(
        tester,
        settings: settings,
        entries: FakeEntriesRepository({october: cardMonth}),
        templates: FakeTemplatesRepository(const [phoneBill]),
      );
      await openMethods(tester);

      await tapShown(
        tester,
        inMethods(find.byKey(const ValueKey('method-p-shared'))),
      );
      // 고칠 때는 종류를 바꿀 수 없다.
      expect(inSheet(find.byKey(const Key('method-kind-card'))), findsNothing);
      expect(findSentence('종류는 바꿀 수 없어요.'), findsOneWidget);
      await saveInSheet(
        tester,
        fieldKey: const Key('method-name'),
        name: '바다 카드',
        saveKey: const Key('method-save'),
      );
      expect(settings.renamedPaymentMethods.single, (
        ledgerId: 'l1',
        id: 'p-shared',
        name: '바다 카드',
        uid: 'me',
      ));

      await openTab(tester, HomeTab.entries);
      await showEntryTabOf(tester, EntryKind.extra);
      expect(inEntries(find.text('바다 카드')), findsOneWidget);

      await openTab(tester, HomeTab.home);
      await tester.ensureVisible(find.byKey(const Key('card-section')));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('card-p-shared')),
          matching: find.text('바다 카드'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('예전에 숨긴 카드는 새 항목에서 고를 수 없지만 그 카드로 쓴 돈은 카드 사용분 그대로다', (
      tester,
    ) async {
      // 결제수단은 이제 새로 숨기지 않는다(2026-12-16). 예전에 숨긴 문서만 남아 있다.
      final settings = settingsOf(
        paymentMethods: const [
          account,
          PaymentMethod(
            id: 'p-shared',
            name: '공용 카드',
            kind: PaymentKind.card,
            hidden: true,
          ),
        ],
      );
      await pumpSettings(
        tester,
        settings: settings,
        entries: FakeEntriesRepository({october: cardMonth}),
      );
      await openMethods(tester);

      expect(
        find.descendant(
          of: find.byKey(const Key('hidden-payment-methods')),
          matching: find.text('공용 카드'),
        ),
        findsOneWidget,
      );

      await openEntryForm(tester, EntryKind.cardBill);
      expect(
        inEntryForm(find.byKey(const Key('entry-card-p-shared'))),
        findsNothing,
      );
      expect(findSentence('설정에서 신용카드를 먼저 추가해 주세요.'), findsOneWidget);
      await tester.tap(inEntryForm(find.byKey(const Key('entry-close'))));
      await settleRoute(tester);

      await openTab(tester, HomeTab.home);
      expect(textOf(tester, const Key('cash-out')), '0원');
      await tester.ensureVisible(find.byKey(const Key('card-usage')));
      expect(
        find.descendant(
          of: find.byKey(const Key('card-usage')),
          matching: find.text('138,000원'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('보이는 결제수단에는 숨기기가 없고, 예전에 숨긴 것은 다시 보이게만 한다', (tester) async {
      final settings = settingsOf(
        paymentMethods: const [
          account,
          PaymentMethod(
            id: 'p-shared',
            name: '공용 카드',
            kind: PaymentKind.card,
            hidden: true,
          ),
        ],
      );
      await pumpSettings(tester, settings: settings);
      await openMethods(tester);

      await tapShown(
        tester,
        inMethods(find.byKey(const ValueKey('method-p-account'))),
      );
      expect(inSheet(find.byKey(const Key('setting-hide'))), findsNothing);
      expect(inSheet(find.byKey(const Key('setting-show'))), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await settleRoute(tester);

      await tapShown(
        tester,
        inMethods(find.byKey(const ValueKey('method-p-shared'))),
      );
      await tapShown(tester, inSheet(find.byKey(const Key('setting-show'))));

      expect(find.byKey(const Key('hidden-payment-methods')), findsNothing);
      expect(
        inMethods(find.byKey(const ValueKey('method-p-shared'))),
        findsOneWidget,
      );
    });

    testWidgets('보기 전용은 결제수단을 보기만 한다', (tester) async {
      await pumpSettings(tester, ledger: asViewer);
      await openMethods(tester);

      expect(find.byKey(const Key('view-only-notice')), findsOneWidget);
      expect(find.byKey(const Key('add-payment-method')), findsNothing);
    });

    group('지우기', () {
      // 항목 있는 달 목록을 모은 가계부. 지우기 전에 이 달들의 항목을 확인한다.
      final collected = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'me',
        roles: const {'partner-uid': MemberRole.editor},
        months: {october},
      );

      Future<void> openSharedCard(WidgetTester tester) => tapShown(
        tester,
        inMethods(find.byKey(const ValueKey('method-p-shared'))),
      );

      testWidgets('쓰지 않은 결제수단은 확인을 거쳐 지우고, 목록에서 사라지며 지웠다고 알린다', (tester) async {
        final settings = settingsOf();
        await pumpSettings(tester, ledger: collected, settings: settings);
        await openMethods(tester);
        await openSharedCard(tester);

        // 취소하면 지우지 않고 시트에 남는다.
        await tapShown(tester, inSheet(find.byKey(const Key('method-delete'))));
        expect(find.text('공용 카드'), findsWidgets);
        await tapShown(tester, find.byKey(const Key('method-delete-cancel')));
        expect(settings.deletedPaymentMethods, isEmpty);
        expect(inSheet(find.byKey(const Key('method-delete'))), findsOneWidget);

        await tapShown(tester, inSheet(find.byKey(const Key('method-delete'))));
        await tapShown(tester, find.byKey(const Key('method-delete-confirm')));

        expect(settings.deletedPaymentMethods, [
          (ledgerId: 'l1', id: 'p-shared', uid: 'me'),
        ]);
        expect(find.byType(BottomSheet), findsNothing);
        expect(
          inMethods(find.byKey(const ValueKey('method-p-shared'))),
          findsNothing,
        );
        expect(find.byKey(const Key('setting-outcome')), findsOneWidget);
        expect(findSentence('지웠어요.'), findsOneWidget);
      });

      testWidgets('이 결제수단으로 쓴 항목이 있으면 지우지 않고 이유를 알린다', (tester) async {
        final settings = settingsOf();
        await pumpSettings(
          tester,
          ledger: collected,
          settings: settings,
          entries: FakeEntriesRepository({october: cardMonth}),
        );
        await openMethods(tester);
        await openSharedCard(tester);

        await tapShown(tester, inSheet(find.byKey(const Key('method-delete'))));
        await tapShown(tester, find.byKey(const Key('method-delete-confirm')));

        expect(settings.deletedPaymentMethods, isEmpty);
        expect(
          inSheet(find.byKey(const Key('method-delete-problem'))),
          findsOneWidget,
        );
        expect(
          findSentence('쓴 곳이 있어 지울 수 없어요.\n항목·고정 지출·할부를 보고, 휴지통에 든 항목도 세요.'),
          findsOneWidget,
        );
        // 결제수단은 새로 숨기지 않는다(2026-12-16).
        expect(inSheet(find.byKey(const Key('setting-hide'))), findsNothing);
        expect(
          inMethods(find.byKey(const ValueKey('method-p-shared'))),
          findsOneWidget,
        );
      });

      testWidgets('보기 전용은 결제수단 시트를 열 수 없어 지우기 단추도 없다', (tester) async {
        await pumpSettings(tester, ledger: asViewer);
        await openMethods(tester);

        await tester.tap(
          inMethods(find.byKey(const ValueKey('method-p-shared'))),
        );
        await settle(tester);

        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byKey(const Key('method-delete')), findsNothing);
      });
    });
  });

  group('넓은 화면', () {
    testWidgets('옆 탭 막대로 설정을 열고, 목록은 가운데 640폭, 시트는 560폭으로 둔다', (tester) async {
      await pumpSettings(tester, size: tabletSize);

      expect(find.byType(NavigationRail), findsOneWidget);
      await openMethods(tester);

      expect(tester.getSize(inMethods(find.byType(Card)).first).width, 640);

      await tapShown(
        tester,
        inMethods(find.byKey(const ValueKey('method-p-shared'))),
      );
      // 시트 틀은 화면 폭이고, 내용은 가운데 560폭이다.
      expect(tester.getSize(find.byType(SettingSheet)).width, 560);
    });
  });
}

/// [width]×[height] 단색 PNG. 사진 보관함에서 고른 사진 대신 쓴다. 실제 시간에서 불러야 한다(runAsync).
Future<Uint8List> pngOf(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
