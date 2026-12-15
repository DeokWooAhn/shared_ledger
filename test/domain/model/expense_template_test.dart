import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/entry_edit.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

ExpenseTemplate template({
  String id = 't1',
  int dueDay = 25,
  int? amount,
  DueDayOffShift dayOff = DueDayOffShift.before,
}) => ExpenseTemplate(
  id: id,
  title: '관리비',
  amount: amount,
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
  memberId: 'partner',
  dueDay: dueDay,
  dayOff: dayOff,
);

// 공휴일을 받지 못한 해. 일요일만 빨간 날이고, 토요일·일요일만 쉬는 날이다.
const noHolidays = Holidays();

void main() {
  group('그달 예정일', () {
    // 빨간 날이 아닌 날로 본다. 2026-11-25는 수요일, 2026-04-01은 수요일이다.
    test('예정일이 그달에 있으면 그날이다', () {
      expect(
        template(
          dueDay: 25,
        ).dueOn(const YearMonth(2026, 11), holidays: noHolidays),
        DateTime(2026, 11, 25),
      );
      expect(
        template(
          dueDay: 1,
        ).dueOn(const YearMonth(2026, 4), holidays: noHolidays),
        DateTime(2026, 4, 1),
      );
    });

    test('말일(31)은 달마다 그달 마지막 날이다', () {
      // 2026-10-31은 토요일이라 쉬는 날 처리를 '그대로'로 두고 말일 규칙만 본다(토요일도 쉬는 날, 2026-12-15).
      final lastDay = template(dueDay: lastDueDay, dayOff: DueDayOffShift.none);
      DateTime dueOn(YearMonth month) =>
          lastDay.dueOn(month, holidays: noHolidays);

      expect(lastDay.dueOnLastDay, isTrue);
      expect(dueOn(const YearMonth(2026, 10)), DateTime(2026, 10, 31));
      expect(dueOn(const YearMonth(2026, 11)), DateTime(2026, 11, 30));
      expect(dueOn(const YearMonth(2026, 2)), DateTime(2026, 2, 28));
      expect(dueOn(const YearMonth(2028, 2)), DateTime(2028, 2, 29));
    });

    test('그달에 없는 날(2월 30일)은 그달 말일로 당긴다', () {
      // 2026-02-28은 토요일이라 쉬는 날 처리를 '그대로'로 두고 말일 규칙만 본다(토요일도 쉬는 날, 2026-12-15).
      expect(
        template(
          dueDay: 30,
          dayOff: DueDayOffShift.none,
        ).dueOn(const YearMonth(2026, 2), holidays: noHolidays),
        DateTime(2026, 2, 28),
      );
      expect(
        template(
          dueDay: 30,
          dayOff: DueDayOffShift.none,
        ).dueOn(const YearMonth(2026, 4), holidays: noHolidays),
        DateTime(2026, 4, 30),
      );
    });
  });

  group('빨간 날 앞당기기', () {
    test('일요일이면 토요일도 건너 금요일로 당긴다', () {
      // 2026-10-25는 일요일이다. 토요일도 쉬는 날이라(2026-12-15) 10-23(금)이다.
      expect(
        dueDateIn(const YearMonth(2026, 10), 25, holidays: noHolidays),
        DateTime(2026, 10, 23),
      );
    });

    test('공휴일이면 그 전 날로 당긴다', () {
      // 2026-12-25는 금요일이다.
      const christmas = Holidays({'2026-12-25': '성탄절'});

      expect(
        dueDateIn(const YearMonth(2026, 12), 25, holidays: christmas),
        DateTime(2026, 12, 24),
      );
    });

    test('공휴일과 일요일이 이어지면 빨갛지 않은 날까지 여러 날 당긴다', () {
      // 10-05(월) 대체공휴일 → 10-04(일) → 10-03(토) 개천절 → 10-02(금).
      const holidays = Holidays({'2026-10-03': '개천절', '2026-10-05': '대체공휴일'});

      expect(
        dueDateIn(const YearMonth(2026, 10), 5, holidays: holidays),
        DateTime(2026, 10, 2),
      );
    });

    test('말일 규칙을 먼저 적용하고 그날이 쉬는 날이면 당긴다', () {
      // 2028년 4월의 말일 30일은 일요일이다. 29일(토)도 쉬는 날이라 28일(금)이다.
      expect(
        dueDateIn(const YearMonth(2028, 4), lastDueDay, holidays: noHolidays),
        DateTime(2028, 4, 28),
      );
      // 2027-02-28은 일요일이라 2월 30일·말일 모두 27일(토)을 건너 26일(금)이다.
      expect(
        dueDateIn(const YearMonth(2027, 2), 30, holidays: noHolidays),
        DateTime(2027, 2, 26),
      );
    });

    test('1일이 쉬는 날이어도 지난달로 넘어가지 않고 1일에 둔다', () {
      // 2026-02-01은 일요일이다. 예정일은 그 달 기간 안이라(2026-12-15) 1일에서 멈춘다.
      expect(
        dueDateIn(const YearMonth(2026, 2), 1, holidays: noHolidays),
        DateTime(2026, 2, 1),
      );
    });

    test('1월 1일이 공휴일이어도 지난해로 넘어가지 않고 1월 1일에 둔다', () {
      final holidays = Holidays.merge([
        const Holidays({'2025-12-31': '임시공휴일'}),
        const Holidays({'2026-01-01': '신정'}),
      ]);

      // 2026-01-01(목) 신정이어도 기간 첫날이라 그대로다(2026-12-15 전에는 2025-12-30으로 넘어갔다).
      expect(
        dueDateIn(const YearMonth(2026, 1), 1, holidays: holidays),
        DateTime(2026, 1, 1),
      );
      expect(
        dueDateIn(
          const YearMonth(2026, 1),
          1,
          holidays: const Holidays({'2026-01-01': '신정'}),
        ),
        DateTime(2026, 1, 1),
      );
    });

    test('토요일도 쉬는 날이라 앞당긴다', () {
      // 2026-10-31은 토요일이다. 2026-12-15부터 토요일도 쉬는 날이라 10-30(금)이다.
      expect(
        dueDateIn(const YearMonth(2026, 10), lastDueDay, holidays: noHolidays),
        DateTime(2026, 10, 30),
      );
    });

    test('공휴일을 받지 못한 해는 일요일만 피한다', () {
      // 2026-12-25(금)는 공휴일 표가 비어 있으면 그대로다.
      expect(
        dueDateIn(const YearMonth(2026, 12), 25, holidays: noHolidays),
        DateTime(2026, 12, 25),
      );
    });

    test('반복 설정의 그달 예정일과 그달 항목도 같은 규칙이다', () {
      const christmas = Holidays({'2026-12-25': '성탄절'});

      expect(
        template(
          dueDay: 25,
        ).dueOn(const YearMonth(2026, 12), holidays: christmas),
        DateTime(2026, 12, 24),
      );
      expect(
        template(
          dueDay: 25,
        ).draftFor(const YearMonth(2026, 12), holidays: christmas).dueOn,
        DateTime(2026, 12, 24),
      );
    });
  });

  test('예정일에 필요한 공휴일의 해는 그 달들의 해이고, 1월이 있으면 전해도 본다', () {
    expect(dueDateYears(const [YearMonth(2026, 10)]), [2026]);
    expect(
      dueDateYears(const [
        YearMonth(2026, 12),
        YearMonth(2027, 1),
        YearMonth(2027, 2),
      ]),
      [2026, 2027],
    );
    expect(dueDateYears(const [YearMonth(2027, 1)]), [2026, 2027]);
    expect(dueDateYears(const []), isEmpty);
  });

  test('그달에 만들 고정 지출은 반복 설정 값에 예정일을 붙이고 지급 전이다', () {
    final draft = template(
      amount: 200000,
    ).draftFor(const YearMonth(2026, 11), holidays: noHolidays);

    expect(
      draft,
      EntryDraft(
        kind: EntryKind.planned,
        memberId: 'partner',
        amount: 200000,
        title: '관리비',
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueOn: DateTime(2026, 11, 25),
      ),
    );
    expect(draft.date, isNull);
  });

  test('자동으로 채우는 달은 이번 달과 다음 달뿐이다', () {
    const thisMonth = YearMonth(2026, 12);

    expect(fillsFromTemplates(thisMonth, thisMonth: thisMonth), isTrue);
    expect(
      fillsFromTemplates(const YearMonth(2027, 1), thisMonth: thisMonth),
      isTrue,
    );
    expect(
      fillsFromTemplates(const YearMonth(2026, 11), thisMonth: thisMonth),
      isFalse,
    );
    expect(
      fillsFromTemplates(const YearMonth(2027, 2), thisMonth: thisMonth),
      isFalse,
    );
  });

  test('그달에 아직 없는 고정 지출만 고르고, 휴지통에 넣은 것은 다시 만들지 않는다', () {
    final rent = template(id: 'rent');
    final phone = template(id: 'phone');
    final insurance = template(id: 'insurance');
    final ledger = MonthLedger(
      plannedExpenses: const [
        PlannedExpense(
          id: 'rent',
          categoryId: 'c-living',
          memberId: 'partner',
          title: '관리비',
          paymentMethodId: 'p-account',
        ),
      ],
      // 휴지통에 넣은 통신비 문서가 남아 있다.
      plannedIds: const {'phone'},
    );

    expect(templatesMissingIn(ledger, [rent, phone, insurance]), [insurance]);
    expect(templatesMissingIn(const MonthLedger(), const []), isEmpty);
  });

  test('고정 수입 반복 설정은 고정 수입 id만 보고, 같은 id의 고정 지출이 있어도 만든다', () {
    const salary = ExpenseTemplate(
      id: 'salary',
      kind: EntryKind.fixedIncome,
      title: '월급',
      amount: 3000000,
      memberId: 'owner',
      dueDay: 25,
    );
    const bonus = ExpenseTemplate(
      id: 'bonus',
      kind: EntryKind.fixedIncome,
      title: '수당',
      amount: 100000,
      memberId: 'owner',
      dueDay: 10,
    );
    // 휴지통에 넣은 수당 문서가 남아 있고, 월급과 같은 id의 고정 지출 문서가 있다.
    const ledger = MonthLedger(
      plannedIds: {'salary'},
      fixedIncomeIds: {'bonus'},
    );

    expect(templatesMissingIn(ledger, [salary, bonus]), [salary]);
    expect(
      salary.draftFor(const YearMonth(2026, 10), holidays: noHolidays).kind,
      EntryKind.fixedIncome,
    );
  });

  test('반복 설정으로 만든 항목은 고정 지출은 지급, 고정 수입은 받음으로 끝난다', () {
    final paid = DateTime(2026, 10, 25);
    expect(
      fixedEntrySettled(
        PlannedExpense(
          id: 'p',
          categoryId: 'c',
          memberId: 'owner',
          title: '월세',
          paymentMethodId: 'p',
          paidOn: paid,
        ),
      ),
      isTrue,
    );
    expect(
      fixedEntrySettled(
        const FixedIncome(id: 'f', memberId: 'owner', title: '월급', amount: 1),
      ),
      isFalse,
    );
    expect(
      fixedEntrySettled(
        FixedIncome(
          id: 'f',
          memberId: 'owner',
          title: '월급',
          amount: 1,
          receivedOn: paid,
        ),
      ),
      isTrue,
    );
    // 다른 종류는 반복 설정으로 만들지 않는다.
    expect(
      fixedEntrySettled(
        Income(
          id: 'i',
          memberId: 'owner',
          title: '용돈',
          amount: 1,
          receivedOn: paid,
        ),
      ),
      isFalse,
    );
  });

  test('되돌리기·고치기 화면의 값은 고정 지출 값과 같다', () {
    expect(
      TemplateDraft.of(template(amount: 1000)),
      const TemplateDraft(
        memberId: 'partner',
        title: '관리비',
        amount: 1000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueDay: 25,
      ),
    );
  });

  group('고정 지출 입력 검사', () {
    EntryDraft draft({String title = '관리비', int? amount}) => EntryDraft(
      kind: EntryKind.planned,
      memberId: 'owner',
      title: title,
      amount: amount,
      categoryId: 'c',
      paymentMethodId: 'p',
    );

    test('항목 검사에 매달 예정일을 더한다. 금액은 비울 수 있다', () {
      expect(fixedEntryProblemsOf(draft(), dueDay: 1), isEmpty);
      expect(
        fixedEntryProblemsOf(draft(amount: 0), dueDay: lastDueDay),
        isEmpty,
      );
      expect(fixedEntryProblemsOf(draft(title: '가' * 41), dueDay: 1), {
        EntryProblem.titleTooLong,
      });
      expect(fixedEntryProblemsOf(draft(amount: -1), dueDay: 1), {
        EntryProblem.amountNegative,
      });
    });

    test('예정일은 1일부터 말일까지만 받는다', () {
      for (final dueDay in [null, 0, lastDueDay + 1]) {
        expect(fixedEntryProblemsOf(draft(), dueDay: dueDay), {
          EntryProblem.dueDayMissing,
        }, reason: '$dueDay');
      }
    });
  });

  group('고정 지출 항목과 반복 설정', () {
    const entry = EntryDraft(
      kind: EntryKind.planned,
      memberId: 'partner',
      title: ' 관리비 ',
      amount: 212000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      memo: '10월 난방',
    );

    test('반복 설정 값은 항목의 칸을 옮기고 금액은 따로 받는다', () {
      expect(
        templateDraftOf(entry, dueDay: lastDueDay, amount: null),
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비',
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: lastDueDay,
        ),
      );
    });

    test('그달 항목에는 매달 예정일의 그달 날짜를 붙이고, 없는 날은 그달 말일로 맞춘다', () {
      // 2026-11-25는 수요일, 2026-04-30은 목요일이다.
      expect(
        fixedEntryIn(
          entry,
          const YearMonth(2026, 11),
          25,
          holidays: noHolidays,
        ).dueOn,
        DateTime(2026, 11, 25),
      );
      expect(
        fixedEntryIn(
          entry,
          const YearMonth(2026, 4),
          31,
          holidays: noHolidays,
        ).dueOn,
        DateTime(2026, 4, 30),
      );
      expect(
        fixedEntryIn(
          entry,
          const YearMonth(2026, 11),
          25,
          holidays: noHolidays,
        ).memo,
        '10월 난방',
      );
    });

    test('그달 항목의 예정일도 쉬는 날이면 앞당긴다', () {
      // 2026-10-25는 일요일이다. 토요일도 쉬는 날이라 10-23(금)이다.
      expect(
        fixedEntryIn(
          entry,
          const YearMonth(2026, 10),
          25,
          holidays: noHolidays,
        ).dueOn,
        DateTime(2026, 10, 23),
      );
    });

    test('뒤 달은 고른 달보다 뒤의 달만 오래된 것부터 고른다', () {
      const october = YearMonth(2026, 10);
      expect(
        monthsAfter({
          october.next.next,
          october.previous,
          october,
          october.next,
        }, october),
        [october.next, october.next.next],
      );
      expect(monthsAfter(null, october), isEmpty);
    });
  });

  group('고친 뒤의 반복 설정', () {
    // 11월 관리비를 열었을 때의 값. 12월에서 반복 설정 제목을 '관리비(난방)'으로 바꾼 뒤라 11월 제목은 옛 값이다.
    final base = EntryDraft(
      kind: EntryKind.planned,
      memberId: 'owner',
      amount: 200000,
      title: '관리비',
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      dueOn: DateTime(2026, 11, 10),
    );
    const current = TemplateDraft(
      memberId: 'owner',
      title: '관리비(난방)',
      amount: 200000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      dueDay: 10,
    );

    EntryDraft change({
      String? title,
      String? categoryId,
      DateTime? dueOn,
      int? amount,
      String? memo,
    }) => EntryDraft(
      kind: base.kind,
      memberId: base.memberId,
      amount: amount ?? base.amount,
      title: title ?? base.title,
      categoryId: categoryId ?? base.categoryId,
      paymentMethodId: base.paymentMethodId,
      dueOn: dueOn ?? base.dueOn,
      memo: memo ?? base.memo,
    );

    test('지난달 메모만 고치면 그달의 옛 제목으로 반복 설정을 되돌리지 않는다', () {
      final mine = change(memo: '난방 포함');

      expect(
        templateAfterEdit(
          current,
          base: base,
          mine: mine,
          merged: mine,
          dueDay: null,
          amountForLater: false,
        ),
        current,
      );
    });

    test('내가 바꾼 칸만 반복 설정에 얹는다', () {
      final mine = change(categoryId: 'c-home', amount: 230000);

      final next = templateAfterEdit(
        current,
        base: base,
        mine: mine,
        merged: mine,
        dueDay: null,
        amountForLater: false,
      );

      expect(next.categoryId, 'c-home');
      expect(next.title, '관리비(난방)');
      // 금액은 '다음 달부터도'가 아니면 그달만 바뀐다.
      expect(next.amount, 200000);
      expect(
        templateAfterEdit(
          current,
          base: base,
          mine: mine,
          merged: mine,
          dueDay: null,
          amountForLater: true,
        ).amount,
        230000,
      );
    });

    test('예정일 겹침에서 상대 값을 고르면 반복 설정도 상대 값을 지킨다', () {
      // 10일이던 것을 상대가 20일로(반복 설정도 20일), 내가 15일로 바꿨다.
      const theirs = TemplateDraft(
        memberId: 'owner',
        title: '관리비(난방)',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueDay: 20,
      );
      final mine = change(dueOn: DateTime(2026, 11, 15));

      TemplateDraft after(DateTime mergedDueOn) => templateAfterEdit(
        theirs,
        base: base,
        mine: mine,
        merged: change(dueOn: mergedDueOn),
        dueDay: 15,
        amountForLater: false,
      );

      expect(after(DateTime(2026, 11, 20)).dueDay, 20);
      expect(after(DateTime(2026, 11, 15)).dueDay, 15);
    });

    test('겹침에서 상대 값을 고른 칸은 내가 바꿨어도 반복 설정에 얹지 않는다', () {
      final next = templateAfterEdit(
        current,
        base: base,
        mine: change(title: '관리비(전기)'),
        merged: change(title: '관리비(수도)'),
        dueDay: null,
        amountForLater: false,
      );

      expect(next.title, '관리비(난방)');
    });
  });

  group('고정 지출 고치기 합치기', () {
    // 매달 25일인 10월 관리비를 열었을 때의 값. 10월 25일이 일요일이라 그달 예정일은 24일이다.
    final base = EntryDraft(
      kind: EntryKind.planned,
      memberId: 'owner',
      amount: 200000,
      title: '관리비',
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      dueOn: DateTime(2026, 10, 24),
    );
    EntryDraft dueOn(DateTime day, {String? memo}) => EntryDraft(
      kind: base.kind,
      memberId: base.memberId,
      amount: base.amount,
      title: base.title,
      categoryId: base.categoryId,
      paymentMethodId: base.paymentMethodId,
      dueOn: day,
      memo: memo,
    );
    // 나는 매달 24일로 바꿨다. 그달 예정일은 그대로 24일이다.
    final mine = dueOn(DateTime(2026, 10, 24), memo: '난방 포함');
    // 그사이 상대는 매달 26일로 바꿨다.
    final theirs = dueOn(DateTime(2026, 10, 26));

    test('매달 예정일을 새로 골랐으면 그달 예정일이 같아도 상대 변경과 겹친다', () {
      final (:merged, dueDay: _, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: mine,
        theirs: theirs,
        dueDay: 24,
        startDueDay: 25,
        currentDueDay: 26,
      );

      expect(conflict?.fields, {EntryField.dueOn});
      expect(merged.dueOn, DateTime(2026, 10, 24));
      expect(merged.memo, '난방 포함');
    });

    test('매달 예정일을 고르지 않았으면 지금처럼 상대 예정일이 남는다', () {
      final (:merged, :dueDay, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: mine,
        theirs: theirs,
        dueDay: null,
        startDueDay: 25,
        currentDueDay: 26,
      );

      expect(conflict, isNull);
      expect(dueDay, isNull);
      expect(merged.dueOn, DateTime(2026, 10, 26));
    });

    test('고른 쪽의 그달 예정일로 합치고, 반복 설정도 그쪽 매달 예정일이다', () {
      const current = TemplateDraft(
        memberId: 'owner',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueDay: 26,
      );
      for (final (choice, day, dueDay) in [
        (EditConflictChoice.mine, 24, 24),
        (EditConflictChoice.theirs, 26, 26),
      ]) {
        final (
          merged: merged,
          dueDay: nextDueDay,
          :conflict,
        ) = mergeFixedEntryEdit(
          base: base,
          mine: mine,
          theirs: theirs,
          dueDay: 24,
          startDueDay: 25,
          currentDueDay: 26,
          choice: choice,
        );

        expect(conflict, isNull, reason: '$choice');
        expect(merged.dueOn, DateTime(2026, 10, day), reason: '$choice');
        expect(merged.memo, '난방 포함', reason: '$choice');
        expect(
          templateAfterEdit(
            current,
            base: base,
            mine: mine,
            merged: merged,
            dueDay: nextDueDay,
            amountForLater: false,
          ).dueDay,
          dueDay,
          reason: '$choice',
        );
      }
    });

    test('상대가 예정일을 바꾸지 않았으면 겹치지 않고 내 매달 예정일이 반복 설정에 들어간다', () {
      final (:merged, :dueDay, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: mine,
        theirs: base,
        dueDay: 24,
        startDueDay: 25,
        currentDueDay: 25,
      );

      expect(conflict, isNull);
      expect(dueDay, 24);
      expect(merged.dueOn, DateTime(2026, 10, 24));
      expect(
        templateAfterEdit(
          const TemplateDraft(
            memberId: 'owner',
            title: '관리비',
            amount: 200000,
            categoryId: 'c-living',
            paymentMethodId: 'p-account',
            dueDay: 25,
          ),
          base: base,
          mine: mine,
          merged: merged,
          dueDay: 24,
          amountForLater: false,
        ).dueDay,
        24,
      );
    });
  });

  group('서로 다른 매달 예정일이 같은 그달 예정일로 앞당겨지면', () {
    // 매달 27일인 10월 관리비를 열었다(10월 27일은 화요일이라 그대로다). 나는 매달 25일, 상대는 매달 24일로 바꿨다.
    // 10월 25일은 일요일, 24일은 토요일이라 둘 다 그달 예정일은 10월 23일(금)이다(토요일도 쉬는 날, 2026-12-15).
    final base = EntryDraft(
      kind: EntryKind.planned,
      memberId: 'owner',
      amount: 200000,
      title: '관리비',
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      dueOn: DateTime(2026, 10, 27),
    );
    EntryDraft dueOn(DateTime day) => fixedEntryDueOn(base, day);
    final mine = dueOn(DateTime(2026, 10, 23));
    final theirs = dueOn(DateTime(2026, 10, 23));

    test('두 날이 정말 같은 그달 예정일로 앞당겨지는지 먼저 확인한다', () {
      const october = YearMonth(2026, 10);
      expect(dueDateIn(october, 27, holidays: noHolidays), base.dueOn);
      expect(dueDateIn(october, 25, holidays: noHolidays), mine.dueOn);
      expect(dueDateIn(october, 24, holidays: noHolidays), theirs.dueOn);
    });

    test('고르기 전에는 겹치고, 겹침에 두 매달 예정일을 담는다', () {
      final (merged: _, dueDay: _, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: mine,
        theirs: theirs,
        dueDay: 25,
        startDueDay: 27,
        currentDueDay: 24,
      );

      expect(
        conflict,
        isA<FixedEntryEditConflict>()
            .having((c) => c.fields, 'fields', {EntryField.dueOn})
            .having((c) => c.theirsDueDay, 'theirsDueDay', 24)
            .having((c) => c.mineDueDay, 'mineDueDay', 25),
      );
    });

    test('고른 쪽의 매달 예정일을 반복 설정에 넣는다', () {
      for (final (choice, expected) in [
        (EditConflictChoice.mine, 25),
        (EditConflictChoice.theirs, null),
      ]) {
        final (:merged, :dueDay, :conflict) = mergeFixedEntryEdit(
          base: base,
          mine: mine,
          theirs: theirs,
          dueDay: 25,
          startDueDay: 27,
          currentDueDay: 24,
          choice: choice,
        );

        expect(conflict, isNull, reason: '$choice');
        expect(merged.dueOn, DateTime(2026, 10, 23), reason: '$choice');
        expect(dueDay, expected, reason: '$choice');
      }
    });

    test('같은 매달 예정일을 골랐는데 상대 쪽 그달 예정일만 다르게 저장됐어도 겹치지 않고 내 그달 예정일로 둔다', () {
      // 나와 상대 모두 매달 25일로 바꿨다. 상대는 빨간 날을 앞당기기 전 버전이라 10월 25일(일요일)을 그대로 저장했고,
      // 나는 10월 24일로 계산했다. 상대 저장이 화면에는 아직 오지 않아 열 때의 매달 예정일은 27일이다.
      final (:merged, :dueDay, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: dueOn(DateTime(2026, 10, 24)),
        theirs: dueOn(DateTime(2026, 10, 25)),
        dueDay: 25,
        startDueDay: 27,
        currentDueDay: 25,
      );

      expect(conflict, isNull);
      expect(dueDay, 25);
      expect(merged.dueOn, DateTime(2026, 10, 24));
    });

    test('두 사람이 같은 매달 예정일을 골랐으면 겹치지 않는다', () {
      final (:merged, :dueDay, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: theirs,
        theirs: theirs,
        dueDay: 24,
        startDueDay: 27,
        currentDueDay: 24,
      );

      expect(conflict, isNull);
      expect(dueDay, 24);
      expect(merged.dueOn, DateTime(2026, 10, 23));
    });
  });

  group('월급날 기준 예정일과 쉬는 날 처리', () {
    // 2026-12-25(금) 성탄절.
    const christmas = Holidays({'2026-12-25': '기독탄신일'});
    const december = YearMonth(2026, 12);

    test('매달 예정일이 시작일 이상이면 전달 날짜, 시작일보다 작으면 그달 날짜다', () {
      // 월급날 25일인 12월 가계부(11/25~12/24). 11/27(금), 12/10(목).
      expect(
        dueDateIn(december, 27, holidays: noHolidays, startDay: 25),
        DateTime(2026, 11, 27),
      );
      expect(
        dueDateIn(december, 10, holidays: noHolidays, startDay: 25),
        DateTime(2026, 12, 10),
      );
      expect(
        template(
          dueDay: 10,
        ).dueOn(december, holidays: noHolidays, startDay: 25),
        DateTime(2026, 12, 10),
      );
    });

    test('매달 예정일이 시작일과 같으면 기간 첫날이다', () {
      // 11/25(수).
      expect(
        dueDateIn(december, 25, holidays: noHolidays, startDay: 25),
        DateTime(2026, 11, 25),
      );
    });

    test('그달에 없는 날은 그 달 말일이다', () {
      // 매달 31일은 11월에 없어 11/30(월)이다.
      expect(
        dueDateIn(december, 31, holidays: noHolidays, startDay: 25),
        DateTime(2026, 11, 30),
      );
    });

    test('토요일이면 처음 값(그 전 영업일)으로 금요일에 둔다', () {
      // 달력대로 10/24(토).
      expect(
        dueDateIn(const YearMonth(2026, 10), 24, holidays: noHolidays),
        DateTime(2026, 10, 23),
      );
      expect(template(dueDay: 24).dayOff, DueDayOffShift.before);
    });

    test('쉬는 날이면 그 전 영업일·다음 영업일·그대로 가운데 고른 대로 옮긴다', () {
      const october = YearMonth(2026, 10);
      // 10/24(토)·10/25(일).
      expect(
        dueDateIn(
          october,
          24,
          holidays: noHolidays,
          dayOff: DueDayOffShift.before,
        ),
        DateTime(2026, 10, 23),
      );
      expect(
        dueDateIn(
          october,
          24,
          holidays: noHolidays,
          dayOff: DueDayOffShift.after,
        ),
        DateTime(2026, 10, 26),
      );
      expect(
        dueDateIn(
          october,
          24,
          holidays: noHolidays,
          dayOff: DueDayOffShift.none,
        ),
        DateTime(2026, 10, 24),
      );
      expect(
        template(
          dueDay: 24,
          dayOff: DueDayOffShift.after,
        ).dueOn(october, holidays: noHolidays),
        DateTime(2026, 10, 26),
      );
    });

    test('기간 마지막 날 뒤로 넘어가면 마지막 날에, 첫날 앞으로 넘어가면 첫날에 멈춘다', () {
      // 성탄절 때문에 12월 가계부는 11/25~12/23이다. 매달 24일은 기간 밖이라 마지막 날 12/23(수)이다.
      expect(
        dueDateIn(december, 24, holidays: christmas, startDay: 25),
        DateTime(2026, 12, 23),
      );
      // 달력대로 10월의 말일 10/31(토)은 다음 영업일이 기간 밖이라 그대로 둔다.
      expect(
        dueDateIn(
          const YearMonth(2026, 10),
          31,
          holidays: noHolidays,
          dayOff: DueDayOffShift.after,
        ),
        DateTime(2026, 10, 31),
      );
      // 달력대로 11월 1일(일)은 그 전 영업일이 기간 밖이라 그대로 둔다.
      expect(
        dueDateIn(const YearMonth(2026, 11), 1, holidays: noHolidays),
        DateTime(2026, 11, 1),
      );
      // 시작일이 앞당겨진 기간의 첫날(10/23, 금)에서 더 앞당기지 않는다. 11월 가계부의 매달 25일(일) → 10/23.
      expect(
        dueDateIn(
          const YearMonth(2026, 11),
          25,
          holidays: noHolidays,
          startDay: 25,
        ),
        DateTime(2026, 10, 23),
      );
    });

    test('달력대로 1월 1일 공휴일은 지난해로 넘기지 않는다', () {
      const newYear = Holidays({'2027-01-01': '1월 1일'});
      expect(
        dueDateIn(const YearMonth(2027, 1), 1, holidays: newYear),
        DateTime(2027, 1, 1),
      );
    });

    test('달력대로(1)면 예전처럼 그달 안에서 정한다', () {
      expect(
        template(dueDay: 25).dueOn(december, holidays: christmas),
        DateTime(2026, 12, 24),
      );
    });
  });
}
