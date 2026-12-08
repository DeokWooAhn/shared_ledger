import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/theme_mode_notifier.dart';
import 'package:shared_ledger/domain/model/app_theme_mode.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

void main() {
  test('처음 값은 앱을 켤 때 기기에서 읽은 값이다', () {
    final container = createContainer(
      themeMode: FakeThemeModeRepository(AppThemeMode.dark),
    );

    expect(
      container.read(themeModeProvider),
      const ThemeModeState(mode: AppThemeMode.dark),
    );
  });

  test('고르면 저장이 끝나기 전에 바로 바뀌고, 저장이 끝나면 저장 중이 풀린다', () async {
    final hold = Completer<void>();
    final themeMode = FakeThemeModeRepository()..holdSave = hold.future;
    final container = createContainer(themeMode: themeMode);
    final states = recordStates(container, themeModeProvider);

    final saving = container
        .read(themeModeProvider.notifier)
        .select(AppThemeMode.dark);
    await pumpEventQueue();

    expect(
      container.read(themeModeProvider),
      const ThemeModeState(mode: AppThemeMode.dark, saving: true),
    );
    expect(themeMode.stored, AppThemeMode.system);

    hold.complete();
    expect(await saving, isNull);

    expect(states, const [
      ThemeModeState(mode: AppThemeMode.dark, saving: true),
      ThemeModeState(mode: AppThemeMode.dark),
    ]);
    expect(themeMode.saves, [AppThemeMode.dark]);
    expect(themeMode.stored, AppThemeMode.dark);
  });

  test('지금과 같은 값을 고르면 저장하지 않는다', () async {
    final themeMode = FakeThemeModeRepository(AppThemeMode.light);
    final container = createContainer(themeMode: themeMode);
    final states = recordStates(container, themeModeProvider);

    final failure = await container
        .read(themeModeProvider.notifier)
        .select(AppThemeMode.light);

    expect(failure, isNull);
    expect(themeMode.saves, isEmpty);
    expect(states, isEmpty);
  });

  test('저장하는 동안 다시 고르면 무시하고 처음 고른 값만 저장한다', () async {
    final hold = Completer<void>();
    final themeMode = FakeThemeModeRepository()..holdSave = hold.future;
    final container = createContainer(themeMode: themeMode);
    final notifier = container.read(themeModeProvider.notifier);

    final first = notifier.select(AppThemeMode.dark);
    final second = await notifier.select(AppThemeMode.light);
    hold.complete();
    await first;

    expect(second, isNull);
    expect(themeMode.saves, [AppThemeMode.dark]);
    expect(
      container.read(themeModeProvider),
      const ThemeModeState(mode: AppThemeMode.dark),
    );
  });

  test('저장하지 못하면 앞의 값으로 되돌리고 저장 실패를 돌려준다', () async {
    final themeMode = FakeThemeModeRepository(AppThemeMode.light)
      ..failNextSave = true;
    final container = createContainer(themeMode: themeMode);
    final states = recordStates(container, themeModeProvider);

    final failure = await container
        .read(themeModeProvider.notifier)
        .select(AppThemeMode.dark);

    expect(failure, ThemeModeFailure.notSaved);
    expect(states, const [
      ThemeModeState(mode: AppThemeMode.dark, saving: true),
      ThemeModeState(mode: AppThemeMode.light),
    ]);
    expect(themeMode.stored, AppThemeMode.light);
  });

  test('저장에 실패한 뒤 다시 고르면 다시 저장한다', () async {
    final themeMode = FakeThemeModeRepository(AppThemeMode.light)
      ..failNextSave = true;
    final container = createContainer(themeMode: themeMode);
    final notifier = container.read(themeModeProvider.notifier);
    await notifier.select(AppThemeMode.dark);

    final failure = await notifier.select(AppThemeMode.dark);

    expect(failure, isNull);
    expect(themeMode.saves, [AppThemeMode.dark, AppThemeMode.dark]);
    expect(themeMode.stored, AppThemeMode.dark);
    expect(
      container.read(themeModeProvider),
      const ThemeModeState(mode: AppThemeMode.dark),
    );
  });
}
