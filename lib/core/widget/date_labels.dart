// 변경 기록과 알림 내역이 같이 쓰는 날짜·시각 이름표.

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 날짜별 묶음의 제목. 예: '오늘', '어제', '10월 21일 (화)', 해가 다르면 '2025년 12월 31일 (수)'
String activityDayLabel(DateTime day, {required DateTime today}) {
  final date = DateTime(day.year, day.month, day.day);
  final todayDate = DateTime(today.year, today.month, today.day);
  if (date == todayDate) return '오늘';
  if (date == DateTime(today.year, today.month, today.day - 1)) return '어제';
  final weekday = _weekdays[date.weekday - 1];
  final monthDay = '${date.month}월 ${date.day}일 ($weekday)';
  return date.year == today.year ? monthDay : '${date.year}년 $monthDay';
}

/// 줄에 적는 시각. 예: '오후 2:05', '오전 12:30'
String activityTimeLabel(DateTime at) {
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final minute = at.minute.toString().padLeft(2, '0');
  return '${at.hour < 12 ? '오전' : '오후'} $hour:$minute';
}
