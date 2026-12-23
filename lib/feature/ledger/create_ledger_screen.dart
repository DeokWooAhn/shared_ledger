import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/form_parts.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../core/widget/month_picker_sheet.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/ledger_period.dart';
import '../../domain/model/year_month.dart';
import 'ledger_start_notifier.dart';
import 'ledger_start_screen.dart';

/// 가계부 만들기 화면(design/app/02a). 가계부 이름, 가계부 시작일, 처음 쓸 달을 정해 만든다.
///
/// 만든 사람이 관리자가 된다. 처음 쓸 달은 이번 달로 시작하고, 연·월 휠로 바꾼다. 다른 달은 나중에 머리말의 달 이름을 눌러 더한다.
/// 가계부 시작일은 처음에 달력대로(1일~말일)이고, 월급날부터를 고르면 월급날(2~28일)을 정한다(2026-12-15).
/// 첫 달을 직접 고르지 않았으면 고른 시작일로 오늘이 든 달을 첫 달로 보여 준다.
/// 만들면 가계부 목록이 바뀌고 화면 이동 규칙(router.dart)이 홈으로 옮긴다.
class CreateLedgerScreen extends ConsumerStatefulWidget {
  const CreateLedgerScreen({super.key});

  @override
  ConsumerState<CreateLedgerScreen> createState() => _CreateLedgerScreenState();
}

class _CreateLedgerScreenState extends ConsumerState<CreateLedgerScreen> {
  // 입력란 내용과 폼, 고른 첫 달은 화면에만 필요한 상태라 위젯이 갖는다.
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(text: '우리 가계부');
  // 직접 고른 첫 달. 고르지 않았으면 null이고, 그때는 오늘이 든 가계부 달이다([_defaultFirstMonth]).
  YearMonth? _pickedFirstMonth;

  // 한 달의 시작일. 1이면 달력대로다.
  var _startDay = ledgerCalendarStartDay;

  // 월급날부터를 골랐을 때 처음 보여 줄 월급날.
  static const _defaultPayday = 25;

  YearMonth get _firstMonth => _pickedFirstMonth ?? _defaultFirstMonth;

