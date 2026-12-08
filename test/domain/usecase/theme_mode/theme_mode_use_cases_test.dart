import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/app_theme_mode.dart';
import 'package:shared_ledger/domain/usecase/theme_mode/theme_mode_use_cases.dart';

import '../../../../testing/fakes.dart';

void main() {
  group('앱 테마 읽기', () {
    test('기기에 저장한 값을 돌려준다', () async {
      final themeMode = FakeThemeModeRepository(AppThemeMode.dark);

      final mode = await ThemeModeUseCases(themeMode).loadThemeMode();

      expect(mode, AppThemeMode.dark);
      expect(themeMode.loads, 1);
    });

    test('저장소가 읽지 못하면 그 오류를 그대로 던진다', () async {
      final themeMode = FakeThemeModeRepository()..failNextLoad = true;

      await expectLater(
        ThemeModeUseCases(themeMode).loadThemeMode(),
        throwsA(isA<FakeFailure>()),
      );
    });
  });

  group('앱 테마 저장', () {
    test('고른 값을 저장소에 넘긴다', () async {
      final themeMode = FakeThemeModeRepository();

      await ThemeModeUseCases(themeMode).saveThemeMode(AppThemeMode.light);

      expect(themeMode.saves, [AppThemeMode.light]);
      expect(themeMode.stored, AppThemeMode.light);
    });

    test('저장소가 저장하지 못하면 그 오류를 그대로 던진다', () async {
      final themeMode = FakeThemeModeRepository()..failNextSave = true;

      await expectLater(
        ThemeModeUseCases(themeMode).saveThemeMode(AppThemeMode.dark),
        throwsA(isA<FakeFailure>()),
      );
      expect(themeMode.stored, AppThemeMode.system);
    });
  });
}
