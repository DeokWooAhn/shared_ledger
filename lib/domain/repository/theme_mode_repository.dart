import '../model/app_theme_mode.dart';

/// 기기에 저장한 앱 테마. 로그인·가계부와 상관없이 기기 하나에 값 하나다.
abstract interface class ThemeModeRepository {
  /// 저장한 앱 테마를 읽는다. 저장한 적이 없거나 알 수 없는 값이면 [AppThemeMode.system]이다.
  /// 기기 저장소를 읽지 못하면 그 오류를 그대로 던진다.
  Future<AppThemeMode> load();

  /// [mode]를 저장한다. 저장이 끝날 때까지 기다리고, 실패하면 그 오류를 그대로 던진다.
  Future<void> save(AppThemeMode mode);
}
