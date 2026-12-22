import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/repository/entries_repository.dart';
import '../../domain/repository/installments_repository.dart';
import '../../domain/repository/templates_repository.dart';
import '../../core/providers/entry_preferences_provider.dart';
import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/entry_edit.dart';
import '../../domain/model/expense_template.dart';
import '../../domain/model/installment.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/ledger_period.dart';
import '../../domain/model/member.dart';
import '../../domain/model/payment_method.dart';
import '../../domain/model/year_month.dart';
import '../../core/widget/won_input.dart';

/// 입력 화면을 여는 값. 새 항목이면 [entry]가 null이다.
@immutable
class EntryFormArgs {
  /// [month]에 [kind] 항목을 새로 더한다. [date]를 주면(달력에서 고른 날) 날짜를 그날로 채운다.
  const EntryFormArgs.add({required this.kind, required this.month, this.date})
    : entry = null;

  /// [month]에 있는 [entry]를 고친다. 종류는 바꿀 수 없다.
  EntryFormArgs.edit({required LedgerEntry this.entry, required this.month})
    : kind = entry.kind,
      date = null;

  final EntryKind kind;

  /// 항목이 들어가는(들어 있는) 달.
  final YearMonth month;
  final LedgerEntry? entry;

  /// 새 항목의 처음 날짜. 고정 지출은 지급 전으로 시작해서 쓰지 않는다.
  final DateTime? date;

  // 같은 항목을 고치는 화면이면 같은 값으로 본다. 항목 내용이 그사이 바뀌어도 화면은 처음 값으로 시작한다.
  @override
  bool operator ==(Object other) =>
      other is EntryFormArgs &&
      other.kind == kind &&
      other.month == month &&
      other.entry?.id == entry?.id &&
      other.date == date;

  @override
  int get hashCode => Object.hash(kind, month, entry?.id, date);
}

/// 글자를 고치면 그 칸의 문제를 지우는 입력란.
enum EntryTextField { amount, title, memo }

/// 진행 중인 동작. [stop]은 고정 지출 그만하기다.
enum EntryFormAction { save, trash, stop }

/// 스낵바로 알릴 일회성 실패.
enum EntryFormFailure {
  /// 고치기·휴지통은 온라인에서만 된다.
  offline,

  /// 그사이 상대가 휴지통에 넣었거나 지웠다.
  gone,

  /// 화면을 연 뒤 지금 가계부가 다른 가계부로 바뀌었다(다른 가계부에 저장되지 않게 막는다).
  ledgerChanged,
  save,
  trash,
  stop,
}

/// 입력 화면이 닫히며 알려 줄 결과. 휴지통에 넣었거나 고정 지출을 그만했으면 목록이 '되돌리기'를 띄운다.
sealed class EntryFormOutcome {
  const EntryFormOutcome();

  static const saved = EntrySaved();
  static const trashed = EntryTrashed();
}

/// 저장했다.
final class EntrySaved extends EntryFormOutcome {
  const EntrySaved();
}

/// 휴지통에 넣었다.
final class EntryTrashed extends EntryFormOutcome {
  const EntryTrashed();
}

/// 고정 지출·고정 수입을 그만했다. 되돌리기에 쓸 그만하기 전의 반복 설정과 휴지통에 넣은 달을 담는다.
final class FixedEntryStopped extends EntryFormOutcome {
  const FixedEntryStopped({required this.template, required this.months});

  final ExpenseTemplate template;
  final List<YearMonth> months;
}

/// 신용카드 할부를 그만했다. 되돌리기에 쓸 그만하기 전의 할부와 휴지통에 넣은 달을 담는다.
///
/// 되돌리기는 스낵바가 떠 있는 동안 가계부를 바꿔도 **그만한 가계부**([ledgerId])에 되돌린다.
final class InstallmentStopped extends EntryFormOutcome {
  const InstallmentStopped({
    required this.ledgerId,
    required this.installment,
    required this.months,
  });

  /// 할부를 그만한 가계부. 되돌리기는 지금 보는 가계부가 아니라 이 가계부에 되돌린다.
  final String ledgerId;
  final Installment installment;
  final List<YearMonth> months;
}

/// 입력 화면 상태. 고른 값(종류·누가·분류·결제수단·카드·날짜·매달 예정일)과 진행 상태를 담는다.
/// 금액·내용·메모 글자는 화면의 입력란이 갖고, 저장할 때 넘겨받는다.
@immutable
class EntryFormState {
  const EntryFormState({
    required this.kind,
    required this.memberId,
    this.categoryId,
    this.paymentMethodId,
    this.cardId,
    this.date,
    this.dueDay,
    this.dayOff,
    this.amountForLater = false,
    this.installment = false,
    this.problems = const {},
    this.installmentProblems = const {},
    this.pending,
    this.failure,
    this.conflict,
    this.outcome,
  });

  final EntryKind kind;

  /// 누구 몫인지. 이름표 자리 이름(`owner`·`partner`).
  final String memberId;
  final String? categoryId;
  final String? paymentMethodId;
  final String? cardId;

