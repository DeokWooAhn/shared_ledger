import '../model/holidays.dart';

/// 공휴일을 서버에서 읽지 못한 이유.
enum HolidaysReadFailure {
  /// 연결이 없거나 서버가 답하지 않는다.
  offline,
}

class HolidaysReadException implements Exception {
  const HolidaysReadException(this.reason);

  final HolidaysReadFailure reason;

  @override
  String toString() => 'HolidaysReadException($reason)';
}

/// 공휴일 읽기. 쓰기는 Cloud Functions가 하고 앱은 읽기만 한다(`firestore.rules`의 holidays).
abstract interface class HolidaysRepository {
  /// [year]년 공휴일(`holidays/{year}`)을 구독한다. 아직 받아 둔 것이 없으면 빈 해다.
  Stream<Holidays> watchYear(int year);

  /// [year]년 공휴일(`holidays/{year}`)을 서버에서 한 번 읽는다. 기기에 받아 둔 값은 쓰지 않는다.
  /// 서버에 문서가 없으면 빈 해다. 서버에 닿지 못하면 [HolidaysReadException]([HolidaysReadFailure.offline])으로 실패하고,
  /// 그 밖의 실패(권한 등)는 그 예외를 그대로 던진다. 예정일을 정할 때 쓴다.
  Future<Holidays> loadYear(int year);
}
