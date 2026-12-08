import '../../model/app_theme_mode.dart';
import '../../repository/theme_mode_repository.dart';

/// 고른 앱 테마를 기기에 저장한다. 저장소의 실패는 그대로 던진다.
class SaveThemeModeUseCase {
  const SaveThemeModeUseCase(this._themeMode);

  final ThemeModeRepository _themeMode;

  Future<void> call(AppThemeMode mode) => _themeMode.save(mode);
}
