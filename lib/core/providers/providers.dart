import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/budget/month_summary.dart';
import '../../domain/budget/statistics.dart';
import '../../domain/budget/stats_period.dart';
import '../../domain/model/activity.dart';
import '../../domain/model/app_notification.dart';
import '../../domain/model/auth_user.dart';
import '../../domain/model/category.dart';
import '../../domain/model/expense_template.dart';
import '../../domain/model/installment.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/ledger_period.dart';
import '../../domain/model/member.dart';
import '../../domain/model/month_ledger.dart';
import '../../domain/model/payment_method.dart';
import '../../domain/model/year_month.dart';
import '../../domain/repository/entries_repository.dart';
import 'clock.dart';
import 'usecases.dart';

// 저장소 공급자(repositories.dart)는 내보내지 않는다. 화면과 Notifier는 UseCase 홀더(usecases.dart)로만 저장소에 닿는다.
export 'clock.dart';

/// 로그인한 사용자. 로그아웃 상태면 null.
final authUserProvider = StreamProvider<AuthUser?>(
  (ref) => ref.watch(authUseCasesProvider).watchAuthUser(),
);

/// 탈퇴하는 중인지. 계정 화면의 Notifier가 켜고 끈다.
///
/// 탈퇴는 가계부에서 모두 나간 뒤 계정을 지워서, 그사이 가계부가 없어졌다고 가계부 시작 화면으로 옮기면 화면이 잠깐 튄다.
/// 화면 이동 규칙(router.dart)은 이 동안 가계부가 없어진 것으로는 화면을 옮기지 않고, 계정이 지워지면(로그아웃) 로그인 화면으로 간다.
/// 로그인한 사람이 바뀌면 꺼진다. 탈퇴한 뒤 계정 화면이 먼저 사라져 끄지 못해도 켜진 채 남지 않는다.
final deletingAccountProvider = NotifierProvider<DeletingAccountNotifier, bool>(
  DeletingAccountNotifier.new,
);

/// 탈퇴 중 표시를 켜고 끈다.
class DeletingAccountNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(authUserProvider.select((user) => user.value?.uid));
    return false;
  }

  /// 탈퇴 중 표시를 켠다. 그동안 화면 이동 규칙은 가계부가 없어진 것으로 화면을 옮기지 않는다.
  void start() => state = true;

  /// 탈퇴 중 표시를 끈다. 미뤄 둔 화면 이동이 있으면 그때 한다.
  void end() => state = false;
}

/// 닉네임 화면을 거칠지 정하는 이번 로그인의 기록([nicknameSessionProvider]).
@immutable
class NicknameSession {
  const NicknameSession({this.nickname, this.hadLedger = false});

  /// 이번 로그인에서 닉네임 화면에서 정한 이름(앞뒤 공백을 뺀 것). 정하지 않았으면 null.
  ///
  /// 표시 이름 변경이 로그인 사용자 흐름으로 늦게 와도, 초대 코드로 들어갈 때 이 이름을 먼저 쓴다(`LedgerStartNotifier.join`).
  final String? nickname;

  /// 이번 로그인에서 가계부 목록이 한 번이라도 비어 있지 않았는지. 그 뒤 가계부에서 모두 나가도 닉네임 화면을 다시 거치지 않는다.
  final bool hadLedger;

  @override
  bool operator ==(Object other) =>
      other is NicknameSession &&
      other.nickname == nickname &&
      other.hadLedger == hadLedger;

  @override
  int get hashCode => Object.hash(nickname, hadLedger);
}

