import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/app_preferences/shared_preferences_entry_preferences_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final values = <String, Object?>{};

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async {
    expect(allowList, hasLength(1));
    return {for (final key in allowList!) key: values[key]};
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  test('계정·가계부마다 마지막 수단만 기억하고 원문 식별자를 키에 넣지 않는다', () async {
    final preferences = _Preferences();
    final repo = SharedPreferencesEntryPreferencesRepository(
      preferences: preferences,
    );
    for (final id in ['bank', 'card']) {
      await repo.save(
        uid: 'sample-user',
        ledgerId: 'sample-book',
        methodId: id,
      );
    }
    expect(preferences.values.keys.single, isNot(contains('sample-user')));
    expect(preferences.values.keys.single, isNot(contains('sample-book')));
    expect(preferences.values.values.single, 'card');
    expect(await repo.load(uid: 'other-user', ledgerId: 'sample-book'), isNull);
    expect(await repo.load(uid: 'sample-user', ledgerId: 'other-book'), isNull);
    final reopened = SharedPreferencesEntryPreferencesRepository(
      preferences: preferences,
    );
    expect(
      await reopened.load(uid: 'sample-user', ledgerId: 'sample-book'),
      'card',
    );
    preferences.values[preferences.values.keys.single] = 42;
    expect(
      await reopened.load(uid: 'sample-user', ledgerId: 'sample-book'),
      isNull,
    );
  });
}
