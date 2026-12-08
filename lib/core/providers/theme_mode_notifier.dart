import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/app_theme_mode.dart';
import 'usecases.dart';

/// 앱을 켤 때 기기에서 읽은 앱 테마. 앱 시작점이 첫 화면을 그리기 전에 읽어 넣는다(lib/di.dart의 `themeModeOverrides`).
///
/// 넣지 않으면 저장한 값이 없을 때처럼 시스템이다.
final initialThemeModeProvider = Provider<AppThemeMode>(
  (ref) => AppThemeMode.system,
);

/// 앱 테마를 저장하지 못한 까닭. 화면 문구는 View가 정한다.
enum ThemeModeFailure { notSaved }

/// 지금 앱 테마와 저장 중인지.
@immutable
class ThemeModeState {
  const ThemeModeState({required this.mode, this.saving = false});

  final AppThemeMode mode;

  /// 고른 값을 기기에 저장하는 중. 이 동안에는 다시 고를 수 없다.
  final bool saving;

  @override
  bool operator ==(Object other) =>
      other is ThemeModeState && other.mode == mode && other.saving == saving;

  @override
  int get hashCode => Object.hash(mode, saving);
}

/// 앱 전체가 보는 앱 테마. 앱이 살아 있는 동안 유지된다.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeModeState>(
  ThemeModeNotifier.new,
);

/// 앱 테마를 고르고 기기에 저장한다. 처음 값은 앱 시작점이 읽어 둔 값이다.
class ThemeModeNotifier extends Notifier<ThemeModeState> {
  @override
  ThemeModeState build() =>
      ThemeModeState(mode: ref.watch(initialThemeModeProvider));

  /// [mode]로 바꾸고 저장한다. 저장이 끝나기 전에 화면에 바로 반영한다.
  ///
  /// 지금과 같은 값이거나 앞의 저장이 아직 끝나지 않았으면 아무것도 하지 않는다.
  /// 저장하지 못하면 앞의 값으로 되돌리고 [ThemeModeFailure.notSaved]를 돌려준다. 그 밖에는 null이다.
  Future<ThemeModeFailure?> select(AppThemeMode mode) async {
    if (state.saving || state.mode == mode) return null;
    final previous = state.mode;
    state = ThemeModeState(mode: mode, saving: true);
    try {
      await ref.read(themeModeUseCasesProvider).saveThemeMode(mode);
      if (!ref.mounted) return null;
      state = ThemeModeState(mode: mode);
      return null;
    } on Exception {
      // 기기 저장소의 오류 내용은 남기지 않는다.
      debugPrint('앱 테마를 저장하지 못했다');
      if (!ref.mounted) return null;
      state = ThemeModeState(mode: previous);
      return ThemeModeFailure.notSaved;
    }
  }
}
