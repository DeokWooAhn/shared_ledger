import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/repository/entry_preferences_repository.dart';

/// 앱을 다시 켜도 같은 키를 만들되 계정과 가계부 식별자는 그대로 남기지 않는다.
/// FNV-1a는 기기 설정 키를 구분하는 데만 사용한다.
String _key(String uid, String ledgerId) {
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.from(1099511628211);
  for (final byte in utf8.encode(jsonEncode([uid, ledgerId]))) {
    hash = ((hash ^ BigInt.from(byte)) * prime).toUnsigned(64);
  }
  return 'entry_method_${hash.toRadixString(16)}';
}

/// 공유되는 가계부 데이터와 분리해 기기에 결제수단 id 하나만 저장한다.
class SharedPreferencesEntryPreferencesRepository
    implements EntryPreferencesRepository {
  SharedPreferencesEntryPreferencesRepository({
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> load({required String uid, required String ledgerId}) async {
    final key = _key(uid, ledgerId);
    final values = await _preferences.getAll(allowList: {key});
    final value = values[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  @override
  Future<void> save({
    required String uid,
    required String ledgerId,
    required String methodId,
  }) => _preferences.setString(_key(uid, ledgerId), methodId);
}
