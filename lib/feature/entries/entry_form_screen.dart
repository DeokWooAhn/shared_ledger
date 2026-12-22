import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/entry_kind_label.dart';
import '../../domain/model/category.dart';
import '../../domain/model/entry_edit.dart';
import '../../domain/model/expense_template.dart';
import '../../domain/model/installment.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/member.dart';
import '../../domain/model/payment_method.dart';
import '../../domain/model/year_month.dart';
import '../../core/widget/form_parts.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../core/widget/member_avatar.dart';
import '../../core/widget/won_input.dart';
import '../../domain/format/won.dart';
import 'amount_keypad.dart';
import 'date_pick_sheet.dart';
import 'due_day_sheet.dart';
import 'edit_conflict_dialog.dart';
import 'entry_form_notifier.dart';
import 'entry_kind_sheet.dart';

/// 입력란 아래에 보여 줄 문구.
String entryProblemMessage(EntryProblem problem) => switch (problem) {
  EntryProblem.memberInvalid => '누구 몫인지 골라 주세요.',
  EntryProblem.amountMissing => '금액을 입력해 주세요.',
  EntryProblem.amountNegative => '금액은 0원부터 적을 수 있어요.',
  EntryProblem.titleMissing => '내용을 입력해 주세요.',
  EntryProblem.titleTooLong => '내용은 $entryTitleMaxLength자까지 쓸 수 있어요.',
  EntryProblem.categoryMissing => '분류를 골라 주세요.',
  EntryProblem.paymentMethodMissing => '결제수단을 골라 주세요.',
  EntryProblem.cardMissing => '신용카드를 골라 주세요.',
  EntryProblem.memoTooLong => '메모는 $entryMemoMaxLength자까지 쓸 수 있어요.',
  EntryProblem.dueDayMissing => '매달 예정일을 골라 주세요.',
};

/// 할부 칸 아래에 보여 줄 문구.
String installmentProblemMessage(InstallmentProblem problem) =>
    switch (problem) {
      InstallmentProblem.monthsInvalid =>
        '할부 개월 수를 $installmentMinMonths~$installmentMaxMonths개월 사이로 적어 주세요.',
      InstallmentProblem.feeNegative => '수수료는 0원부터 적을 수 있어요.',
      InstallmentProblem.freeMonthsInvalid => '무이자 회차 수는 할부 개월 수보다 적어야 해요.',
      InstallmentProblem.notCard => '할부는 신용카드로 낸 지출에만 적을 수 있어요.',
      InstallmentProblem.titleTooLongWithRound =>
        '할부는 내용 뒤에 회차가 붙어서 내용이 $entryTitleMaxLength자를 넘어요.\n내용을 조금 줄여 주세요.',
    };

/// 회차별 금액 한 줄. 예: `1~2회차 200,000원 · 3~6회차 207,500원`
String installmentRoundsText(List<int> amounts) => [
  for (final (:from, :to, :amount) in installmentRoundRanges(amounts))
    '${from == to ? '$from회차' : '$from~$to회차'} ${won(amount)}',
].join(' · ');

String entryFormFailureMessage(EntryFormFailure failure) => switch (failure) {
  EntryFormFailure.offline =>
    '인터넷에 연결된 뒤에 다시 시도해 주세요.\n고정 지출·고정 수입과 고치기·휴지통은 연결돼 있을 때만 돼요.',
  EntryFormFailure.gone => '그사이 휴지통에 들어갔거나 지워진 항목이에요.',
  EntryFormFailure.ledgerChanged => '가계부가 바뀌어 저장하지 않았어요.\n입력을 다시 열어 주세요.',
  EntryFormFailure.save => '저장하지 못했어요.\n잠시 후 다시 시도해 주세요.',
  EntryFormFailure.trash => '휴지통에 넣지 못했어요.\n잠시 후 다시 시도해 주세요.',
  EntryFormFailure.stop => '그만하지 못했어요.\n잠시 후 다시 시도해 주세요.',
};

/// 날짜 칸의 이름표.
String entryDateLabel(EntryKind kind) => switch (kind) {
  EntryKind.income || EntryKind.fixedIncome => '받은 날',
  EntryKind.planned => '지급한 날',
  EntryKind.extra => '쓴 날',
  EntryKind.cardBill => '출금일',
};

/// 입력 화면에 보이는 날짜. 예: '2026년 10월 18일'
String entryLongDate(DateTime date) =>
    '${date.year}년 ${date.month}월 ${date.day}일';