  /// 받은 날·지급한 날·쓴 날·출금일. 고정 지출은 이 값이 있으면 지급 완료, 고정 수입은 받음 완료다.
  final DateTime? date;

  /// 고정 지출·고정 수입의 매달 예정일(1~31, 31은 말일). 고치는 항목에서 아직 고르지 않았으면 null이고,
  /// 그때는 반복 설정의 예정일을 보여 주며([EntryFormNotifier.templateOf]) 저장해도 예정일을 바꾸지 않는다.
  final int? dueDay;

  /// 고정 지출·고정 수입의 예정일이 쉬는 날일 때 옮기는 방향. 고치는 항목에서 아직 고르지 않았으면 null이고,
  /// 그때는 반복 설정의 값을 보여 주며 저장해도 바꾸지 않는다. 새 항목은 null이면 그 전 영업일([DueDayOffShift.before])이다.
  final DueDayOffShift? dayOff;

  /// 고치는 고정 지출·고정 수입의 금액을 다음 달부터도 쓸지('다음 달부터도 이 금액으로'). 끄면 그달만 바뀐다.
  final bool amountForLater;

  /// 새 추가 지출을 신용카드 할부로 적을지. 결제수단이 신용카드일 때만 켤 수 있다.
  final bool installment;

  /// 입력란 아래에 보여 줄 문제.
  final Set<EntryProblem> problems;

  /// 할부 칸 아래에 보여 줄 문제.
  final Set<InstallmentProblem> installmentProblems;

  /// 진행 중인 동작. null이면 쉬는 중이다.
  final EntryFormAction? pending;

  /// 스낵바로 알릴 실패. 화면이 알린 뒤 [EntryFormNotifier.failureShown]으로 끈다.
  final EntryFormFailure? failure;

  /// 고치기 화면을 연 사이 상대가 같은 칸을 다르게 고쳐서 저장하지 않았을 때. 화면이 어느 값을 남길지 묻는 창을 띄우고
  /// [EntryFormNotifier.conflictShown]으로 끈다. 고른 값으로 다시 저장한다([EntryFormNotifier.save]의 choice).
  final EntryEditConflict? conflict;

  /// 저장하거나 휴지통에 넣어 화면을 닫을 때. 화면이 이 값으로 닫힌다.
  final EntryFormOutcome? outcome;

  /// 진행 중이거나 이미 끝나 닫히는 중이다. 버튼을 막는다.
  bool get busy => pending != null || outcome != null;

  /// 고정 지출의 지급 완료·고정 수입의 받음 완료 스위치.
  bool get paid => date != null;

  /// 고른 값과 문제를 바꾼다. 날짜와 진행 상태는 그대로 둔다.
  EntryFormState copyWith({
    String? memberId,
    String? categoryId,
    String? paymentMethodId,
    bool clearPayment = false,
    String? cardId,
    int? dueDay,
    DueDayOffShift? dayOff,
    bool? amountForLater,
    bool? installment,
    Set<EntryProblem>? problems,
    Set<InstallmentProblem>? installmentProblems,
  }) => EntryFormState(
    kind: kind,
    memberId: memberId ?? this.memberId,
    categoryId: categoryId ?? this.categoryId,
    paymentMethodId: clearPayment
        ? null
        : paymentMethodId ?? this.paymentMethodId,
    cardId: cardId ?? this.cardId,
    date: date,
    dueDay: dueDay ?? this.dueDay,
    dayOff: dayOff ?? this.dayOff,
    amountForLater: amountForLater ?? this.amountForLater,
    installment: installment ?? this.installment,
    problems: problems ?? this.problems,
    installmentProblems: installmentProblems ?? this.installmentProblems,
    pending: pending,
    failure: failure,
    conflict: conflict,
    outcome: outcome,
  );

  /// 날짜를 바꾼다. null이면 날짜를 비운다.
  EntryFormState withDate(DateTime? date) => EntryFormState(
    kind: kind,
    memberId: memberId,
    categoryId: categoryId,
    paymentMethodId: paymentMethodId,
    cardId: cardId,
    date: date,
    dueDay: dueDay,
    dayOff: dayOff,
    amountForLater: amountForLater,
    installment: installment,
    problems: problems,
    installmentProblems: installmentProblems,
    pending: pending,
    failure: failure,
    conflict: conflict,
    outcome: outcome,
  );

  /// 진행 상태(진행 중인 동작·실패·겹침·결과)를 한꺼번에 바꾼다. 넘기지 않은 것은 비운다.
  EntryFormState withStatus({
    EntryFormAction? pending,
    EntryFormFailure? failure,
    EntryEditConflict? conflict,
    EntryFormOutcome? outcome,
  }) => EntryFormState(
    kind: kind,
    memberId: memberId,
    categoryId: categoryId,
    paymentMethodId: paymentMethodId,
    cardId: cardId,
    date: date,
    dueDay: dueDay,
    dayOff: dayOff,
    amountForLater: amountForLater,
    installment: installment,
    problems: problems,
    installmentProblems: installmentProblems,
    pending: pending,
    failure: failure,
    conflict: conflict,
    outcome: outcome,
  );