/// 닉네임 화면을 거칠지 정하는 이번 로그인의 기록. 닉네임 화면의 Notifier가 저장에 성공하면 정한 이름을 적는다.
///
/// 가계부 없이 들어온 사람만 가계부 시작 전에 닉네임 화면을 거친다(router.dart의 `AppGate.needsNickname`).
/// 가계부를 가졌던 사람이 나가거나 탈퇴하지 못해 가계부가 없어지면 닉네임 화면 없이 가계부 시작으로 간다.
/// 기기에 저장하지 않아서, 가계부가 없는 채로 앱을 다시 켜면 닉네임 화면이 다시 나온다(전에 정한 이름이 미리 채워진다).
/// 로그인한 사람이 바뀌면 처음으로 돌아간다([DeletingAccountNotifier]와 같다).
final nicknameSessionProvider =
    NotifierProvider<NicknameSessionNotifier, NicknameSession>(
      NicknameSessionNotifier.new,
    );

/// 이번 로그인에서 정한 닉네임과 가계부를 가졌던 적이 있는지를 적는다.
class NicknameSessionNotifier extends Notifier<NicknameSession> {
  @override
  NicknameSession build() {
    ref.watch(authUserProvider.select((user) => user.value?.uid));
    // 받아 온 목록(AsyncData)만 본다. 다시 읽는 동안 남아 있는 이전 사람의 목록으로 판단하지 않는다.
    bool hasLedger(AsyncValue<List<Ledger>> ledgers) => switch (ledgers) {
      AsyncData(:final value) => value.isNotEmpty,
      AsyncLoading() || AsyncError() => false,
    };
    ref.listen(myLedgersProvider, (_, next) {
      if (!state.hadLedger && hasLedger(next)) {
        state = NicknameSession(nickname: state.nickname, hadLedger: true);
      }
    });
    return NicknameSession(hadLedger: hasLedger(ref.read(myLedgersProvider)));
  }

  /// 닉네임을 [name]으로 정했다. 화면 이동 규칙이 가계부 시작(초대 코드를 들고 있으면 입장 화면)으로 옮긴다.
  void chosen(String name) => state = NicknameSession(
    nickname: name.trim(),
    hadLedger: state.hadLedger,
  );
}

/// 내가 속한 가계부 목록. 로그아웃 상태면 빈 목록.
///
/// 로그인한 사람(uid)이 바뀔 때만 다시 구독한다. 같은 계정의 표시 이름이 바뀐 것으로 다시 읽으면
/// 그동안 불러오는 중이 되어 만들기·입장 화면에 쓰던 입력이 사라진다.
final myLedgersProvider = StreamProvider<List<Ledger>>((ref) {
  final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
  if (uid == null) return Stream.value(const []);
  return ref.watch(ledgerUseCasesProvider).watchMyLedgers(uid);
});

/// 지금 보고 있는 가계부. 고르는 규칙은 `SelectCurrentLedgerUseCase`(먼저 만든 것)다.
final currentLedgerProvider = Provider<Ledger?>((ref) {
  final ledgers = ref.watch(myLedgersProvider).value;
  if (ledgers == null) return null;
  return ref.watch(ledgerUseCasesProvider).selectCurrentLedger(ledgers);
});

/// 지금 가계부에서 내 역할. 로그아웃했거나 가계부가 없으면 null.
///
/// 화면에서 쓰기 버튼을 감출 때 쓴다. 실제로 막는 것은 보안 규칙이다.
final myRoleProvider = Provider<MemberRole?>((ref) {
  final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
  final ledger = ref.watch(currentLedgerProvider);
  return uid == null ? null : ledger?.roleOf(uid);
});

/// 지금 가계부에서 내 이름표 자리. 로그아웃했거나 가계부가 없거나 구성원이 아니면 null.
///
/// 두 사람을 나란히 보여 줄 때 내 자리를 앞에 두는 데 쓴다(`slotsMineFirst`).
final mySlotProvider = Provider<MemberSlot?>((ref) {
  final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
  final ledger = ref.watch(currentLedgerProvider);
  return uid == null ? null : ledger?.slotOf(uid);
});

/// 지금 가계부의 이름표 두 장. 가계부가 없으면 빈 목록.
final membersProvider = StreamProvider<List<Member>>((ref) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(settingsUseCasesProvider).watchMembers(ledgerId);
});