String _titleHint(EntryKind kind) => switch (kind) {
  EntryKind.income => '예: 용돈',
  EntryKind.fixedIncome => '예: 월급',
  EntryKind.planned => '예: 관리비',
  EntryKind.extra || EntryKind.cardBill => '예: 마트 장보기',
};

/// 항목 입력·수정 화면(design/app/05, 고정 지출 고치기는 05b). 뒤로 단추로 닫는 전체 화면이고,
/// 넓은 화면에서는 가운데 560폭으로 둔다.
///
/// 새 지출은 맨 위에서 종류를 바로 고르고, 수입은 종류 고르기 시트(05c)를 연다. 종류마다 칸이 다르다. 고정 지출은 분류·매달 예정일·지급 완료,
/// 고정 수입은 매달 예정일·받음 완료, 추가 수입은 받은 날, 카드 지출은 어느 카드인지를 받는다.
/// 반복 설정이 있는 고정 지출·고정 수입을 고칠 때는 '다음 달부터도 이 금액으로'를 고르고, 지우는 대신 그만한다.
/// 저장하거나 휴지통에 넣거나 그만하면 [EntryFormOutcome]을 돌려주며 닫힌다.
class EntryFormScreen extends ConsumerStatefulWidget {
  const EntryFormScreen({required this.args, super.key});

  final EntryFormArgs args;

  @override
  ConsumerState<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends ConsumerState<EntryFormScreen> {
  // 입력란 글자는 화면에만 필요한 상태라 위젯이 갖고, 저장할 때 Notifier에 넘긴다.
  late final TextEditingController _amount;
  late final TextEditingController _title;
  late final TextEditingController _memo;
  // 할부 칸. 회차별 금액 미리보기가 글자에 따라 바뀌어서 고칠 때마다 다시 그린다.
  final _installmentMonths = TextEditingController();
  final _installmentFee = TextEditingController();
  final _installmentFreeMonths = TextEditingController();
  // 금액에서 키보드의 다음 키를 누르면 내용 칸으로 옮긴다.
  final _titleFocus = FocusNode();
  final _amountFocus = FocusNode();
  bool _memoExpanded = false;

  @override
  void initState() {
    super.initState();
    final entry = widget.args.entry;
    _amountFocus.addListener(_refreshAmount);
    _amount = TextEditingController(text: wonInputText(entry?.amount));
    _title = TextEditingController(
      text: switch (entry) {
        Income(:final title) ||
        FixedIncome(:final title) ||
        PlannedExpense(:final title) ||
        ExtraExpense(:final title) => title,
        CardBill() || null => '',
      },
    );
    _memo = TextEditingController(text: entry?.memo ?? '');
    for (final controller in [
      _amount,
      _installmentMonths,
      _installmentFee,
      _installmentFreeMonths,
    ]) {
      controller.addListener(_refreshAmount);
    }
  }

  // 할부 미리보기에 쓰는 칸이 바뀌면 다시 그린다. 미리보기는 화면에만 있는 값이라 Notifier로 올리지 않는다.
  void _refreshAmount() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in [
      _amount,
      _installmentMonths,
      _installmentFee,
      _installmentFreeMonths,
    ]) {
      controller.removeListener(_refreshAmount);
    }
    _amountFocus
      ..removeListener(_refreshAmount)
      ..dispose();
    _amount.dispose();
    _title.dispose();
    _memo.dispose();
    _installmentMonths.dispose();
    _installmentFee.dispose();
    _installmentFreeMonths.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _enterAmount(String digits) {
    final next = editWonWithKey(_amount.value, digits);
    if (_amount.value == next) return;
    _amount.value = next;
    ref
        .read(entryFormNotifierProvider(widget.args).notifier)
        .textEdited(EntryTextField.amount);
  }

  Future<void> _confirmStop(EntryKind kind) async {
    final month = widget.args.month;
    final ledgerId = ref.read(currentLedgerProvider)?.id;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(keepAll('${entryKindLabel(kind)}을 그만할까요?')),
        scrollable: true,
        content: Text(
          keepAll(
            '${month.year}년 ${month.month}월과 그 이후의 미완료 항목을 휴지통에 넣어요.\n'
            '이미 지급하거나 받은 내역은 남아요. 앞으로는 매달 만들지 않아요.',
          ),
        ),
        actions: [
          TextButton(
            key: const Key('entry-stop-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          TextButton(
            key: const Key('entry-stop-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('그만하기'),
          ),
        ],
      ),
    );
    if (!mounted ||
        proceed != true ||
        ledgerId != ref.read(currentLedgerProvider)?.id) {
      return;
    }
    await ref.read(entryFormNotifierProvider(widget.args).notifier).stop();
  }

