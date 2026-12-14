import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/theme/app_theme.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/feature/entries/date_pick_sheet.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

// 2026-12-25(금)는 성탄절이다. 2026-12-13·20·27은 일요일, 12-12·19·26은 토요일이다.
final holidays2026 = FakeHolidaysRepository({
  2026: const Holidays({'2026-12-25': '성탄절'}),
});

/// 단추로 날짜 고르기 시트를 열고, 닫힐 때 돌려준 날을 [onResult]로 넘긴다.
/// 고를 수 있는 날은 11월 1일부터 12월 28일까지이고, 오늘은 12월 10일이다.
/// [first]·[last]를 주면 고를 수 있는 날을 그 범위로 바꾼다.
Future<void> pumpSheet(
  WidgetTester tester, {
  required ValueChanged<DateTime?> onResult,
  DateTime? initial,
  DateTime? first,
  DateTime? last,
  FakeHolidaysRepository? holidays,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      // 공휴일 공급자는 로그인한 사람만 읽는다.
      container: createContainer(
        auth: FakeAuthRepository(signedIn: const AuthUser(uid: 'me')),
        holidays: holidays ?? holidays2026,
      ),
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open'),
                onPressed: () async => onResult(
                  await showDatePickSheet(
                    context,
                    initial: initial ?? DateTime(2026, 12, 3),
                    first: first ?? DateTime(2026, 11),
                    last: last ?? DateTime(2026, 12, 28),
                    today: DateTime(2026, 12, 10),
                    title: '쓴 날',
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

Finder cell(String date) => find.byKey(Key('date-pick-$date'));

/// [date] 칸의 날짜 숫자 색.
Color? numberColor(WidgetTester tester, String date, int day) => tester
    .widget<Text>(find.descendant(of: cell(date), matching: find.text('$day')))
    .style
    ?.color;

void main() {
  testWidgets('제목과 고른 날의 달로 열고, 칸을 누르면 그 날을 돌려주며 닫힌다', (tester) async {
    DateTime? result;
    await pumpSheet(tester, onResult: (date) => result = date);

    expect(find.text('쓴 날'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('date-pick-month'))).data,
      '2026년 12월',
    );
    await tester.tap(cell('2026-12-18'));
    await tester.pumpAndSettle();

    expect(result, DateTime(2026, 12, 18));
    expect(find.byKey(const Key('date-pick-month')), findsNothing);
  });

  testWidgets('일요일·공휴일은 빨강, 토요일은 파랑이다', (tester) async {
    await pumpSheet(tester, onResult: (_) {});
    final context = tester.element(find.byKey(const Key('date-pick-month')));
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;

    expect(numberColor(tester, '2026-12-13', 13), scheme.error);
    expect(numberColor(tester, '2026-12-25', 25), scheme.error);
    expect(numberColor(tester, '2026-12-19', 19), colors.accentText);
    expect(numberColor(tester, '2026-12-17', 17), scheme.onSurface);
    // 고른 날과 오늘은 요일 색보다 먼저다.
    expect(numberColor(tester, '2026-12-03', 3), scheme.onPrimary);
    expect(numberColor(tester, '2026-12-10', 10), colors.accentText);
  });

  testWidgets('공휴일을 받지 못했으면 일요일만 빨갛다', (tester) async {
    await pumpSheet(
      tester,
      onResult: (_) {},
      holidays: FakeHolidaysRepository(),
    );
    final context = tester.element(find.byKey(const Key('date-pick-month')));
    final scheme = Theme.of(context).colorScheme;

    expect(numberColor(tester, '2026-12-13', 13), scheme.error);
    expect(numberColor(tester, '2026-12-25', 25), scheme.onSurface);
  });

  testWidgets('범위 밖 날은 눌러도 닫히지 않고, 달 단추는 범위 끝에서 막힌다', (tester) async {
    var closed = false;
    await pumpSheet(tester, onResult: (_) => closed = true);
    IconButton button(String key) =>
        tester.widget<IconButton>(find.byKey(Key(key)));

    // 12월이 범위의 마지막 달이라 다음 달로 갈 수 없다.
    expect(button('date-pick-next').onPressed, isNull);
    await tester.tap(find.byKey(const Key('date-pick-prev')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('date-pick-month'))).data,
      '2026년 11월',
    );
    // 11월이 범위의 첫 달이라 이전 달로 갈 수 없다.
    expect(button('date-pick-prev').onPressed, isNull);
    expect(button('date-pick-next').onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('date-pick-next')));
    await tester.pumpAndSettle();
    // 12월 29일부터는 범위 밖이다.
    await tester.tap(cell('2026-12-30'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.byKey(const Key('date-pick-month')), findsOneWidget);
  });

  testWidgets('공휴일 이름은 화면에 적지 않고 빨간색으로만 보인다', (tester) async {
    await pumpSheet(
      tester,
      onResult: (_) {},
      initial: DateTime(2026, 10, 15),
      first: DateTime(2026, 10),
      last: DateTime(2026, 10, 31),
      holidays: FakeHolidaysRepository({
        2026: const Holidays({'2026-10-03': '개천절', '2026-10-09': '한글날'}),
      }),
    );

    expect(find.textContaining('개천절'), findsNothing);
    expect(find.textContaining('한글날'), findsNothing);
  });

  testWidgets('화면 읽기 도구는 칸마다 날짜·요일·공휴일을 읽고 고른 날을 알린다', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpSheet(tester, onResult: (_) {}, initial: DateTime(2026, 12, 25));

    expect(
      tester.getSemantics(cell('2026-12-25')),
      isSemantics(
        label: '12월 25일 금요일 성탄절',
        isButton: true,
        isSelected: true,
        isEnabled: true,
        hasEnabledState: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(cell('2026-12-10')),
      isSemantics(label: '12월 10일 목요일 오늘', isSelected: false),
    );
    expect(tester.getSize(cell('2026-12-10')).height, greaterThanOrEqualTo(48));
    semantics.dispose();
  });
}