/// 지금 가계부를 함께 쓰는 상대의 닉네임. 혼자 쓰거나(아직 안 들어왔거나 나감) 이름표를 아직 받지 못했으면 null.
///
/// 나간 사람의 이름표도 가계부에 남아 있어서, 두 명이 다 찼을 때만 이름을 돌려준다.
final partnerNameProvider = Provider<String?>((ref) {
  final isFull = ref.watch(
    currentLedgerProvider.select((ledger) => ledger?.isFull ?? false),
  );
  final slot = ref.watch(mySlotProvider)?.other;
  final members = ref.watch(membersProvider).value ?? const [];
  if (!isFull) return null;
  return members.where((member) => member.slot == slot).firstOrNull?.name;
});

/// 지금 가계부의 지출 분류. 가계부가 없으면 빈 목록.
final categoriesProvider = StreamProvider<List<Category>>((ref) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(settingsUseCasesProvider).watchCategories(ledgerId);
});

/// 지금 가계부의 결제수단. 가계부가 없으면 빈 목록.
final paymentMethodsProvider = StreamProvider<List<PaymentMethod>>((ref) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(settingsUseCasesProvider).watchPaymentMethods(ledgerId);
});

/// 지금 가계부의 반복 설정(고정 지출·고정 수입). 가계부가 없으면 빈 목록.
///
/// 항목 입력 화면, 휴지통, 설정의 분류·결제수단 시트와 새 달을 채우는 홈 틀이 같이 읽어서 구독은 한 벌뿐이다.
final templatesProvider = StreamProvider<List<ExpenseTemplate>>((ref) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(templateUseCasesProvider).watchTemplates(ledgerId);
});

/// 지금 가계부의 신용카드 할부. 가계부가 없으면 빈 목록.
///
/// 항목 입력 화면과 새 달을 채우는 홈 틀이 같이 읽어서 구독은 한 벌뿐이다.
final installmentsProvider = StreamProvider<List<Installment>>((ref) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(installmentUseCasesProvider).watchInstallments(ledgerId);
});

/// 가계부가 있는 달(달 고르기에서 추가했거나 항목이 들어간 적 있는 달, [Ledger.months]). 오래된 것부터 정렬돼 있다.
///
/// 홈·내역 탭(과 휴지통)은 이 달들만 오가고, 달 고르기 시트가 이 목록을 보여준다. 이번 달이라도 추가하지 않았으면 없다.
/// 목록을 아직 모으지 않은 가계부(months가 null)거나 가계부가 없으면 null이고, 그때는 달을 가리지 않는다.
/// 달력은 이 목록과 상관없이 모든 달을 보여준다.
final ledgerMonthsProvider = Provider<List<YearMonth>?>((ref) {
  final months = ref.watch(currentLedgerProvider.select((l) => l?.months));
  if (months == null) return null;
  return [...months]..sort();
});

/// 홈·내역 탭이 같이 보는 달. 탭을 옮겨도 유지된다.
///
/// 처음에는 가계부가 있는 달 가운데 이번 달에 가장 가까운 달이다(이번 달이 있으면 이번 달, [nearestMonth]).
/// 달 목록이 바뀌어 보던 달이 목록에서 빠지면(다른 가계부로 옮김 등) 다시 가장 가까운 달로 옮긴다.
/// 사용자가 달을 직접 옮기기 전에는 이번 달([thisLedgerMonthProvider])이 바뀌면 새 이번 달(에 가장 가까운 달)로 따라간다.
/// 월급날 기준 가계부에서 공휴일을 늦게 받아 이번 달이 바뀌거나, 앱을 켜 둔 채 날짜가 바뀐 경우다.
final selectedMonthProvider =
    NotifierProvider<SelectedMonthNotifier, YearMonth>(
      SelectedMonthNotifier.new,
    );

