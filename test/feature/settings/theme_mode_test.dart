import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/theme/app_theme.dart';
import 'package:shared_ledger/domain/model/app_theme_mode.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/settings/settings_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const asViewer = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'partner-uid',
  roles: {'me': MemberRole.viewer},
);

/// 앱을 띄우고 설정 탭을 연다.
Future<void> pumpSettings(
  WidgetTester tester, {
  required FakeThemeModeRepository themeMode,
  Ledger ledger = mine,
  Size size = phoneSize,
}) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
    themeMode: themeMode,
    size: size,
  );
  await openTab(tester, HomeTab.settings);
}

Key themeModeKey(AppThemeMode mode) => Key('theme-mode-${mode.name}');

Future<void> chooseThemeMode(WidgetTester tester, AppThemeMode mode) =>
    tapVisible(tester, themeModeKey(mode));

/// MaterialApp에 넘긴 테마 모드.
ThemeMode appThemeMode(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;

/// 화면을 그리는 밝기. 테마가 바뀌는 애니메이션이 끝난 뒤의 값이다.
Brightness screenBrightness(WidgetTester tester, Finder finder) =>
    Theme.of(tester.element(finder)).brightness;

SegmentedButton<AppThemeMode> themeModeButton(WidgetTester tester) => tester
    .widget<SegmentedButton<AppThemeMode>>(find.byKey(const Key('theme-mode')));

void setDeviceBrightness(WidgetTester tester, Brightness brightness) {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

void main() {
  group('설정 탭에서 앱 테마 고르기', () {
    testWidgets('라이트·다크·시스템을 고르면 앱 전체에 바로 반영하고 기기에 저장한다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      final themeMode = FakeThemeModeRepository();
      await pumpSettings(tester, themeMode: themeMode);
      final settings = find.byType(SettingsScreen);

      await chooseThemeMode(tester, AppThemeMode.dark);
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(screenBrightness(tester, settings), Brightness.dark);
      expect(themeMode.stored, AppThemeMode.dark);

      await chooseThemeMode(tester, AppThemeMode.light);
      expect(appThemeMode(tester), ThemeMode.light);
      expect(screenBrightness(tester, settings), Brightness.light);
      expect(themeMode.stored, AppThemeMode.light);

      await chooseThemeMode(tester, AppThemeMode.system);
      expect(appThemeMode(tester), ThemeMode.system);
      expect(screenBrightness(tester, settings), Brightness.light);
      expect(themeMode.stored, AppThemeMode.system);
      expect(themeMode.saves, [
        AppThemeMode.dark,
        AppThemeMode.light,
        AppThemeMode.system,
      ]);
    });

    testWidgets('시스템을 고른 채 기기 밝기를 바꾸면 따라 바뀐다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      // 처음 값이 시스템이 아니어야 고른 것이 반영됐는지 볼 수 있다.
      final themeMode = FakeThemeModeRepository(AppThemeMode.light);
      await pumpSettings(tester, themeMode: themeMode);
      await chooseThemeMode(tester, AppThemeMode.system);
      final settings = find.byType(SettingsScreen);
      expect(screenBrightness(tester, settings), Brightness.light);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await settle(tester);

      expect(appThemeMode(tester), ThemeMode.system);
      expect(screenBrightness(tester, settings), Brightness.dark);
    });

    testWidgets('다크를 고르면 기기가 라이트여도 시스템 바를 어두운 테마에 맞춘다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      await pumpSettings(tester, themeMode: FakeThemeModeRepository());

      await chooseThemeMode(tester, AppThemeMode.dark);

      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
      );
      expect(region.value, appSystemOverlayStyle(Brightness.dark));
    });

    testWidgets('고른 앱 테마는 앱을 다시 띄워도 그대로다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      final themeMode = FakeThemeModeRepository();
      await pumpSettings(tester, themeMode: themeMode);
      await chooseThemeMode(tester, AppThemeMode.dark);

      // 앞의 ProviderScope를 없애고 같은 기기 저장소로 새로 띄운다.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSettings(tester, themeMode: themeMode);

      expect(themeMode.loads, 2);
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(
        screenBrightness(tester, find.byType(SettingsScreen)),
        Brightness.dark,
      );
      await scrollTo(tester, themeModeKey(AppThemeMode.dark));
      expect(themeModeButton(tester).selected, {AppThemeMode.dark});
    });

    testWidgets('저장하는 동안에는 다시 고를 수 없고, 끝나면 다시 고를 수 있다', (tester) async {
      final hold = Completer<void>();
      final themeMode = FakeThemeModeRepository()..holdSave = hold.future;
      await pumpSettings(tester, themeMode: themeMode);

      await chooseThemeMode(tester, AppThemeMode.dark);

      expect(appThemeMode(tester), ThemeMode.dark);
      expect(themeModeButton(tester).onSelectionChanged, isNull);

      hold.complete();
      await settle(tester);

      expect(themeModeButton(tester).onSelectionChanged, isNotNull);
      expect(themeMode.stored, AppThemeMode.dark);
    });

    testWidgets('저장하지 못하면 앞의 앱 테마로 돌아가고 알린다', (tester) async {
      final themeMode = FakeThemeModeRepository(AppThemeMode.light)
        ..failNextSave = true;
      await pumpSettings(tester, themeMode: themeMode);

      await chooseThemeMode(tester, AppThemeMode.dark);

      expect(themeMode.saves, [AppThemeMode.dark]);
      expect(appThemeMode(tester), ThemeMode.light);
      expect(themeModeButton(tester).selected, {AppThemeMode.light});
      expect(find.byKey(const Key('theme-mode-failure')), findsOneWidget);
      expect(findSentence('앱 테마를 저장하지 못했어요.\n다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('저장을 기다리는 동안 맨 위로 스크롤해 줄이 사라져도 실패를 알린다', (tester) async {
      // 휴대폰 크기에서는 맨 위로 올려도 앱 테마 줄이 목록의 캐시 안에 남는다.
      // 좁은 화면에 글자가 크면(위의 위아래 배치 테스트와 같은 조건) 줄이 캐시 밖으로 나가 버려진다.
      // 설정 목록에서 빈 상대 줄이 빠져 짧아졌으므로(2026-12-09) 화면을 더 낮춰 거리를 벌린다.
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final hold = Completer<void>();
      final themeMode = FakeThemeModeRepository(AppThemeMode.light)
        ..failNextSave = true
        ..holdSave = hold.future;
      await pumpSettings(
        tester,
        themeMode: themeMode,
        size: const Size(320, 420),
      );
      await chooseThemeMode(tester, AppThemeMode.dark);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await settle(tester);
      // 목록이 화면 밖으로 멀리 나간 앱 테마 줄을 버렸는지(캐시에도 없는지) 먼저 확인한다.
      expect(
        find.byKey(const Key('theme-mode'), skipOffstage: false),
        findsNothing,
      );

      hold.complete();
      await settle(tester);

      expect(appThemeMode(tester), ThemeMode.light);
      expect(find.byKey(const Key('theme-mode-failure')), findsOneWidget);
    });

    testWidgets('보기 전용 구성원도 앱 테마를 고를 수 있다', (tester) async {
      final themeMode = FakeThemeModeRepository();
      await pumpSettings(tester, themeMode: themeMode, ledger: asViewer);

      await chooseThemeMode(tester, AppThemeMode.dark);

      expect(appThemeMode(tester), ThemeMode.dark);
      expect(themeMode.stored, AppThemeMode.dark);
    });

    testWidgets('휴대폰 폭에서는 세 선택지를 한 줄에 두고, 누를 자리는 높이 48 이상이다', (tester) async {
      await pumpSettings(tester, themeMode: FakeThemeModeRepository());
      await scrollTo(tester, themeModeKey(AppThemeMode.dark));

      expect(themeModeButton(tester).direction, Axis.horizontal);
      expect(themeModeButton(tester).showSelectedIcon, isFalse);
      for (final mode in AppThemeMode.values) {
        final segment = find.ancestor(
          of: find.byKey(themeModeKey(mode)),
          matching: find.byType(TextButton),
        );
        expect(tester.getSize(segment).height, greaterThanOrEqualTo(48));
      }
    });

    // 갤럭시처럼 폭이 384보다 좁은 휴대폰에서 선택지가 세로로 꺾였다(2026-12-11).
    testWidgets('폭 320에서도 한 줄에 두고, 선택된 \'시스템\'이 두 줄로 꺾이지 않는다', (tester) async {
      await pumpSettings(
        tester,
        themeMode: FakeThemeModeRepository(AppThemeMode.system),
        size: const Size(320, 640),
      );
      await scrollTo(tester, themeModeKey(AppThemeMode.system));
      expect(themeModeButton(tester).selected, {AppThemeMode.system});
      expect(themeModeButton(tester).direction, Axis.horizontal);

      // 그려진 글자 높이를 같은 글자를 폭 제한 없이 한 줄로 잰 높이와 비교한다. 두 줄이면 더 높다.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byKey(themeModeKey(AppThemeMode.system)),
      );
      final oneLine = TextPainter(
        text: paragraph.text,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
      )..layout();
      addTearDown(oneLine.dispose);
      expect(paragraph.size.height, oneLine.height);
    });

    testWidgets('고른 선택지는 바탕색만이 아니라 굵은 글자로도 알린다', (tester) async {
      await pumpSettings(
        tester,
        themeMode: FakeThemeModeRepository(AppThemeMode.dark),
      );
      await scrollTo(tester, themeModeKey(AppThemeMode.dark));

      FontWeight? weightOf(AppThemeMode mode) =>
          tester.widget<Text>(find.byKey(themeModeKey(mode))).style?.fontWeight;
      expect(weightOf(AppThemeMode.dark), FontWeight.w800);
      expect(weightOf(AppThemeMode.light), FontWeight.w500);
      expect(weightOf(AppThemeMode.system), FontWeight.w500);
    });

    testWidgets('좁은 화면에 글자가 크면 선택지를 위아래로 놓고 고를 수 있다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final themeMode = FakeThemeModeRepository();
      await pumpSettings(
        tester,
        themeMode: themeMode,
        size: const Size(320, 640),
      );
      await scrollTo(tester, themeModeKey(AppThemeMode.dark));

      expect(themeModeButton(tester).direction, Axis.vertical);
      for (final mode in AppThemeMode.values) {
        final segment = find.ancestor(
          of: find.byKey(themeModeKey(mode)),
          matching: find.byType(TextButton),
        );
        expect(tester.getSize(segment).height, greaterThanOrEqualTo(48));
      }

      await chooseThemeMode(tester, AppThemeMode.dark);

      expect(appThemeMode(tester), ThemeMode.dark);
      expect(themeMode.stored, AppThemeMode.dark);
    });
  });

  group('앱을 켤 때의 앱 테마', () {
    testWidgets('로그인 전 첫 프레임부터 기기에 저장한 앱 테마로 그린다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      final themeMode = FakeThemeModeRepository(AppThemeMode.dark);

      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
        themeMode: themeMode,
        settleAfterPump: false,
      );

      expect(themeMode.loads, 1);
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(
        screenBrightness(tester, find.byType(Navigator).first),
        Brightness.dark,
      );
    });

    testWidgets('저장한 값이 없으면 시스템으로 시작한다', (tester) async {
      setDeviceBrightness(tester, Brightness.dark);
      final themeMode = FakeThemeModeRepository();

      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
        themeMode: themeMode,
        settleAfterPump: false,
      );

      expect(themeMode.loads, 1);
      expect(appThemeMode(tester), ThemeMode.system);
      expect(
        screenBrightness(tester, find.byType(Navigator).first),
        Brightness.dark,
      );
    });

    testWidgets('기기에서 읽지 못하면 시스템으로 시작하고 저장한 값은 그대로 둔다', (tester) async {
      setDeviceBrightness(tester, Brightness.light);
      final themeMode = FakeThemeModeRepository(AppThemeMode.dark)
        ..failNextLoad = true;

      await pumpApp(
        tester,
        auth: FakeAuthRepository(),
        ledgers: FakeLedgerRepository(),
        themeMode: themeMode,
        settleAfterPump: false,
      );

      expect(themeMode.loads, 1);
      expect(appThemeMode(tester), ThemeMode.system);
      expect(
        screenBrightness(tester, find.byType(Navigator).first),
        Brightness.light,
      );
      expect(themeMode.saves, isEmpty);
      expect(themeMode.stored, AppThemeMode.dark);
    });
  });
}
