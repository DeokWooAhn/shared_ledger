import '../../repository/entry_preferences_repository.dart';

/// 현재 계정과 가계부에서 마지막으로 쓴 일상 지출 결제수단을 읽는다.
class LoadLastPaymentMethodUseCase {
  const LoadLastPaymentMethodUseCase(this._preferences);

  final EntryPreferencesRepository _preferences;

  Future<String?> call({required String uid, required String ledgerId}) =>
      _preferences.load(uid: uid, ledgerId: ledgerId);
}