/// 보고 있는 달을 바꾼다.
class SelectedMonthNotifier extends Notifier<YearMonth> {
  // 사용자가 달을 직접 옮겼는지([next]·[previous]·[select]). 옮긴 뒤에는 이번 달이 바뀌어도 따라가지 않는다.
  var _moved = false;

  @override
  YearMonth build() {
    _moved = false;
    ref.listen(ledgerMonthsProvider, (_, months) {
      if (months == null || months.isEmpty || months.contains(state)) return;
      state = nearestMonth(months, state) ?? state;
    });
    ref.listen(thisLedgerMonthProvider, (previous, thisMonth) {
      if (_moved || previous == thisMonth) return;
      state = _nearestTo(thisMonth);
    });
    return _nearestTo(ref.read(thisLedgerMonthProvider));
  }

  // 가계부가 있는 달 가운데 [thisMonth]에 가장 가까운 달. 달 목록이 없으면 [thisMonth]다.
  YearMonth _nearestTo(YearMonth thisMonth) =>
      nearestMonth(ref.read(ledgerMonthsProvider) ?? const [], thisMonth) ??
      thisMonth;

  /// 다음 달로 간다.
  void next() {
    _moved = true;
    state = state.next;
  }

  /// 이전 달로 간다.
  void previous() {
    _moved = true;
    state = state.previous;
  }

  /// [month]로 바로 간다(달력의 '오늘', 달 고르기).
  void select(YearMonth month) {
    _moved = true;
    state = month;
  }
}

/// 내역 탭의 세 칸. 수입 칸은 고정 수입과 추가 수입을, 지출 칸은 고정 지출과 추가 지출을 구역으로 나눠 함께 보여준다.
enum EntryTab {
  income([EntryKind.fixedIncome, EntryKind.income]),
  expense([EntryKind.planned, EntryKind.extra]),
  cardBill([EntryKind.cardBill]);

  const EntryTab(this.kinds);

  /// 이 칸에 보이는 종류. 보이는 순서다.
  final List<EntryKind> kinds;

  /// [kind]가 보이는 칸.
  static EntryTab of(EntryKind kind) =>
      values.firstWhere((tab) => tab.kinds.contains(kind));

  /// + 버튼이 이 칸에서 여는 종류. 칸의 첫 번째 종류(고정 수입·고정 지출)다(입력 화면의 종류 칸에서 바꾼다).
  EntryKind get addKind => kinds.first;
}

/// 내역 탭에서 보고 있는 칸. 처음에는 지출이다.
///
/// + 버튼이 내역 탭에서 눌리면 이 칸의 [EntryTab.addKind]로 입력 화면을 연다. 탭을 옮겨도 유지된다.
final selectedEntryTabProvider =
    NotifierProvider<SelectedEntryTabNotifier, EntryTab>(
      SelectedEntryTabNotifier.new,
    );

/// 내역 탭에서 보는 칸을 바꾼다.
class SelectedEntryTabNotifier extends Notifier<EntryTab> {
  @override
  EntryTab build() => EntryTab.expense;

  void select(EntryTab tab) => state = tab;
}

/// 서버가 받지 않은 새 항목. 오프라인 추가는 기다리지 않아서 거부는 나중에 여기로 온다. 홈 틀이 듣고 알린다.
final rejectedEntriesProvider = StreamProvider<RejectedEntry>(
  (ref) => ref.watch(entryUseCasesProvider).watchRejectedEntries(),
);

/// 지금 가계부의 [YearMonth] 달 항목(휴지통 제외). 가계부가 없으면 빈 달이다.
///
/// 아무도 읽지 않으면 구독을 끊는다. 같은 달은 여러 화면이 읽어도 구독이 한 벌이라,
/// 달력이 앞뒤 달을 미리 읽어 두면 달을 옮길 때 [monthLedgerProvider]가 기다리지 않고 바로 그 값을 쓴다.
final monthLedgerOfProvider = StreamProvider.autoDispose
    .family<MonthLedger, YearMonth>((ref, month) {
      final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
      if (ledgerId == null) return Stream.value(const MonthLedger());
      return ref.watch(entryUseCasesProvider).watchMonth(ledgerId, month);
    });