  @override
  bool operator ==(Object other) =>
      other is EntryFormState &&
      other.kind == kind &&
      other.memberId == memberId &&
      other.categoryId == categoryId &&
      other.paymentMethodId == paymentMethodId &&
      other.cardId == cardId &&
      other.date == date &&
      other.dueDay == dueDay &&
      other.dayOff == dayOff &&
      other.amountForLater == amountForLater &&
      other.installment == installment &&
      setEquals(other.problems, problems) &&
      setEquals(other.installmentProblems, installmentProblems) &&
      other.pending == pending &&
      other.failure == failure &&
      other.conflict == conflict &&
      other.outcome == outcome;

  @override
  int get hashCode => Object.hash(
    kind,
    memberId,
    categoryId,
    paymentMethodId,
    cardId,
    date,
    dueDay,
    dayOff,
    amountForLater,
    installment,
    Object.hashAllUnordered(problems),
    Object.hashAllUnordered(installmentProblems),
    pending,
    failure,
    conflict,
    outcome,
  );
}

final entryFormNotifierProvider = NotifierProvider.autoDispose
    .family<EntryFormNotifier, EntryFormState, EntryFormArgs>(
      EntryFormNotifier.new,
    );

/// 항목 입력·수정 화면의 Notifier. 새 항목을 더하거나, 있는 항목을 고치거나 휴지통에 넣는다.
///
/// 화면을 연 가계부를 붙잡아 두고 그 가계부에만 쓴다. 그사이 지금 가계부가 바뀌면 쓰지 않고
/// [EntryFormFailure.ledgerChanged]로 알린다(화면도 닫힌다).
///
/// 고정 지출·고정 수입은 반복 설정과 함께 더하고 고치며, 지우는 대신 그만한다(`TemplateUseCases`). 반복 설정이 없는
/// 옛 고정 지출과 그만한 뒤 남은 항목은 다른 항목처럼 고치고 휴지통에 넣는다. 새 항목은 오프라인에서도 더할 수 있고,
/// 반복 설정 쓰기와 고치기·휴지통은
/// 온라인에서만 된다(docs/plan.md). 끝나면 [EntryFormState.outcome]을 채우고, 화면이 그 값으로 닫힌다.
class EntryFormNotifier extends Notifier<EntryFormState> {
  EntryFormNotifier(this.args);

  final EntryFormArgs args;

  // 화면을 연 가계부. 저장·휴지통·그만하기는 이 가계부에만 한다.
  String? _ledgerId;
  bool _pickedPayment = false;

  // 고치는 고정 지출·고정 수입의 반복 설정이 화면을 열 때(그때 목록을 아직 못 받았으면 목록을 처음 받았을 때) 가졌던
  // 매달 예정일. 저장할 때 그사이 상대가 매달 예정일을 바꿨는지 견주는 데 쓴다.
  int? _startDueDay;

  // 같은 때의 쉬는 날 처리. 그사이 상대가 바꿨는지 견주는 데 쓴다.
  DueDayOffShift? _startDayOff;

  @override
  EntryFormState build() {
    _ledgerId = ref.read(currentLedgerProvider)?.id;
    final entry = args.entry;
    _startDueDay = _templateDueDay();
    _startDayOff = _templateDayOff();
    // 목록을 아직 못 받았으면 처음 받은 값으로 정해 두고 바꾸지 않는다. 예정일을 고를 때 정하면 그사이 상대가 바꾼 값이
    // 기준이 돼, 화면에 보이던 날을 다시 누르기만 해도 상대의 매달 예정일을 되돌린다.
    if (_startDueDay == null && entry != null && entry.kind.isFixed) {
      ref.listen(templatesProvider, (_, next) {
        final template = templateOf(next.value);
        if (_startDueDay != null || template == null) return;
        _startDueDay = template.dueDay;
        _startDayOff = template.dayOff;
      });
    }
    if (entry != null) {
      final draft = EntryDraft.of(entry);
      return EntryFormState(
        kind: draft.kind,
        memberId: draft.memberId,
        categoryId: draft.categoryId,
        paymentMethodId: draft.paymentMethodId,
        cardId: draft.cardId,
        date: draft.date,
      );
    }
    // 최근 수단과 목록은 어느 쪽이 먼저 도착해도 된다. 사용자가 고른 뒤에는 바꾸지 않는다.
    if (args.kind == EntryKind.extra || args.kind == EntryKind.planned) {
      ref.listen(lastPaymentMethodProvider, (_, _) => _suggestPayment());
      ref.listen(paymentMethodsProvider, (_, next) {
        if (next.asData == null || state.busy) return;
        _clearUnavailablePayment();
        _suggestPayment();
      });
    }
    // 누가는 처음에 나다. 관리자면 owner, 초대로 들어온 사람이면 partner.
    final uid = ref.read(authUserProvider).value?.uid;
    final ledger = ref.read(currentLedgerProvider);
    final mine = uid == null ? null : ledger?.slotOf(uid);
    return EntryFormState(
      kind: args.kind,
      paymentMethodId: args.kind == EntryKind.extra ? _recentPayment() : null,
      memberId: (mine ?? MemberSlot.owner).name,
      date: _defaultDate(args.kind),
    );
  }

