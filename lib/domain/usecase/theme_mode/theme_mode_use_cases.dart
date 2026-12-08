import '../../repository/theme_mode_repository.dart';
import 'load_theme_mode_use_case.dart';
import 'save_theme_mode_use_case.dart';

/// 앱 테마 UseCase 묶음. 앱 시작점이 처음 값을 읽고, 앱 테마 Notifier가 고른 값을 저장한다.
class ThemeModeUseCases {
  ThemeModeUseCases(ThemeModeRepository themeMode)
    : loadThemeMode = LoadThemeModeUseCase(themeMode),
      saveThemeMode = SaveThemeModeUseCase(themeMode);

  final LoadThemeModeUseCase loadThemeMode;
  final SaveThemeModeUseCase saveThemeMode;
}