/// 보고 있는 달의 항목(휴지통 제외). 가계부가 없으면 빈 달이다.
///
/// 홈·내역 탭이 이 공급자 하나를 같이 읽어서 그달 구독은 한 벌뿐이다. 달을 옮기면 이전 달 구독을 끊는다
/// (달력이 그 달을 아직 읽고 있으면 남는다). 새 달을 아직 받지 못했으면 이전 달 값 대신 불러오는 중이다.
final monthLedgerProvider = Provider<AsyncValue<MonthLedger>>(
  (ref) => ref.watch(monthLedgerOfProvider(ref.watch(selectedMonthProvider))),
);

/// 보고 있는 달의 요약. 항목·분류·결제수단으로 계산한다(`CalculateMonthSummaryUseCase`).
///
/// 셋 중 하나라도 실패하면 실패, 아직 받지 못했으면 불러오는 중이다. 달을 옮긴 직후에도 불러오는 중이라
/// 새 달의 항목이 오기 전에 이전 달 숫자를 보여주지 않는다.
final monthSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final ledger = ref.watch(monthLedgerProvider);
  final categories = ref.watch(categoriesProvider);
  final paymentMethods = ref.watch(paymentMethodsProvider);
  for (final AsyncValue<Object> value in [ledger, categories, paymentMethods]) {
    if (value case AsyncError(:final error, :final stackTrace)) {
      return AsyncError(error, stackTrace);
    }
  }
  if ((ledger, categories, paymentMethods) case (
    AsyncData(value: final ledger),
    AsyncData(value: final categories),
    AsyncData(value: final paymentMethods),
  )) {
    return AsyncData(
      ref
          .watch(summaryUseCasesProvider)
          .calculateMonthSummary(
            ledger,
            categories: categories,
            paymentMethods: paymentMethods,
          ),
    );
  }
  return const AsyncLoading();
});

/// 통계 탭의 기간. 앱을 켜면 이번 달로 끝나는 최근 6개월이고, 통계 탭의 기간 단추로 바꾼다.
/// 다른 탭의 보고 있는 달([selectedMonthProvider])과 따로 움직인다.
final statsPeriodProvider = NotifierProvider<StatsPeriodNotifier, StatsPeriod>(
  StatsPeriodNotifier.new,
);

/// 통계 기간을 바꾼다. 직접 고르기 전에는 이번 달([thisLedgerMonthProvider])이 바뀌면 새 이번 달로 끝나는 기간으로 따라간다
/// (가계부 시작일을 바꾸거나 공휴일을 늦게 받은 경우).
class StatsPeriodNotifier extends Notifier<StatsPeriod> {
  // 사용자가 기간을 직접 골랐는지. 고른 뒤에는 이번 달이 바뀌어도 따라가지 않는다.
  var _chosen = false;

  @override
  StatsPeriod build() {
    _chosen = false;
    ref.listen(thisLedgerMonthProvider, (previous, thisMonth) {
      if (_chosen || previous == thisMonth) return;
      state = StatsPeriod.recent(StatsRange.month6, thisMonth);
    });
    return StatsPeriod.recent(
      StatsRange.month6,
      ref.read(thisLedgerMonthProvider),
    );
  }

  /// [period]로 바꾼다(조회 기간 시트의 '확인').
  void select(StatsPeriod period) {
    _chosen = true;
    state = period;
  }
}

