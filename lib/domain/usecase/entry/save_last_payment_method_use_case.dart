import '../../repository/entry_preferences_repository.dart';

/// 일상 지출을 저장한 뒤 다음 입력에서 제안할 결제수단을 기억한다.
class SaveLastPaymentMethodUseCase {
  const SaveLastPaymentMethodUseCase(this._preferences);

  final EntryPreferencesRepository _preferences;

  Future<void> call({
    required String uid,
    required String ledgerId,
    required String methodId,
  }) => _preferences.save(uid: uid, ledgerId: ledgerId, methodId: methodId);
}