  // 오늘이 든 가계부 달. 월급날부터면 오늘 앞뒤 해의 공휴일을 보고, 아직 받지 못했으면 토요일·일요일만 피한다.
  YearMonth get _defaultFirstMonth {
    final now = ref.read(clockProvider)();
    if (isCalendarStartDay(_startDay)) return YearMonth.of(now);
    return ledgerMonthOf(
      now,
      _startDay,
      holidays: Holidays.merge([
        for (final year in ledgerMonthYears(now))
          ref.read(holidaysOfYearProvider(year)).value ?? const Holidays(),
      ]),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // 첫 달을 정할 수 있는지. 월급날부터인데 첫 달을 직접 고르지 않았으면, 오늘 앞뒤 해의 공휴일을 받은 뒤에야
  // 첫 달이 정해진다(받기 전 값은 하루 어긋날 수 있다). 읽기에 실패한 해는 받은 것으로 본다.
  bool get _firstMonthReady {
    if (isCalendarStartDay(_startDay) || _pickedFirstMonth != null) return true;
    return ledgerMonthYears(ref.read(clockProvider)()).every((year) {
      final holidays = ref.read(holidaysOfYearProvider(year));
      return holidays.hasValue || holidays.hasError;
    });
  }

  void _create() {
    if (!_firstMonthReady) return;
    // 가계부 이름은 이 입력란 안에서 끝나는 검사라 폼 검사기로 한다.
    if (!(_form.currentState?.validate() ?? false)) return;
    ref
        .read(ledgerStartNotifierProvider.notifier)
        .create(_name.text, firstMonth: _firstMonth, monthStartDay: _startDay);
  }

  Future<void> _pickFirstMonth() async {
    final picked = await showMonthPicker(
      context,
      selected: _firstMonth,
      current: _defaultFirstMonth,
    );
    if (picked == null || !mounted) return;
    setState(() => _pickedFirstMonth = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(ledgerStartNotifierProvider);
    listenLedgerStartFailure(context, ref);
    // 월급날부터를 고르면 첫 달을 정하는 데 오늘 앞뒤 해의 공휴일이 필요하다. 받으면 다시 그린다.
    if (!isCalendarStartDay(_startDay)) {
      for (final year in ledgerMonthYears(ref.read(clockProvider)())) {
        ref.watch(holidaysOfYearProvider(year));
      }
    }
    return DismissKeyboardOnBack(
      child: Scaffold(
        backgroundColor: theme.colorScheme.surfaceContainerLowest,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  const FormNavBar(
                    title: '가계부 만들기',
                    closeKey: Key('create-back'),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      children: [
                        Text(
                          keepAll('만든 사람이 관리자가 돼요.'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Form(
                          key: _form,
                          child: LabeledField(
                            label: '가계부 이름',
                            child: TextFormField(
                              key: const Key('ledger-name'),
                              controller: _name,
                              enabled: !state.busy,
                              maxLength: ledgerNameMaxLength,
                              decoration: const InputDecoration(
                                counterText: '',
                              ),
                              validator: (value) =>
                                  keepAllOrNull(validateLedgerName(value)),
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _create(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        _MonthStartField(
                          startDay: _startDay,
                          onChanged: state.busy
                              ? null
                              : (day) => setState(() => _startDay = day),
                        ),
                        const SizedBox(height: 22),
                        _FirstMonthField(
                          month: _firstMonth,
                          onTap: state.busy ? null : _pickFirstMonth,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          keepAll('다른 달은 나중에 맨 위 달 이름을 눌러 더할 수 있어요.'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: context.appColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 28),
                        FilledButton(
                          key: const Key('create-ledger'),
                          onPressed: state.busy || !_firstMonthReady
                              ? null
                              : _create,
                          child: const Text('만들기'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 가계부 시작일 칸. 달력대로(1일~말일)와 월급날부터를 고르고, 월급날부터면 월급날(2~28일)을 고른다.
///
/// [onChanged]는 고른 시작일(달력대로면 1)을 받는다. null이면 고를 수 없다.
class _MonthStartField extends StatelessWidget {
  const _MonthStartField({required this.startDay, required this.onChanged});

  final int startDay;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onChanged = this.onChanged;
    final calendar = isCalendarStartDay(startDay);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ChoiceGroup(
          label: '가계부 시작일',
          children: [
            ChoicePill(
              key: const Key('month-start-calendar'),
              label: '달력대로',
              selected: calendar,
              onSelected: onChanged == null
                  ? null
                  : () => onChanged(ledgerCalendarStartDay),
            ),
            ChoicePill(
              key: const Key('month-start-payday'),
              label: '월급날부터',
              selected: !calendar,
              // 이미 골랐으면 누를 때 바꾸지 않는다. null로 두면 고른 칩이 꺼진 모양으로 흐리게 보인다.
              onSelected: onChanged == null
                  ? null
                  : () {
                      if (calendar) {
                        onChanged(_CreateLedgerScreenState._defaultPayday);
                      }
                    },
            ),
          ],
        ),
        if (!calendar)
          LabeledField(
            label: '월급날',
            child: DropdownButtonFormField<int>(
              key: const Key('month-start-day'),
              initialValue: startDay,
              items: [
                for (var day = 2; day <= ledgerMonthStartDayMax; day++)
                  DropdownMenuItem(value: day, child: Text('매달 $day일')),
              ],
              onChanged: onChanged == null
                  ? null
                  : (day) {
                      if (day != null) onChanged(day);
                    },
            ),
          ),
        if (!calendar)
          Text(
            keepAll(
              '월급날부터 다음 월급날 전날까지를 한 달로 봐요.\n'
              '월급날이 쉬는 날이면 그 전 영업일부터예요.\n나중에 설정에서 바꿀 수 있어요.',
            ),
            style: theme.textTheme.labelSmall?.copyWith(
              color: context.appColors.textMuted,
            ),
          ),
      ],
    );
  }
}

/// 처음 쓸 달 칸. 누르면 연·월 휠 시트가 뜬다. 칸 전체가 하나의 버튼이라 이름표와 고른 달을 함께 읽게 직접 알린다.
class _FirstMonthField extends StatelessWidget {
  const _FirstMonthField({required this.month, required this.onTap});

  final YearMonth month;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = '${month.year}년 ${month.month}월';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ExcludeSemantics(
          child: Text('첫 달', style: theme.textTheme.labelMedium),
        ),
        Semantics(
          container: true,
          button: true,
          label: '첫 달',
          value: text,
          child: InkWell(
            key: const Key('first-month'),
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: InputDecorator(
              decoration: InputDecoration(
                enabled: onTap != null,
                suffixIcon: const ExcludeSemantics(
                  child: Icon(Icons.keyboard_arrow_down, size: 22),
                ),
              ),
              child: ExcludeSemantics(
                child: Text(text, style: theme.textTheme.bodyLarge),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