/// 통계 탭의 값. 통계 기간 안에 가계부가 있는 달의 항목으로 계산한다(`CalculateStatisticsUseCase`).
///
/// 달마다 [monthLedgerOfProvider] 구독을 같이 써서, 처음에는 그 달들의 항목을 다 읽고 그 뒤로는 바뀐 것만 받는다.
/// 기간은 최대 12개월이라 읽는 달도 그만큼이다. 통계 탭을 열어야 읽기 시작한다.
/// 달 목록을 모으지 않은 옛 가계부는 어느 달에 가계부가 있는지 몰라 기간의 모든 달을 읽는다.
/// 하나라도 실패하면 실패, 아직 받지 못했으면 불러오는 중이다.
final statisticsProvider = Provider<AsyncValue<Statistics>>((ref) {
  final period = ref.watch(statsPeriodProvider);
  final months = ref.watch(ledgerMonthsProvider);
  final ledgers = {
    for (final key in months?.where(period.contains) ?? period.months)
      key: ref.watch(monthLedgerOfProvider(key)),
  };
  final categories = ref.watch(categoriesProvider);
  final paymentMethods = ref.watch(paymentMethodsProvider);
  for (final AsyncValue<Object> value in [
    ...ledgers.values,
    categories,
    paymentMethods,
  ]) {
    if (value case AsyncError(:final error, :final stackTrace)) {
      return AsyncError(error, stackTrace);
    }
  }
  final loaded = {
    for (final MapEntry(:key, :value) in ledgers.entries)
      if (value case AsyncData(:final value)) key: value,
  };
  if ((categories, paymentMethods) case (
    AsyncData(value: final categories),
    AsyncData(value: final paymentMethods),
  ) when loaded.length == ledgers.length) {
    return AsyncData(
      ref
          .watch(summaryUseCasesProvider)
          .calculateStatistics(
            loaded,
            period: period,
            categories: categories,
            paymentMethods: paymentMethods,
          ),
    );
  }
  return const AsyncLoading();
});

/// [int]년 공휴일. 달력이 그해를 보는 동안만 구독한다(문서 하나). 로그인하지 않았으면(규칙이 막는다) 빈 해다.
final holidaysOfYearProvider = StreamProvider.autoDispose.family<Holidays, int>(
  (ref, year) {
    final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
    if (uid == null) return Stream.value(const Holidays());
    return ref.watch(holidayUseCasesProvider).watchHolidays(year);
  },
);

/// 지금 가계부의 한 달의 시작일([Ledger.monthStartDay]). 가계부가 없으면 달력대로(1)다.
final monthStartDayProvider = Provider<int>(
  (ref) =>
      ref.watch(currentLedgerProvider.select((l) => l?.monthStartDay)) ??
      ledgerCalendarStartDay,
);

// [years]의 공휴일을 합친다. 달력대로면 가계부 달을 정하는 데 공휴일이 필요 없어 읽지 않는다.
// 아직 받지 못한 해는 비어 있어서 그동안은 토요일·일요일만 쉬는 날이다.
Holidays _periodHolidays(Ref ref, int startDay, Iterable<int> years) {
  if (isCalendarStartDay(startDay)) return const Holidays();
  return Holidays.merge([
    for (final year in years)
      ref.watch(holidaysOfYearProvider(year)).value ?? const Holidays(),
  ]);
}

/// 오늘이 든 가계부 달을 정하는 데 쓰는 공휴일([ledgerMonthYears]의 해). 달력대로면 빈 해다.
///
/// 이번 달을 스스로 정하는 UseCase(그달 채우기, 지운 항목 정리 등)에 넘긴다.
final todayHolidaysProvider = Provider.autoDispose<Holidays>((ref) {
  final startDay = ref.watch(monthStartDayProvider);
  final today = ref.watch(clockProvider)();
  return _periodHolidays(ref, startDay, ledgerMonthYears(today));
});

