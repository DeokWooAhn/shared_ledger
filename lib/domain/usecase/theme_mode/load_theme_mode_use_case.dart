import '../../model/app_theme_mode.dart';
import '../../repository/theme_mode_repository.dart';

/// 기기에 저장한 앱 테마를 읽는다. 저장한 적이 없으면 시스템이다. 저장소의 실패는 그대로 던진다.
class LoadThemeModeUseCase {
  const LoadThemeModeUseCase(this._themeMode);

  final ThemeModeRepository _themeMode;

  Future<AppThemeMode> call() => _themeMode.load();
}