  String? _recentPayment() {
    if (_openedLedger() == null) return null;
    final id = ref.read(lastPaymentMethodProvider).asData?.value;
    final methods = ref.read(paymentMethodsProvider).asData?.value;
    return methods != null && methods.any((m) => !m.hidden && m.id == id)
        ? id
        : null;
  }

  bool _unavailablePayment(String id) {
    final methods = ref.read(paymentMethodsProvider).asData?.value;
    return methods != null && !methods.any((m) => !m.hidden && m.id == id);
  }

  // 상대가 숨기거나 지운 수단은 다시 고르게 한다. 직접 고른 적이 있으면 추천으로 대체하지 않는다.
  void _clearUnavailablePayment() {
    final id = state.paymentMethodId;
    if (id == null || !_unavailablePayment(id)) return;
    state = state.copyWith(
      clearPayment: true,
      installment: false,
      installmentProblems: const {},
      problems: {...state.problems, EntryProblem.paymentMethodMissing},
    );
  }

  void _suggestPayment() {
    if (_pickedPayment || state.kind != EntryKind.extra || state.busy) return;
    final id = _recentPayment();
    if (id == state.paymentMethodId) return;
    state = state.copyWith(
      paymentMethodId: id,
      clearPayment: id == null,
      installment: false,
      problems: id == null
          ? state.problems
          : ({...state.problems}..remove(EntryProblem.paymentMethodMissing)),
    );
  }

  // 화면을 연 가계부. 그사이 지금 가계부가 다른 가계부로 바뀌었거나 없어졌으면 null이다.
  Ledger? _openedLedger() {
    final ledger = ref.read(currentLedgerProvider);
    return ledger != null && ledger.id == _ledgerId ? ledger : null;
  }