/// [todayHolidaysProvider]의 해를 모두 받았는지. 달력대로면 공휴일이 필요 없어 늘 true다.
///
/// 받기 전에는 이번 달([thisLedgerMonthProvider])이 토요일·일요일만 보고 정한 값이라 하루 어긋날 수 있다.
/// 그 값으로 항목을 쓰는 일(그달 채우기, 할부 회차, 달 목록 모으기)은 받은 뒤에 한다.
/// 읽기에 실패한 해는 받은 것으로 본다(그해는 토요일·일요일만 쉬는 날이다). 막아 두면 그 일을 영영 못 한다.
final todayHolidaysReadyProvider = Provider.autoDispose<bool>((ref) {
  final startDay = ref.watch(monthStartDayProvider);
  if (isCalendarStartDay(startDay)) return true;
  final today = ref.watch(clockProvider)();
  var ready = true;
  for (final year in ledgerMonthYears(today)) {
    final holidays = ref.watch(holidaysOfYearProvider(year));
    if (!holidays.hasValue && !holidays.hasError) ready = false;
  }
  return ready;
});

/// 오늘이 든 가계부 달([ledgerMonthOf], 2026-12-15). 달력대로면 오늘의 달이고,
/// 월급날 기준(25일)이면 11/25부터 12월 가계부다. 화면의 '이번 달'은 모두 이 값이다.
final thisLedgerMonthProvider = Provider.autoDispose<YearMonth>((ref) {
  final today = ref.watch(clockProvider)();
  return ledgerMonthOf(
    today,
    ref.watch(monthStartDayProvider),
    holidays: ref.watch(todayHolidaysProvider),
  );
});

/// 지금 가계부에서 [YearMonth] 달 가계부의 기간([ledgerPeriodOf]). 달력대로면 그달 1일~말일이다.
///
/// 월급날 기준이면 기간 첫날을 정하는 데 필요한 해([ledgerPeriodYears])의 공휴일을 읽는다.
final ledgerPeriodProvider = Provider.autoDispose
    .family<LedgerPeriod, YearMonth>((ref, month) {
      final startDay = ref.watch(monthStartDayProvider);
      return ledgerPeriodOf(
        month,
        startDay,
        holidays: _periodHolidays(
          ref,
          startDay,
          ledgerPeriodYears([month], startDay),
        ),
      );
    });

/// 지금 가계부의 최근 변경 기록([activityPageSize]건, 새것부터). 가계부가 없으면 빈 목록.
///
/// 홈의 최근 변경 요약이나 변경 기록 화면을 볼 때만 구독한다(autoDispose). 더 오래된 기록은 화면이 따로 읽는다.
final recentActivityProvider = StreamProvider.autoDispose<List<Activity>>((
  ref,
) {
  final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
  if (ledgerId == null) return Stream.value(const []);
  return ref.watch(activityUseCasesProvider).watchRecentActivity(ledgerId);
});

/// 지금 가계부에서 내가 받은 최근 알림(새것부터). 로그아웃했거나 가계부가 없으면 빈 목록.
///
/// 알림 화면이 열려 있을 때만 구독한다(autoDispose).
final recentNotificationsProvider =
    StreamProvider.autoDispose<List<AppNotification>>((ref) {
      final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
      final ledgerId = ref.watch(currentLedgerProvider.select((l) => l?.id));
      if (uid == null || ledgerId == null) return Stream.value(const []);
      return ref
          .watch(notificationUseCasesProvider)
          .watchRecentNotifications(uid: uid, ledgerId: ledgerId);
    });

/// 만들기를 마친 사람이 홈에서 한 번 보는 초대 제안. 로그인 계정이 바뀌면 지운다.
final inviteSuggestionProvider = NotifierProvider<InviteSuggestion, String?>(
  InviteSuggestion.new,
);

class InviteSuggestion extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authUserProvider.select((user) => user.value?.uid));
    return null;
  }

  /// 새로 만든 가계부에서만 보여 준다.
  void suggest(String ledgerId) => state = ledgerId;

  /// 초대를 시작하거나 미루면 다시 제안하지 않는다.
  void dismiss() => state = null;
}
