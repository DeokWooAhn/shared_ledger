/// 최근 일상 지출 결제수단을 사용자와 가계부별로 기기에만 기억한다.
abstract interface class EntryPreferencesRepository {
  /// 이전에 선택한 수단이 없으면 null을 돌려준다.
  Future<String?> load({required String uid, required String ledgerId});

  /// 마지막으로 저장한 일상 지출의 결제수단만 기억한다.
  Future<void> save({
    required String uid,
    required String ledgerId,
    required String methodId,
  });
}