  void _save({EditConflictChoice? choice}) => ref
      .read(entryFormNotifierProvider(widget.args).notifier)
      .save(
        amount: _amount.text,
        title: _title.text,
        memo: _memo.text,
        installmentMonths: int.tryParse(_installmentMonths.text),
        installmentFee: parseWon(_installmentFee.text) ?? 0,
        installmentFreeMonths: int.tryParse(_installmentFreeMonths.text) ?? 0,
        choice: choice,
      );

  // 상대와 같은 칸이 겹쳐 저장하지 않았으면 어느 값을 남길지 묻고, 고르면 그대로 다시 저장한다.
  Future<void> _resolve(EntryEditConflict conflict) async {
    final choice = await showEditConflictDialog(context, conflict);
    if (choice != null && mounted) _save(choice: choice);
  }

  Future<void> _pickKind(EntryKind selected) async {
    final picked = await showEntryKindSheet(context, selected: selected);
    if (picked == null || !mounted) return;
    ref
        .read(entryFormNotifierProvider(widget.args).notifier)
        .selectKind(picked);
  }

  Future<void> _pickDueDay(int? selected) async {
    final picked = await showDueDaySheet(context, selected: selected);
    if (picked == null || !mounted) return;
    ref
        .read(entryFormNotifierProvider(widget.args).notifier)
        .selectDueDay(picked);
  }

