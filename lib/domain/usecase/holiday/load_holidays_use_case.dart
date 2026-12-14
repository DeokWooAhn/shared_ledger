import '../../model/holidays.dart';
import '../../repository/holidays_repository.dart';

/// [years]의 공휴일을 서버에서 한 번씩 읽어 하나로 합친다([HolidaysRepository.loadYear]). 고정 지출·고정 수입의 그달 예정일을
/// 정할 때 쓴다(`dueDateIn`). 기기에 받아 둔 값은 임시공휴일이 빠져 있을 수 있어 쓰지 않는다.
///
/// 서버에 문서가 없는 해는 빈 해라서 그 해는 일요일만 피한다. 읽기가 실패하면 그 예외를 그대로 던진다.
/// 잘못된 예정일이 써지지 않게, 부르는 쪽(달 채우기·고정 지출 저장)도 같이 실패한다.
class LoadHolidaysUseCase {
  const LoadHolidaysUseCase(this._holidays);

  final HolidaysRepository _holidays;

  Future<Holidays> call(Iterable<int> years) async => Holidays.merge(
    await Future.wait([for (final year in years) _holidays.loadYear(year)]),
  );
}
