import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/model/app_theme_mode.dart';
import '../../domain/repository/theme_mode_repository.dart';

/// 앱 테마를 저장하는 기기 저장소 키. 기기 하나에 하나다(로그인·가계부와 상관없다).
const themeModePreferenceKey = 'app_theme_mode';

/// 저장한 값 → 앱 테마. 키가 없거나, 모르는 글자이거나, 글자가 아니면 [AppThemeMode.system]이다.
AppThemeMode themeModeFromPreference(Object? value) => switch (value) {
  'light' => AppThemeMode.light,
  'dark' => AppThemeMode.dark,
  'system' => AppThemeMode.system,
  _ => AppThemeMode.system,
};

/// 앱 테마 → 저장할 값. enum 이름이 바뀌어도 저장한 값이 그대로이도록 직접 적는다.
String themeModePreferenceOf(AppThemeMode mode) => switch (mode) {
  AppThemeMode.light => 'light',
  AppThemeMode.dark => 'dark',
  AppThemeMode.system => 'system',
};

/// [ThemeModeRepository]의 기기 저장 구현(`shared_preferences`).
///
/// [preferences]를 넘기면 그것을 쓰고(테스트), 생략하면 플랫폼 저장소를 쓴다.
class SharedPreferencesThemeModeRepository implements ThemeModeRepository {
  SharedPreferencesThemeModeRepository({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<AppThemeMode> load() async {
    // 저장한 값이 글자가 아니면(예전 버전이나 다른 코드가 같은 키에 남긴 값) 플러그인이 해석하다 TypeError를 던진다.
    // 우리 코드의 버그가 아니고, 여기서 놓치면 첫 화면을 그리기 전이라 앱이 아예 뜨지 않는다.
    // 그래서 이 한 곳만 Error를 좁게 잡아 시스템으로 둔다(AGENTS.md 'Dart 작성 규칙'의 기록된 예외). 다른 실패는 그대로 던진다.
    try {
      return themeModeFromPreference(
        await _preferences.getString(themeModePreferenceKey),
      );
    } on TypeError {
      return AppThemeMode.system;
    }
  }

  @override
  Future<void> save(AppThemeMode mode) => _preferences.setString(
    themeModePreferenceKey,
    themeModePreferenceOf(mode),
  );
}
