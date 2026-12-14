import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 요일 머리의 이름. 일요일이 첫 칸이다.
const weekdayNames = ['일', '월', '화', '수', '목', '금', '토'];

/// [date]의 요일 이름. 예: '일'
String weekdayName(DateTime date) => weekdayNames[date.weekday % 7];

/// 요일의 색. [index]는 일요일이 0, 토요일이 6이다(`DateTime.weekday % 7`).
/// 일요일은 빨강(error), 토요일은 파랑(accentText), 나머지는 [fallback](없으면 흐린 글자).
/// 내역 달력과 날짜 고르기 시트가 같이 쓴다. 공휴일은 부르는 쪽이 일요일처럼 빨갛게 칠한다.
Color weekdayColor(BuildContext context, int index, {Color? fallback}) =>
    switch (index) {
      0 => Theme.of(context).colorScheme.error,
      6 => context.appColors.accentText,
      _ => fallback ?? context.appColors.textMuted,
    };
