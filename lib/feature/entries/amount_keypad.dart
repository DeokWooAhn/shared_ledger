import 'package:flutter/material.dart';

/// 금액에만 쓰는 키패드. 입력란과 같은 영역으로 묶어 숫자를 눌러도 선택과 초점이 남는다.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({required this.onKey, super.key});

  /// 숫자 또는 빈 문자열(뒤로 지우기)을 넘긴다.
  final ValueChanged<String>? onKey;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['00', '0', ''],
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final action = onKey;
    return TextFieldTapRegion(
      child: Focus(
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final row in _rows) ...[
              Divider(height: 1, color: theme.colorScheme.outlineVariant),
              Row(
                children: [
                  for (final digit in row)
                    Expanded(
                      child: Semantics(
                        key: Key(
                          'amount-key-${digit.isEmpty ? 'delete' : digit}',
                        ),
                        identifier:
                            'amount-key-${digit.isEmpty ? 'delete' : digit}',
                        label: switch (digit) {
                          '' => '한 자리 지우기',
                          '00' => '0 두 개 입력',
                          _ => digit,
                        },
                        button: true,
                        enabled: action != null,
                        onTap: action == null ? null : () => action(digit),
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: action == null ? null : () => action(digit),
                          child: SizedBox(
                            height: 52,
                            child: Center(
                              child: digit.isEmpty
                                  ? const Icon(Icons.backspace_outlined)
                                  : FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        digit,
                                        style: theme.textTheme.headlineSmall,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