  Future<void> _pickDate(EntryFormState state) async {
    // 모든 종류의 날짜를 그달 가계부의 기간 안에서 고른다(2026-12-15). 달력대로면 그달 1일~말일,
    // 월급날 기준이면 전달 25일~그달 24일 같은 날들이다.
    final (:first, :last) = ref.read(ledgerPeriodProvider(widget.args.month));
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    // 잘못 저장된 날짜도 고를 수 있는 범위 안의 달에서 열리게 범위 안으로 맞춘다.
    final wanted = state.date ?? today;
    final initial = wanted.isBefore(first)
        ? first
        : wanted.isAfter(last)
        ? last
        : wanted;
    final picked = await showDatePickSheet(
      context,
      initial: initial,
      first: first,
      last: last,
      today: today,
      title: entryDateLabel(state.kind),
      // 연 동안 다른 기기에서 가계부 시작일을 바꾸면 고를 수 있는 날도 그 기간으로 바뀐다.
      ledgerMonth: widget.args.month,
    );
    if (picked == null || !mounted) return;
    ref
        .read(entryFormNotifierProvider(widget.args).notifier)
        .selectDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final isEdit = args.entry != null;
    final provider = entryFormNotifierProvider(args);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    ref.listen(provider.select((s) => s.failure), (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(keepAll(entryFormFailureMessage(failure)))),
      );
      notifier.failureShown();
    });
    ref.listen(provider.select((s) => s.conflict), (_, conflict) {
      if (conflict == null) return;
      notifier.conflictShown();
      unawaited(_resolve(conflict));
    });
    // 중단 확인창이나 자판이 떠 있어도 이전 가계부의 입력 화면까지 닫는다.
    void closeForm() {
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      final navigator = Navigator.of(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(keepAll('가계부가 바뀌어 입력을 닫았어요.'))));
      navigator.popUntil((candidate) => candidate == route);
      navigator.pop();
    }

    ref.listen(
      currentLedgerProvider.select((ledger) => ledger?.id),
      (_, _) => closeForm(),
    );
    ref.listen(
      authUserProvider.select((user) => user.value?.uid),
      (_, _) => closeForm(),
    );
    ref.listen(provider.select((s) => s.outcome), (_, outcome) {
      if (outcome != null) Navigator.of(context).pop(outcome);
    });
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final members = ref.watch(membersProvider).value ?? const [];
    // '누가'는 내 자리를 앞에 둔다(초대로 들어온 사람이면 partner가 먼저).
    final memberOrder = slotsMineFirst(ref.watch(mySlotProvider));
    // 숨긴 분류·결제수단은 고를 수 없지만, 고치는 항목이 처음부터 쓰던 것은 그대로 보여준다.
    final original = switch (args.entry) {
      final entry? => EntryDraft.of(entry),
      null => null,
    };
    final keep = {
      original?.categoryId,
      original?.paymentMethodId,
      original?.cardId,
    };
    final categories = choosableCategories(
      ref.watch(categoriesProvider).value ?? const [],
      keep: keep,
    );
    final methods = choosablePaymentMethods(
      ref.watch(paymentMethodsProvider).value ?? const [],
      keep: keep,
    );
    final cards = [
      for (final method in methods)
        if (method.kind == PaymentKind.card) method,
    ];
    final kind = state.kind;
    final problems = state.problems;
    String? errorOf(Set<EntryProblem> fieldProblems) {
      final problem = problems.where(fieldProblems.contains).firstOrNull;
      return problem == null ? null : keepAll(entryProblemMessage(problem));
    }

    // 고치는 고정 지출·고정 수입이 반복 설정이 있으면 반복 설정과 함께 고치고 그만한다. 새것은 반복 설정과 함께 더한다.
    final templates = ref.watch(templatesProvider);
    final template = notifier.templateOf(templates.value);
    // 고치는 고정 지출·고정 수입이 반복 설정이 있는지 아직 모르면 휴지통·그만하기 단추를 둘 다 숨긴다.
    final templateKnown = !kind.isFixed || templates.hasValue;
    final fixed = kind.isFixed && (!isEdit || template != null);
    final paidByCard = methods.any(
      (m) => m.id == state.paymentMethodId && m.kind == PaymentKind.card,
    );
    // 고치는 추가 지출이 할부 회차면 할부와 함께 그만한다. 새 추가 지출은 신용카드일 때 할부로 적을 수 있다.
    final installments = ref.watch(installmentsProvider);
    final installment = notifier.installmentOf(installments.value);
    // 할부인지 아직 모르는 동안만 휴지통·그만하기 단추를 둘 다 숨긴다.
    // 할부를 읽지 못했으면(오류) 보통 추가 지출로 보고 휴지통 단추를 보여준다. 단추가 하나도 없는 화면을 남기지 않는다.
    final installmentKnown =
        kind != EntryKind.extra ||
        !isEdit ||
        installments.hasValue ||
        installments.hasError;
    final canAddInstallment = !isEdit && kind == EntryKind.extra && paidByCard;
    final enabled = !state.busy;
    final newExpense = !isEdit && EntryTab.of(kind) == EntryTab.expense;
    final quick = newExpense && kind == EntryKind.extra;
    // 가로 화면처럼 높이가 짧으면 기기 자판으로 입력해 본문 자리를 확보한다.
    final useKeypad = newExpense && MediaQuery.sizeOf(context).height >= 500;
    final showKeypad =
        useKeypad &&
        _amountFocus.hasFocus &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    final fields = <Widget>[
      // 종류는 연 칸(수입·지출) 안에서만 바꾼다. 카드 지출처럼 고를 것이 하나뿐이면 누를 수 없다.
      if (newExpense)
        ExpenseKindSelector(
          selected: kind,
          onChanged: enabled ? notifier.selectKind : null,
        )
      else
        EntryKindField(
          kind: kind,
          onTap: isEdit || !enabled || EntryTab.of(kind).kinds.length < 2
              ? null
              : () => _pickKind(kind),
        ),
      WonAmountField(
        controller: _amount,
        focusNode: _amountFocus,
        useKeypad: useKeypad,
        identifier: 'entry-amount',
        fieldKey: const Key('entry-amount'),
        optional: kind == EntryKind.planned,
        autofocus: !isEdit,
        enabled: enabled,
        errorText: errorOf({
          EntryProblem.amountMissing,
          EntryProblem.amountNegative,
        }),
        onChanged: (_) => notifier.textEdited(EntryTextField.amount),
        // 내용 칸이 있으면 다음 키로 내용 칸에 간다. 카드 지출은 내용 칸이 없어 완료 키로 키보드를 닫는다.
        textInputAction: kind == EntryKind.cardBill
            ? TextInputAction.done
            : TextInputAction.next,
        onEditingComplete: kind == EntryKind.cardBill
            ? null
            : _titleFocus.requestFocus,
      ),
      if (isEdit && template != null)
        _AmountForLater(
          value: state.amountForLater,
          month: args.month.month,
          onChanged: enabled ? notifier.setAmountForLater : null,
        ),
      if (kind != EntryKind.cardBill)
        LabeledField(
          label: '내용',
          identifier: 'entry-title',
          child: TextField(
            key: const Key('entry-title'),
            controller: _title,
            focusNode: _titleFocus,
            enabled: enabled,
            maxLength: entryTitleMaxLength,
            decoration: InputDecoration(
              counterText: '',
              hintText: _titleHint(kind),
              errorText: errorOf({
                EntryProblem.titleMissing,
                EntryProblem.titleTooLong,
              }),
            ),
            // 아래는 고르는 칸이라 완료 키로 키보드를 닫는다.
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _titleFocus.unfocus(),
            onChanged: (_) => notifier.textEdited(EntryTextField.title),
          ),
        ),
      ChoiceGroup(
        label: '누가',
        compact: quick,
        errorText: errorOf({EntryProblem.memberInvalid}),
        children: [
          for (final slot in memberOrder)
            ChoicePill(
              key: Key('entry-member-${slot.name}'),
              label: memberIn(members, slot).name,
              avatar: quick
                  ? ExcludeSemantics(
                      child: MemberAvatar(
                        member: memberIn(members, slot),
                        size: 22,
                      ),
                    )
                  : null,
              selected: state.memberId == slot.name,
              onSelected: enabled ? () => notifier.selectMember(slot) : null,
            ),
        ],
      ),
      if (kind == EntryKind.planned)
        ChoiceGroup(
          label: '분류',
          errorText: errorOf({EntryProblem.categoryMissing}),
          empty: categories.isEmpty ? '설정에서 분류를 먼저 추가해 주세요.' : null,
          children: [
            for (final category in categories)
              ChoicePill(
                key: Key('entry-category-${category.id}'),
                label: category.name,
                selected: state.categoryId == category.id,
                onSelected: enabled
                    ? () => notifier.selectCategory(category.id)
                    : null,
              ),
          ],
        ),
      if (kind == EntryKind.planned || kind == EntryKind.extra)
        ChoiceGroup(
          label: '결제수단',
          compact: quick,
          errorText: errorOf({EntryProblem.paymentMethodMissing}),
          empty: methods.isEmpty ? '설정에서 결제수단을 먼저 추가해 주세요.' : null,
          note: paidByCard ? '신용카드로 낸 돈은 다음 달 신용카드 대금으로 빠져나가요.' : null,
          noteKey: const Key('entry-card-note'),
          children: [
            for (final method in methods)
              ChoicePill(
                key: Key('entry-method-${method.id}'),
                identifier: 'entry-method-${method.id}',
                label: method.name,
                selected: state.paymentMethodId == method.id,
                onSelected: enabled
                    ? () => notifier.selectPaymentMethod(method.id)
                    : null,
              ),
          ],
        ),
      if (canAddInstallment)
        _InstallmentFields(
          on: state.installment,
          enabled: enabled,
          total: parseWon(_amount.text),
          months: _installmentMonths,
          fee: _installmentFee,
          freeMonths: _installmentFreeMonths,
          problems: state.installmentProblems,
          onChanged: notifier.setInstallment,
          onEdited: notifier.installmentEdited,
        ),
      if (isEdit && installment != null)
        _InstallmentNote(installment: installment, month: args.month),
      if (kind == EntryKind.cardBill)
        ChoiceGroup(
          label: '신용카드',
          hint: '통장에서 출금된 신용카드 대금만 적어요.\n신용카드로 산 물건은 일상 지출에 적어 주세요.',
          errorText: errorOf({EntryProblem.cardMissing}),
          empty: cards.isEmpty ? '설정에서 신용카드를 먼저 추가해 주세요.' : null,
          children: [
            for (final card in cards)
              ChoicePill(
                key: Key('entry-card-${card.id}'),
                label: card.name,
                selected: state.cardId == card.id,
                onSelected: enabled ? () => notifier.selectCard(card.id) : null,
              ),
          ],
        ),
      if (fixed)
        DueDayField(
          dueDay: state.dueDay ?? template?.dueDay,
          income: kind == EntryKind.fixedIncome,
          errorText: errorOf({EntryProblem.dueDayMissing}),
          onTap: enabled
              ? () => _pickDueDay(state.dueDay ?? template?.dueDay)
              : null,
        ),
      if (fixed)
        ChoiceGroup(
          label: '쉬는 날이면',
          hint: '예정일이 토요일·일요일·공휴일일 때 옮길 날이에요.',
          children: [
            for (final shift in DueDayOffShift.values)
              ChoicePill(
                key: Key('entry-day-off-${shift.name}'),
                label: dueDayOffLabel(shift),
                selected:
                    (state.dayOff ??
                        template?.dayOff ??
                        DueDayOffShift.before) ==
                    shift,
                onSelected: enabled ? () => notifier.selectDayOff(shift) : null,
              ),
          ],
        ),
      if (kind.isFixed)
        _PaidSwitch(
          income: kind == EntryKind.fixedIncome,
          paidByCard: paidByCard,
          hasAmount: _amount.text.isNotEmpty,
          automaticHistory: switch (args.entry) {
            PlannedExpense(:final autoSettled) ||
            FixedIncome(:final autoSettled) => autoSettled,
            _ => false,
          },
          scheduled:
              fixed ||
              switch (args.entry) {
                PlannedExpense(:final dueOn) ||
                FixedIncome(:final dueOn) => dueOn != null,
                _ => false,
              },
          paid: state.paid,
          onChanged: enabled ? notifier.setPaid : null,
        ),
      if (!kind.isFixed || state.paid)
        _DateField(
          label: entryDateLabel(kind),
          compact: quick,
          date: state.date,
          // 고정 지출의 지급한 날, 고정 수입의 받은 날은 지급 완료·받음 완료 스위치로 비운다.
          onClear: kind.isFixed || !enabled ? null : notifier.clearDate,
          onTap: enabled ? () => _pickDate(state) : null,
        ),
      if (newExpense &&
          !_memoExpanded &&
          !problems.contains(EntryProblem.memoTooLong))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('entry-add-memo'),
            style: TextButton.styleFrom(
              foregroundColor: context.appColors.accentText,
            ),
            onPressed: enabled
                ? () => setState(() => _memoExpanded = true)
                : null,
            icon: const Icon(Icons.add),
            label: const Text('메모 추가'),
          ),
        )
      else
        LabeledField(
          label: '메모',
          child: TextField(
            key: const Key('entry-memo'),
            controller: _memo,
            autofocus: newExpense && _memoExpanded,
            enabled: enabled,
            maxLength: entryMemoMaxLength,
            decoration: InputDecoration(
              counterText: '',
              hintText: '메모를 남길 수 있어요 (선택)',
              errorText: errorOf({EntryProblem.memoTooLong}),
            ),
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            onChanged: (_) => notifier.textEdited(EntryTextField.memo),
          ),
        ),
      if (isEdit && template != null)
        TextButton(
          key: const Key('entry-stop'),
          style: TextButton.styleFrom(
            foregroundColor: scheme.error,
            minimumSize: const Size(64, 48),
          ),
          onPressed: enabled ? () => _confirmStop(kind) : null,
          child: Text('${entryKindLabel(kind)} 그만하기'),
        )
      else if (isEdit && installment != null)
        TextButton(
          key: const Key('entry-stop-installment'),
          style: TextButton.styleFrom(
            foregroundColor: scheme.error,
            minimumSize: const Size(64, 48),
          ),
          onPressed: enabled ? notifier.stopInstallment : null,
          child: const Text('할부 그만하기'),
        )
      else if (isEdit && templateKnown && installmentKnown)
        TextButton.icon(
          key: const Key('entry-trash'),
          style: TextButton.styleFrom(
            foregroundColor: scheme.error,
            minimumSize: const Size(64, 48),
          ),
          onPressed: enabled ? notifier.trash : null,
          icon: const Icon(Icons.delete_outline, size: 20),
          label: const Text('휴지통에 넣기', semanticsIdentifier: 'entry-trash'),
        ),
    ];
    return DismissKeyboardOnBack(
      keypadVisible: showKeypad,
      child: Scaffold(
        backgroundColor: scheme.surfaceContainerLowest,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  FormNavBar(
                    title: !isEdit
                        ? '${entryTabLabel(EntryTab.of(kind))} 추가'
                        : template != null
                        ? '${entryKindLabel(kind)} 고치기'
                        : '항목 고치기',
                    closeKey: const Key('entry-close'),
                    identifier: 'entry-form-title',
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: quick ? 8 : 18,
                        children: fields,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('entry-save'),
                        onPressed: enabled ? _save : null,
                        child: const Text(
                          '저장',
                          semanticsIdentifier: 'entry-save',
                        ),
                      ),
                    ),
                  ),
                  if (showKeypad)
                    AmountKeypad(
                      key: const Key('amount-keypad'),
                      onKey: enabled ? _enterAmount : null,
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

/// 새 추가 지출을 신용카드 할부로 적는 칸. 스위치를 켜면 할부 개월 수·수수료·무이자 회차 수를 받고,
/// 회차별 금액을 미리 보여준다.
///
/// 금액 칸의 [total]은 할부 원금(총금액)이고, 수수료를 더한 것을 개월 수로 나눠 회차마다 넣는다.
/// 수수료는 무이자 회차 다음 회차부터만 붙는다([installmentRoundAmounts]).
class _InstallmentFields extends StatelessWidget {
  const _InstallmentFields({
    required this.on,
    required this.enabled,
    required this.total,
    required this.months,
    required this.fee,
    required this.freeMonths,
    required this.problems,
    required this.onChanged,
    required this.onEdited,
  });

  final bool on;
  final bool enabled;

  /// 금액 칸에 적은 할부 원금(원). 아직 비었으면 null이다.
  final int? total;
  final TextEditingController months;
  final TextEditingController fee;
  final TextEditingController freeMonths;

  /// 저장할 때 걸린 할부 칸의 문제. 칸마다 자기 문제만 아래에 보여준다.
  final Set<InstallmentProblem> problems;
  final ValueChanged<bool> onChanged;
  final VoidCallback onEdited;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String? errorOf(InstallmentProblem problem) => problems.contains(problem)
        ? keepAll(installmentProblemMessage(problem))
        : null;
    final roundCount = int.tryParse(months.text);
    final feeAmount = parseWon(fee.text) ?? 0;
    final free = int.tryParse(freeMonths.text) ?? 0;
    // 범위 밖의 개월 수로는 미리보기를 만들지 않는다. 큰 수를 적으면 그만큼 긴 목록을 만들어 화면이 멈춘다.
    final amounts =
        total == null ||
            roundCount == null ||
            roundCount < installmentMinMonths ||
            roundCount > installmentMaxMonths
        ? const <int>[]
        : installmentRoundAmounts(
            amount: total!,
            months: roundCount,
            fee: feeAmount,
            freeMonths: free,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('entry-installment'),
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: enabled ? onChanged : null,
          title: Text(
            '할부로 나눠 내기',
            // 켜고 끄는 것을 Maestro가 찾을 수 있게 한다. 줄 전체가 하나의 semantics 노드로 합쳐진다.
            semanticsIdentifier: 'entry-installment',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          subtitle: Text(
            keepAll('총금액을 적고 개월 수만큼 나누면, 이번 달부터 매달 일상 지출로 기록돼요.'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.appColors.textMuted,
            ),
          ),
        ),
        if (errorOf(InstallmentProblem.notCard) ??
                errorOf(InstallmentProblem.titleTooLongWithRound)
            case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              message,
              key: const Key('entry-installment-error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        if (on) ...[
          const SizedBox(height: 16),
          LabeledField(
            label: '할부 개월 수',
            identifier: 'entry-installment-months',
            child: TextField(
              key: const Key('entry-installment-months'),
              controller: months,
              enabled: enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                // 가장 긴 할부가 36개월이라 두 자리면 넉넉하다.
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: InputDecoration(
                hintText: '예: 6',
                suffixIcon: const _FieldUnit('개월'),
                errorText: errorOf(InstallmentProblem.monthsInvalid),
              ),
              textInputAction: TextInputAction.done,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (_) => onEdited(),
            ),
          ),
          const SizedBox(height: 22),
          LabeledField(
            label: '할부 수수료',
            identifier: 'entry-installment-fee',
            child: TextField(
              key: const Key('entry-installment-fee'),
              controller: fee,
              enabled: enabled,
              keyboardType: TextInputType.number,
              inputFormatters: const [WonInputFormatter()],
              decoration: InputDecoration(
                hintText: '무이자면 비워 두세요',
                suffixIcon: const _FieldUnit('원'),
                errorText: errorOf(InstallmentProblem.feeNegative),
              ),
              textInputAction: TextInputAction.done,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (_) => onEdited(),
            ),
          ),
          if (feeAmount > 0) ...[
            const SizedBox(height: 22),
            LabeledField(
              label: '앞의 무이자 회차',
              identifier: 'entry-installment-free-months',
              child: TextField(
                key: const Key('entry-installment-free-months'),
                controller: freeMonths,
                enabled: enabled,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: InputDecoration(
                  hintText: '부분 무이자가 아니면 비워 두세요',
                  suffixIcon: const _FieldUnit('회차'),
                  errorText: errorOf(InstallmentProblem.freeMonthsInvalid),
                ),
                textInputAction: TextInputAction.done,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                onChanged: (_) => onEdited(),
              ),
            ),
          ],
          if (amounts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              keepAll(installmentRoundsText(amounts)),
              key: const Key('entry-installment-rounds'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.appColors.accentText,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// 고치는 추가 지출이 어느 할부의 몇 회차인지 알려 주는 줄. 할부 자체는 여기서 고치지 않는다.
class _InstallmentNote extends StatelessWidget {
  const _InstallmentNote({required this.installment, required this.month});

  final Installment installment;
  final YearMonth month;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final round = installment.roundOf(month);
    return Container(
      key: const Key('entry-installment-note'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        keepAll(
          '${won(installment.amount)} ${installment.months}개월 할부의 '
          '$round번째 회차예요.\n할부를 그만하면 이 달부터 남은 회차가 휴지통에 들어가요.',
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

/// 입력란 오른쪽 끝의 단위 글자('개월', '원').
///
/// [LabeledField](MergeSemantics) 안에서는 입력란 장식의 semantics 노드가 부모에 합쳐지지 않아
/// Flutter 3.47의 단언(`node.isMergedIntoParent`)이 깨진다. 이름표가 이미 뜻을 알려 주므로 화면 읽기 도구에서 뺀다.
class _FieldUnit extends StatelessWidget {
  const _FieldUnit(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: context.appColors.textMuted,
          ),
        ),
      ),
    );
  }
}

/// 고치는 고정 지출·고정 수입의 '다음 달부터도 이 금액으로' 체크. 끄면 금액은 그달([month]월)만 바뀐다.
class _AmountForLater extends StatelessWidget {
  const _AmountForLater({
    required this.value,
    required this.month,
    required this.onChanged,
  });

  final bool value;
  final int month;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onChanged = this.onChanged;
    return CheckboxListTile(
      key: const Key('entry-amount-for-later'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
      title: Text(
        '다음 달부터도 이 금액으로',
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        keepAll(value ? '다음 달부터 만드는 항목도 이 금액이에요.' : '체크하지 않으면 $month월에만 바뀌어요.'),
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}

/// 고정 지출의 지급 완료 스위치. 켜면 지급한 날 칸이 나온다. [income]이면 고정 수입의 받음 완료와 받은 날이다.
class _PaidSwitch extends StatelessWidget {
  const _PaidSwitch({
    required this.income,
    required this.paidByCard,
    required this.hasAmount,
    required this.automaticHistory,
    required this.scheduled,
    required this.paid,
    required this.onChanged,
  });

  final bool income;
  final bool paidByCard;
  final bool hasAmount;
  final bool automaticHistory;
  final bool scheduled;
  final bool paid;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = [
      if (paidByCard)
        '신용카드 사용분에 포함돼요. 대금 출금은 따로 기록해 주세요.'
      else if (paid && hasAmount)
        income ? '들어온 돈에 포함돼요.' : '나간 돈에 포함돼요.',
      if (automaticHistory)
        '예정일에 자동 완료한 이력이 있어요. 실제 입출금을 확인해 주세요.'
      else if (!paid && scheduled)
        !income && !hasAmount
            ? '금액이 미정이면 자동으로 지급 완료하지 않아요.'
            : '예정일부터 가계부를 열면 자동으로 완료해요. 실제 입출금을 확인해 주세요.',
    ].join('\n');
    return SwitchListTile(
      key: Key(income ? 'entry-received' : 'entry-paid'),
      contentPadding: EdgeInsets.zero,
      value: paid,
      onChanged: onChanged,
      title: Text(
        income ? '받음 완료' : '지급 완료',
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: note.isEmpty
          ? null
          : Text(keepAll(note), style: theme.textTheme.bodySmall),
    );
  }
}

/// 날짜 칸. 누르면 달력이 뜬다. [onClear]가 있으면 날짜를 비우는 단추를 둔다.
///
/// 안에 '날짜 지우기' 단추가 따로 있어서 [LabeledField](이름표와 칸을 하나로 합침)를 쓰지 않고,
/// 칸을 이름표·날짜를 읽어 주는 버튼으로 직접 알린다.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
    required this.onClear,
    required this.compact,
  });

  final String label;
  final DateTime? date;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = this.date;
    final onClear = this.onClear;
    final text = date == null ? null : entryLongDate(date);
    final title = ExcludeSemantics(
      child: Text(label, style: theme.textTheme.labelMedium),
    );
    final field = Semantics(
      container: true,
      button: true,
      label: label,
      value: text ?? '고르지 않음',
      child: InkWell(
        key: const Key('entry-date'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: InputDecorator(
          isEmpty: text == null,
          decoration: InputDecoration(
            isDense: compact,
            hintText: '날짜를 고를 수 있어요 (선택)',
            enabled: onTap != null,
            suffixIcon: text == null || onClear == null
                ? const ExcludeSemantics(
                    child: Icon(Icons.calendar_today_outlined, size: 20),
                  )
                : IconButton(
                    key: const Key('entry-date-clear'),
                    tooltip: '날짜 지우기',
                    onPressed: onClear,
                    icon: const Icon(Icons.close, size: 20),
                  ),
          ),
          child: ExcludeSemantics(
            child: Text(text ?? '', style: theme.textTheme.bodyLarge),
          ),
        ),
      ),
    );
    if (compact &&
        text != null &&
        MediaQuery.textScalerOf(context).scale(16) <= 20) {
      return Row(
        spacing: 16,
        children: [
          title,
          Expanded(child: field),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [title, field],
    );
  }
}
