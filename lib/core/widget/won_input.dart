import 'package:flutter/services.dart';

import '../../domain/format/won.dart';

/// 금액 입력란이 받는 자릿수. 999,999,999,999원(1조 원 미만)까지다.
const wonInputMaxDigits = 12;

/// 금액 입력란의 글자를 원 단위 정수로 바꾼다. 숫자가 없으면 null.
int? parseWon(String text) {
  final digits = text.replaceAll(RegExp('[^0-9]'), '');
  return digits.isEmpty ? null : int.tryParse(digits);
}

/// 금액 입력란의 처음 글자. 예: `186000` → `186,000`, null → 빈 칸
String wonInputText(int? amount) => amount == null ? '' : wonDigits(amount);

/// 금액 입력란에 숫자만 받고 세 자리마다 쉼표를 넣는다. 앞의 0은 지우고, [wonInputMaxDigits]자리를 넘으면 받지 않는다.
///
/// 쉼표가 들어가거나 빠져도 커서는 같은 숫자 뒤에 둔다.
class WonInputFormatter extends TextInputFormatter {
  const WonInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final typed = newValue.text.replaceAll(RegExp('[^0-9]'), '');
    final digits = typed.replaceFirst(RegExp('^0+(?=[0-9])'), '');
    if (digits.length > wonInputMaxDigits) return oldValue;
    final amount = parseWon(digits);
    final text = wonInputText(amount);
    // 플랫폼이 선택 영역을 모른다고 알리면(-1) 커서를 글자 끝에 둔다. 맨 앞으로 보내면
    // 이어지는 지우기가 모두 무효가 되고 다음에 친 숫자가 남은 숫자 앞에 끼어든다.
    final base = newValue.selection.baseOffset;
    if (base < 0) {
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    // 커서 앞에 있던 숫자 개수만큼 새 글자에서 숫자를 세어 그 뒤에 커서를 둔다.
    // 앞의 0을 지우면서 사라진 개수는 빼야 한다. 커서 앞의 0만 따로 지우면 경우마다 어긋난다
    // (0 하나만 친 0원은 커서가 맨 앞에 남아 50원이 되고, 5 앞에 친 0은 커서가 5 뒤로 가 57원이 됐다).
    final cursor = base.clamp(0, newValue.text.length);
    final dropped = typed.length - digits.length;
    final typedBefore = newValue.text
        .substring(0, cursor)
        .replaceAll(RegExp('[^0-9]'), '')
        .length;
    final before = (typedBefore - dropped).clamp(0, digits.length);
    var offset = 0;
    for (var seen = 0; offset < text.length && seen < before; offset++) {
      if (text[offset] != ',') seen++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// 금액 키패드로 선택 영역을 [digits]로 바꾼다. 빈 문자열은 뒤로 지우기다.
/// 쉼표 바로 뒤에서 지우면 포맷터가 쉼표만 되살리지 않도록 앞 숫자도 함께 지운다.
TextEditingValue editWonWithKey(TextEditingValue old, String digits) {
  final selection = old.selection;
  var start = selection.isValid ? selection.start : old.text.length;
  final end = selection.isValid ? selection.end : old.text.length;
  if (digits.isEmpty && start == end) {
    if (start == 0) return old;
    start--;
    if (start > 0 && old.text[start] == ',') start--;
  }
  return const WonInputFormatter().formatEditUpdate(
    old,
    TextEditingValue(
      text: old.text.replaceRange(start, end, digits),
      selection: TextSelection.collapsed(offset: start + digits.length),
    ),
  );
}