  DateTime get _today {
    final now = ref.read(clockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  // 새 항목의 날짜: 달력에서 고른 날이 있으면 그날, 없으면 보는 달이 이번 달일 때 오늘, 아니면 비운다.
  // 고정 지출·고정 수입은 지급 전·받기 전으로 시작한다.
  DateTime? _defaultDate(EntryKind kind) {
    if (kind.isFixed) return null;
    final picked = args.date;
    if (picked != null) return DateTime(picked.year, picked.month, picked.day);
    final today = _today;
    return _inPeriod(today) ? today : null;
  }

  // 그달 가계부의 기간(달력대로면 그달 1일~말일, 월급날 기준이면 전달 25일~그달 24일 같은 날들).
  LedgerPeriod get _period => ref.read(ledgerPeriodProvider(args.month));

  bool _inPeriod(DateTime day) {
    final (:first, :last) = _period;
    return !day.isBefore(first) && !day.isAfter(last);
  }

  /// 종류를 바꾼다. 새 항목에서만 된다. 누가·결제수단은 남기고, 분류·카드·날짜는 그 종류의 처음 값으로 돌린다.
  void selectKind(EntryKind kind) {
    if (args.entry != null || state.busy || kind == state.kind) return;
    final keepsPayment = kind == EntryKind.planned || kind == EntryKind.extra;
    if (!keepsPayment) _pickedPayment = false;
    final paymentMethodId = keepsPayment && _pickedPayment
        ? state.paymentMethodId
        : kind == EntryKind.extra
        ? _recentPayment()
        : null;
    state = EntryFormState(
      kind: kind,
      memberId: state.memberId,
      paymentMethodId: paymentMethodId,
      date: _defaultDate(kind),
      // 할부는 추가 지출만이라 다른 종류로 바꾸면 꺼진다.
      installment:
          state.installment &&
          kind == EntryKind.extra &&
          _isCard(paymentMethodId),
    );
  }

  /// 새 추가 지출을 신용카드 할부로 적을지 정한다. 결제수단이 신용카드가 아니면 켜지지 않는다.
  void setInstallment(bool value) {
    if (state.busy || args.entry != null) return;
    state = state.copyWith(
      installment: value && _isCard(state.paymentMethodId),
      installmentProblems: const {},
    );
  }

  /// 할부 칸(개월 수·수수료·무이자 회차)의 글자를 고치면 할부 문제를 지운다.
  void installmentEdited() {
    if (state.installmentProblems.isEmpty) return;
    state = state.copyWith(installmentProblems: const {});
  }

  /// 고치는 추가 지출이 어느 할부의 회차인지. 할부로 만든 항목이 아니거나 목록을 아직 받지 못했으면 null이다.
  Installment? installmentOf(List<Installment>? installments) {
    final entry = args.entry;
    if (entry == null || entry.kind != EntryKind.extra) return null;
    return installments
        ?.where(
          (i) => switch (i.roundOf(args.month)) {
            final round? => i.entryIdOfRound(round) == entry.id,
            null => false,
          },
        )
        .firstOrNull;
  }

  // 결제수단 [id]가 신용카드인지. 목록을 아직 받지 못했으면 false다.
  bool _isCard(String? id) =>
      ref
          .read(paymentMethodsProvider)
          .value
          ?.any((m) => m.id == id && m.kind == PaymentKind.card) ??
      false;

  /// 고치는 고정 지출·고정 수입의 반복 설정. 새 항목이거나, 고정 지출·고정 수입이 아니거나,
  /// 반복 설정이 없으면(옛 고정 지출, 그만한 뒤 남은 항목) null이다.
  ///
  /// 반복 설정 목록을 아직 받지 못했으면 null이다. 화면은 같은 값을 공급자에서 직접 그린다.
  ExpenseTemplate? templateOf(List<ExpenseTemplate>? templates) {
    final entry = args.entry;
    if (entry == null || !entry.kind.isFixed) return null;
    return templates
        ?.where((t) => t.id == entry.id && t.kind == entry.kind)
        .firstOrNull;
  }

  // 고치는 고정 지출·고정 수입의 반복 설정이 지금 가진 매달 예정일. 고치는 고정 지출·고정 수입이 아니거나,
  // 반복 설정 목록을 아직 못 받았거나, 반복 설정이 없으면 null이다.
  int? _templateDueDay() {
    final entry = args.entry;
    if (entry == null || !entry.kind.isFixed) return null;
    return templateOf(ref.read(templatesProvider).value)?.dueDay;
  }

  // 같은 반복 설정의 쉬는 날 처리. 없으면 null이다.
  DueDayOffShift? _templateDayOff() {
    final entry = args.entry;
    if (entry == null || !entry.kind.isFixed) return null;
    return templateOf(ref.read(templatesProvider).value)?.dayOff;
  }

  /// 고정 지출·고정 수입의 예정일이 쉬는 날일 때 옮길 방향을 고른다(그 전 영업일·다음 영업일·그대로).
  void selectDayOff(DueDayOffShift dayOff) {
    if (state.busy) return;
    state = state.copyWith(dayOff: dayOff);
  }

  /// 고정 지출·고정 수입의 매달 예정일을 고른다.
  void selectDueDay(int day) {
    if (state.busy) return;
    state = state.copyWith(
      dueDay: day,
      problems: {...state.problems}..remove(EntryProblem.dueDayMissing),
    );
  }

  /// 고치는 고정 지출·고정 수입의 금액을 다음 달부터도 쓸지 정한다.
  void setAmountForLater(bool value) {
    if (state.busy) return;
    state = state.copyWith(amountForLater: value);
  }

  /// 누구 몫인지 고른다.
  void selectMember(MemberSlot slot) {
    if (state.busy) return;
    state = state.copyWith(memberId: slot.name);
  }

  /// 고정 지출의 분류를 고른다.
  void selectCategory(String id) {
    if (state.busy) return;
    state = state.copyWith(
      categoryId: id,
      problems: {...state.problems}..remove(EntryProblem.categoryMissing),
    );
  }

  /// 결제수단을 고른다. 신용카드가 아닌 것을 고르면 할부가 꺼진다.
  void selectPaymentMethod(String id) {
    if (state.busy) return;
    _pickedPayment = true;
    state = state.copyWith(
      paymentMethodId: id,
      installment: state.installment && _isCard(id),
      problems: {...state.problems}..remove(EntryProblem.paymentMethodMissing),
    );
  }

  /// 카드 지출이 빠져나간 카드를 고른다.
  void selectCard(String id) {
    if (state.busy) return;
    state = state.copyWith(
      cardId: id,
      problems: {...state.problems}..remove(EntryProblem.cardMissing),
    );
  }

  /// 날짜를 고른다. 시각은 버리고 날짜만 남긴다. 그달 가계부의 기간 밖이면 고르지 않는다
  /// (날짜 시트를 연 동안 다른 기기에서 가계부 시작일을 바꿔 기간이 줄어든 경우). 이미 있던 날짜는 그대로 둔다.
  void selectDate(DateTime date) {
    if (state.busy) return;
    final day = DateTime(date.year, date.month, date.day);
    if (!_inPeriod(day)) return;
    state = state.withDate(day);
  }

  /// 날짜를 비운다. 고정 지출·고정 수입이면 지급 전·받기 전이 된다.
  void clearDate() {
    if (state.busy) return;
    state = state.withDate(null);
  }

  /// 고정 지출의 지급 완료·고정 수입의 받음 완료 스위치. 켜면 지급한 날·받은 날을 오늘로 채우고
  /// (그달 가계부의 기간 밖이면 기간의 첫날·마지막 날), 끄면 비운다.
  void setPaid(bool paid) {
    if (state.busy) return;
    state = state.withDate(paid ? _clampToPeriod(_today) : null);
  }

  DateTime _clampToPeriod(DateTime day) {
    final (:first, :last) = _period;
    if (day.isBefore(first)) return first;
    if (day.isAfter(last)) return last;
    return day;
  }

  /// 글자를 고치면 그 칸의 문제를 지운다.
  void textEdited(EntryTextField field) {
    final cleared = switch (field) {
      EntryTextField.amount => {
        EntryProblem.amountMissing,
        EntryProblem.amountNegative,
      },
      EntryTextField.title => {
        EntryProblem.titleMissing,
        EntryProblem.titleTooLong,
      },
      EntryTextField.memo => {EntryProblem.memoTooLong},
    };
    if (!state.problems.any(cleared.contains)) return;
    state = state.copyWith(problems: state.problems.difference(cleared));
  }

  /// 입력란의 [amount]·[title]·[memo] 글자와 고른 값으로 저장한다.
  ///
  /// 입력에 문제가 있으면 [EntryFormState.problems]로 알리고 저장하지 않는다([entryProblemsOf], 고정 지출·고정 수입은
  /// [fixedEntryProblemsOf]). 새 고정 지출·고정 수입은 반복 설정과 함께 더하고, 반복 설정이 있는 것은 반복 설정과 함께
  /// 고친다. 둘 다 온라인에서만 된다. 다른 새 항목은 서버를 기다리지 않아 오프라인에서도 바로 끝나고,
  /// 고치기는 온라인에서만 된다(`SaveEntryUseCase`).
  ///
  /// 고치기는 화면을 열 때의 값과 견주어 내가 바꾼 칸만 쓰고, 그사이 상대가 바꾼 칸은 지킨다. 같은 칸을 둘이 다르게
  /// 바꿨으면 저장하지 않고 [EntryFormState.conflict]로 알린다. 화면이 묻고 고른 값([choice])으로 다시 부른다.
  Future<void> save({
    required String amount,
    required String title,
    required String memo,
    int? installmentMonths,
    int installmentFee = 0,
    int installmentFreeMonths = 0,
    EditConflictChoice? choice,
  }) async {
    final uid = ref.read(authUserProvider).value?.uid;
    if (state.busy || uid == null) return;
    final ledger = _openedLedger();
    if (ledger == null) {
      state = state.withStatus(failure: EntryFormFailure.ledgerChanged);
      return;
    }
    final entry = args.entry;
    if (entry == null) _clearUnavailablePayment();
    // 고치는 고정 지출·고정 수입은 반복 설정이 있는지 봐야 한다. 목록을 아직 받지 않았으면 받아 온다.
    var templates = ref.read(templatesProvider).value;
    if (entry != null && entry.kind.isFixed && templates == null) {
      state = state.withStatus(pending: EntryFormAction.save);
      try {
        templates = await _templates();
      } on Exception catch (e) {
        debugPrint('반복 설정 읽기 실패: $e');
        if (ref.mounted) {
          state = state.withStatus(failure: EntryFormFailure.save);
        }
        return;
      }
      if (!ref.mounted) return;
      state = state.withStatus();
    }
    final template = templateOf(templates);
    final fixed = state.kind.isFixed && (entry == null || template != null);
    final dueDay = state.dueDay ?? template?.dueDay;
    final trimmedMemo = memo.trim();
    final draft = EntryDraft(
      kind: state.kind,
      memberId: state.memberId,
      amount: parseWon(amount),
      title: title.trim(),
      categoryId: state.categoryId,
      paymentMethodId: state.paymentMethodId,
      cardId: state.cardId,
      date: state.date,
      // 반복 설정이 없는 고정 지출·고정 수입의 예정일은 입력 화면에서 고치지 않고 그대로 둔다.
      dueOn: switch (entry) {
        PlannedExpense(:final dueOn) || FixedIncome(:final dueOn) => dueOn,
        _ => null,
      },
      memo: trimmedMemo.isEmpty ? null : trimmedMemo,
    );
    final recent = entry == null && draft.kind == EntryKind.extra
        ? ref.read(lastPaymentMethodProvider.notifier)
        : null;
    void rememberPayment() {
      final id = draft.paymentMethodId;
      if (recent == null ||
          id == null ||
          !ref.mounted ||
          state.outcome != EntryFormOutcome.saved ||
          _unavailablePayment(id) ||
          _openedLedger() == null ||
          ref.read(authUserProvider).value?.uid != uid) {
        return;
      }
      unawaited(recent.remember(id));
    }

    // 할부는 새 추가 지출만이고, 저장은 할부 UseCase가 맡는다(회차 항목을 여러 달에 만든다).
    if (state.installment && entry == null && draft.kind == EntryKind.extra) {
      await _saveInstallment(
        ledger: ledger,
        draft: draft,
        months: installmentMonths,
        fee: installmentFee,
        freeMonths: installmentFreeMonths,
        uid: uid,
      );
      rememberPayment();
      return;
    }
    final problems = fixed
        ? fixedEntryProblemsOf(draft, dueDay: dueDay)
        : entryProblemsOf(draft);
    if (problems.isNotEmpty) {
      state = state.copyWith(problems: problems);
      return;
    }
    state = state.withStatus(pending: EntryFormAction.save);
    final templateUseCases = ref.read(templateUseCasesProvider);
    try {
      final refused = switch ((fixed, template, entry)) {
        (true, final template?, final original?) =>
          await templateUseCases.updateFixedEntry(
            ledger: ledger,
            month: args.month,
            template: template,
            original: original,
            entry: draft,
            // 고치기에는 새로 고른 예정일만 넘긴다. 고르지 않았으면 반복 설정과 그달 예정일을 그대로 둔다.
            dueDay: state.dueDay,
            startDueDay: _startDueDay,
            // 쉬는 날 처리도 새로 고른 것만 넘긴다.
            dayOff: state.dayOff,
            startDayOff: _startDayOff,
            amountForLater: state.amountForLater,
            uid: uid,
            choice: choice,
          ),
        (true, _, _) => await templateUseCases.addFixedEntry(
          ledger: ledger,
          month: args.month,
          entry: draft,
          dueDay: dueDay,
          dayOff: state.dayOff ?? DueDayOffShift.before,
          uid: uid,
        ),
        (false, _, _) =>
          await ref
              .read(entryUseCasesProvider)
              .saveEntry(
                ledger: ledger,
                month: args.month,
                original: entry,
                draft: draft,
                uid: uid,
                choice: choice,
              ),
      };
      if (!ref.mounted) return;
      state = refused.isEmpty
          ? state.withStatus(outcome: EntryFormOutcome.saved)
          : state.withStatus().copyWith(problems: refused);
      rememberPayment();
    } on EntryEditConflict catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(conflict: e);
    } on EntryWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _failureOf(e.reason));
    } on TemplateWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _templateFailureOf(e.reason));
    } on Exception catch (e) {
      debugPrint('항목 저장 실패: $e');
      if (!ref.mounted) return;
      state = state.withStatus(failure: EntryFormFailure.save);
    }
  }

  // 새 추가 지출을 신용카드 할부로 저장한다. 할부와 1회차(그 뒤 이미 있는 달도) 항목이 한꺼번에 생긴다.
  Future<void> _saveInstallment({
    required Ledger ledger,
    required EntryDraft draft,
    required int? months,
    required int fee,
    required int freeMonths,
    required String uid,
  }) async {
    state = state.withStatus(pending: EntryFormAction.save);
    try {
      final refused = await ref
          .read(installmentUseCasesProvider)
          .addInstallment(
            ledger: ledger,
            month: args.month,
            entry: draft,
            months: months,
            fee: fee,
            freeMonths: freeMonths,
            paidByCard: _isCard(draft.paymentMethodId),
            uid: uid,
          );
      if (!ref.mounted) return;
      state = refused.entry.isEmpty && refused.installment.isEmpty
          ? state.withStatus(outcome: EntryFormOutcome.saved)
          : state.withStatus().copyWith(
              problems: refused.entry,
              installmentProblems: refused.installment,
            );
    } on InstallmentWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _installmentFailureOf(e.reason));
    } on Exception catch (e) {
      debugPrint('할부 저장 실패: $e');
      if (!ref.mounted) return;
      state = state.withStatus(failure: EntryFormFailure.save);
    }
  }

  /// 고치는 추가 지출이 속한 신용카드 할부를 이 달부터 그만한다. 할부를 지우고 이 달과 뒤 달의 회차 항목을
  /// 휴지통에 넣는다. 앞의 달(이미 낸 회차)은 남는다.
  /// 온라인에서만 된다. 끝나면 되돌리기에 쓸 값을 [InstallmentStopped]로 남긴다.
  Future<void> stopInstallment() async {
    final uid = ref.read(authUserProvider).value?.uid;
    if (state.busy || uid == null) return;
    final ledger = _openedLedger();
    if (ledger == null) {
      state = state.withStatus(failure: EntryFormFailure.ledgerChanged);
      return;
    }
    state = state.withStatus(pending: EntryFormAction.stop);
    try {
      // 그사이 상대가 그만했으면 할부가 없다.
      final installment = installmentOf(await _installments());
      if (installment == null) {
        throw const InstallmentWriteException(InstallmentWriteFailure.notFound);
      }
      final months = await ref
          .read(installmentUseCasesProvider)
          .stopInstallment(
            ledger: ledger,
            installment: installment,
            month: args.month,
            uid: uid,
          );
      if (!ref.mounted) return;
      state = state.withStatus(
        outcome: InstallmentStopped(
          ledgerId: ledger.id,
          installment: installment,
          months: months,
        ),
      );
    } on InstallmentWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _installmentFailureOf(e.reason));
    } on Exception catch (e) {
      debugPrint('할부 그만하기 실패: $e');
      if (!ref.mounted) return;
      state = state.withStatus(failure: EntryFormFailure.stop);
    }
  }

  /// 고치는 항목을 휴지통에 넣는다. 온라인에서만 된다. 반복 설정이 있는 고정 지출·고정 수입은 [stop]으로 그만한다.
  ///
  /// 화면이 반복 설정 목록을 받기 전에 눌렸을 수 있어서, 목록을 다시 받아 반복 설정이 있으면 휴지통에 넣지 않는다
  /// (그 항목만 숨겨지고 반복 설정이 남지 않게). 화면은 목록을 받으면 '그만하기'로 바뀐다.
  Future<void> trash() async {
    final entry = args.entry;
    final uid = ref.read(authUserProvider).value?.uid;
    if (entry == null || state.busy || uid == null) return;
    final ledgerId = _openedLedger()?.id;
    if (ledgerId == null) {
      state = state.withStatus(failure: EntryFormFailure.ledgerChanged);
      return;
    }
    state = state.withStatus(pending: EntryFormAction.trash);
    try {
      final templates = await _templates();
      if (templateOf(templates) != null) {
        if (!ref.mounted) return;
        state = state.withStatus(failure: EntryFormFailure.trash);
        return;
      }
      await ref
          .read(entryUseCasesProvider)
          .trashEntry(
            ledgerId: ledgerId,
            month: args.month,
            entry: entry,
            templateIds: {for (final template in templates) template.id},
            uid: uid,
            startDay: ref.read(monthStartDayProvider),
            holidays: ref.read(todayHolidaysProvider),
          );
      if (!ref.mounted) return;
      state = state.withStatus(outcome: EntryFormOutcome.trashed);
    } on EntryWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _failureOf(e.reason));
    } on Exception catch (e) {
      debugPrint('항목 휴지통 넣기 실패: $e');
      if (!ref.mounted) return;
      state = state.withStatus(failure: EntryFormFailure.trash);
    }
  }

  /// 고치는 고정 지출·고정 수입을 이 달부터 그만한다. 반복 설정을 지우고 이 달과 뒤 달의 지급 전·받기 전 항목을
  /// 휴지통에 넣는다.
  /// 온라인에서만 된다. 끝나면 되돌리기에 쓸 값을 [FixedEntryStopped]로 남긴다.
  Future<void> stop() async {
    final uid = ref.read(authUserProvider).value?.uid;
    if (state.busy || uid == null) return;
    final ledger = _openedLedger();
    if (ledger == null) {
      state = state.withStatus(failure: EntryFormFailure.ledgerChanged);
      return;
    }
    state = state.withStatus(pending: EntryFormAction.stop);
    try {
      // 그사이 상대가 그만했으면 반복 설정이 없다.
      final template = templateOf(await _templates());
      if (template == null) {
        throw const TemplateWriteException(TemplateWriteFailure.notFound);
      }
      final months = await ref
          .read(templateUseCasesProvider)
          .stopFixedEntry(
            ledger: ledger,
            month: args.month,
            id: template.id,
            uid: uid,
          );
      if (!ref.mounted) return;
      state = state.withStatus(
        outcome: FixedEntryStopped(template: template, months: months),
      );
    } on TemplateWriteException catch (e) {
      if (!ref.mounted) return;
      state = state.withStatus(failure: _templateFailureOf(e.reason));
    } on Exception catch (e) {
      debugPrint('반복 설정 그만하기 실패: $e');
      if (!ref.mounted) return;
      state = state.withStatus(failure: EntryFormFailure.stop);
    }
  }

  // 할부 목록. 반복 설정 목록([_templates])과 같은 까닭으로 받는 동안 직접 듣는다.
  Future<List<Installment>> _installments() async {
    final installments = ref.listen(installmentsProvider.future, (_, _) {});
    try {
      return await installments.read();
    } finally {
      installments.close();
    }
  }

  // 반복 설정 목록. 아무도 듣지 않는 공급자는 멈춰 있어 값을 기다리면 끝나지 않으니, 받는 동안 직접 듣는다.
  Future<List<ExpenseTemplate>> _templates() async {
    final templates = ref.listen(templatesProvider.future, (_, _) {});
    try {
      return await templates.read();
    } finally {
      templates.close();
    }
  }

  /// 화면이 실패를 알린 뒤 부른다.
  void failureShown() =>
      state = state.withStatus(pending: state.pending, outcome: state.outcome);

  /// 화면이 겹침을 묻는 창을 띄웠다. 다시 띄우지 않게 끈다.
  void conflictShown() =>
      state = state.withStatus(pending: state.pending, outcome: state.outcome);

  static EntryFormFailure _failureOf(EntryWriteFailure reason) =>
      switch (reason) {
        EntryWriteFailure.offline => EntryFormFailure.offline,
        EntryWriteFailure.notFound => EntryFormFailure.gone,
      };

  static EntryFormFailure _templateFailureOf(TemplateWriteFailure reason) =>
      switch (reason) {
        TemplateWriteFailure.offline => EntryFormFailure.offline,
        TemplateWriteFailure.notFound => EntryFormFailure.gone,
      };

  static EntryFormFailure _installmentFailureOf(
    InstallmentWriteFailure reason,
  ) => switch (reason) {
    InstallmentWriteFailure.offline => EntryFormFailure.offline,
    InstallmentWriteFailure.notFound => EntryFormFailure.gone,
  };
}
