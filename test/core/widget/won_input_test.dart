import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/won_input.dart';

// 입력란에 글자를 넣은 것처럼 포맷터를 부른다. [cursor]는 바뀐 글자에서의 커서 위치(기본은 끝).
TextEditingValue type(String before, String after, {int? cursor}) =>
    const WonInputFormatter().formatEditUpdate(
      TextEditingValue(
        text: before,
        selection: TextSelection.collapsed(offset: before.length),
      ),
      TextEditingValue(
        text: after,
        selection: TextSelection.collapsed(offset: cursor ?? after.length),
      ),
    );

// 플랫폼이 선택 영역을 모른다고(-1) 알린 것처럼 포맷터를 부르고, 글자와 커서 위치를 돌려준다.
(String, int) noSelection(String before, String after) {
  final value = const WonInputFormatter().formatEditUpdate(
    TextEditingValue(
      text: before,
      selection: TextSelection.collapsed(offset: before.length),
    ),
    TextEditingValue(
      text: after,
      selection: const TextSelection.collapsed(offset: -1),
    ),
  );
  return (value.text, value.selection.baseOffset);
}

void main() {
  group('금액 키패드', () {
    test('선택한 숫자를 00으로 바꾸고 커서를 새 숫자 뒤에 둔다', () {
      const old = TextEditingValue(
        text: '12,345',
        selection: TextSelection(baseOffset: 5, extentOffset: 3),
      );
      final value = editWonWithKey(old, '00');
      expect(value.text, '12,005');
      expect(value.selection.extentOffset, 5);
    });

    test('쉼표 바로 뒤에서 지우면 앞 숫자를 지운다', () {
      const old = TextEditingValue(
        text: '1,234',
        selection: TextSelection.collapsed(offset: 2),
      );
      final value = editWonWithKey(old, '');
      expect(value.text, '234');
      expect(value.selection.extentOffset, 0);
      expect(editWonWithKey(value, ''), value);
    });

    test('00을 붙여 12자리가 넘으면 그대로 두고 빈 칸에서는 0으로 시작한다', () {
      const old = TextEditingValue(text: '99,999,999,999');
      expect(editWonWithKey(old, '00'), old);
      expect(editWonWithKey(TextEditingValue.empty, '00').text, '0');
    });
  });

  group('금액 글자 읽기', () {
    test('쉼표를 빼고 원 단위 정수로 읽고, 숫자가 없으면 null이다', () {
      expect(parseWon('186,000'), 186000);
      expect(parseWon('0'), 0);
      expect(parseWon(''), isNull);
      expect(parseWon(' , '), isNull);
    });

    test('처음 글자는 쉼표를 넣은 숫자이고, 금액이 없으면 빈 칸이다', () {
      expect(wonInputText(1234567), '1,234,567');
      expect(wonInputText(0), '0');
      expect(wonInputText(null), '');
    });
  });

  group('금액 입력란 포맷터', () {
    test('세 자리마다 쉼표를 넣고 커서를 끝에 둔다', () {
      final value = type('18,600', '18,6000');

      expect(value.text, '186,000');
      expect(value.selection.baseOffset, 7);
    });

    test('숫자가 아닌 글자는 버리고 앞의 0은 지운다', () {
      expect(type('', '1a2-3').text, '123');
      expect(type('0', '05').text, '5');
      expect(type('', '000').text, '0');
    });

    test('앞의 0을 지우면 커서도 사라진 0만큼 당겨 둔다', () {
      // 0만 쳤으면 0은 남으므로 커서도 그 뒤다. 맨 앞에 남으면 이어서 친 5가 50원이 된다.
      final zero = type('', '0');
      expect(zero.text, '0');
      expect(zero.selection.baseOffset, 1);

      // 5 앞에 친 0은 지워지므로 커서도 5 앞에 남는다. 5 뒤로 가면 이어서 친 7이 57원이 된다.
      final dropped = type('5', '05', cursor: 1);
      expect(dropped.text, '5');
      expect(dropped.selection.baseOffset, 0);

      // 커서가 지워진 0보다 뒤면 남은 숫자 기준으로 센다.
      expect(type('0', '05').selection.baseOffset, 1);
      expect(type('', '000').selection.baseOffset, 1);
    });

    test('가운데 숫자를 지워도 커서는 같은 숫자 뒤에 남는다', () {
      // '1,234,567'에서 '4' 뒤의 커서로 4를 지운 경우.
      final value = type('1,234,567', '1,23,567', cursor: 4);

      expect(value.text, '123,567');
      expect(value.selection.baseOffset, 3);
    });

    test('12자리를 넘으면 받지 않는다', () {
      expect(type('', '999999999999').text, '999,999,999,999');
      expect(
        type('999,999,999,999', '999,999,999,9999').text,
        '999,999,999,999',
      );
    });

    test('다 지우면 빈 칸이다', () {
      expect(type('1', '').text, '');
    });

    test('선택 영역을 모른다고 들어오면 커서를 맨 앞이 아니라 끝에 둔다', () {
      // iOS에서 빠르게 지우는 동안 선택 영역이 없는(-1) 상태가 들어온다.
      // 커서를 맨 앞에 두면 남은 지우기가 모두 무효가 되고 다음에 친 숫자가 앞에 끼어든다.
      expect(noSelection('24', '2'), ('2', 1));
      expect(noSelection('1,234', '123'), ('123', 3));
      // 앞의 0을 지우는 규칙 때문에 0원만 맨 앞으로 가지 않게 한다. 거기서 5를 치면 50원이 된다.
      expect(noSelection('09', '0'), ('0', 1));
    });
  });
}
