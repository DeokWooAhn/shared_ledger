import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/app_preferences/shared_preferences_theme_mode_repository.dart';
import 'package:shared_ledger/domain/model/app_theme_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 기기 저장소를 메모리로 대신한다. 앱 테마 저장소가 쓰는 읽기·쓰기만 흉내 낸다.
///
/// 실제 플러그인처럼, 글자가 아닌 값을 [getString]으로 읽으면 [TypeError]를 던진다.
class _MemoryPreferences extends Fake implements SharedPreferencesAsync {
  _MemoryPreferences({
    Map<String, Object?> values = const {},
    this.readError,
    this.writeError,
  }) : values = {...values};

  final Map<String, Object?> values;

  /// 값을 넣으면 읽기가 이 오류로 실패한다(Exception이든 Error든).
  final Object? readError;

  /// 값을 넣으면 쓰기가 이 오류로 실패한다.
  final Exception? writeError;

  /// 읽은 키.
  final readKeys = <String>[];

  @override
  Future<String?> getString(String key) async {
    readKeys.add(key);
    if (readError case final error?) throw error;
    return switch (values[key]) {
      null => null,
      final String text => text,
      _ => throw TypeError(),
    };
  }

  @override
  Future<void> setString(String key, String value) async {
    if (writeError case final error?) throw error;
    values[key] = value;
  }
}

class _StorageFailure implements Exception {
  const _StorageFailure();
}

void main() {
  group('읽기', () {
    test('저장한 적이 없으면 시스템이다', () async {
      final repository = SharedPreferencesThemeModeRepository(
        preferences: _MemoryPreferences(),
      );

      expect(await repository.load(), AppThemeMode.system);
    });

    test('앱 테마 키 하나만 읽는다', () async {
      final preferences = _MemoryPreferences(
        values: {'app_theme_mode': 'dark', 'other': 'light'},
      );

      await SharedPreferencesThemeModeRepository(
        preferences: preferences,
      ).load();

      expect(preferences.readKeys, ['app_theme_mode']);
    });

    test('모르는 글자가 저장돼 있으면 시스템이다', () async {
      for (final value in ['sepia', 'Dark', '']) {
        final repository = SharedPreferencesThemeModeRepository(
          preferences: _MemoryPreferences(values: {'app_theme_mode': value}),
        );

        expect(await repository.load(), AppThemeMode.system, reason: value);
      }
    });

    test('글자가 아닌 값이 저장돼 있어도 죽지 않고 시스템이다', () async {
      for (final value in <Object>[
        1,
        true,
        1.5,
        ['dark'],
      ]) {
        final repository = SharedPreferencesThemeModeRepository(
          preferences: _MemoryPreferences(values: {'app_theme_mode': value}),
        );

        expect(await repository.load(), AppThemeMode.system, reason: '$value');
      }
    });

    test('플러그인이 저장한 값을 해석하다 TypeError를 던지면 죽지 않고 시스템이다', () async {
      final repository = SharedPreferencesThemeModeRepository(
        preferences: _MemoryPreferences(
          values: {'app_theme_mode': 'dark'},
          readError: TypeError(),
        ),
      );

      await expectLater(repository.load(), completion(AppThemeMode.system));
    });

    test('기기 저장소를 읽지 못하면 그 오류를 그대로 던진다', () async {
      final repository = SharedPreferencesThemeModeRepository(
        preferences: _MemoryPreferences(readError: const _StorageFailure()),
      );

      await expectLater(repository.load(), throwsA(isA<_StorageFailure>()));
    });

    test('TypeError가 아닌 오류는 숨기지 않고 그대로 던진다', () async {
      final repository = SharedPreferencesThemeModeRepository(
        preferences: _MemoryPreferences(readError: StateError('테스트')),
      );

      await expectLater(repository.load(), throwsA(isA<StateError>()));
    });
  });

  group('저장', () {
    test('라이트·다크·시스템을 정해진 글자로 저장하고 같은 값으로 다시 읽는다', () async {
      const stored = {
        AppThemeMode.light: 'light',
        AppThemeMode.dark: 'dark',
        AppThemeMode.system: 'system',
      };
      for (final MapEntry(key: mode, value: text) in stored.entries) {
        // 저장 전 값이 기대값과 같지 않게 다른 값에서 시작한다.
        final preferences = _MemoryPreferences(
          values: {
            'app_theme_mode': mode == AppThemeMode.dark ? 'light' : 'dark',
          },
        );
        final repository = SharedPreferencesThemeModeRepository(
          preferences: preferences,
        );

        await repository.save(mode);

        expect(preferences.values, {'app_theme_mode': text});
        expect(await repository.load(), mode);
      }
    });

    test('기기 저장소에 쓰지 못하면 그 오류를 그대로 던진다', () async {
      final preferences = _MemoryPreferences(
        values: {'app_theme_mode': 'light'},
        writeError: const _StorageFailure(),
      );
      final repository = SharedPreferencesThemeModeRepository(
        preferences: preferences,
      );

      await expectLater(
        repository.save(AppThemeMode.dark),
        throwsA(isA<_StorageFailure>()),
      );
      expect(preferences.values, {'app_theme_mode': 'light'});
    });
  });
}
