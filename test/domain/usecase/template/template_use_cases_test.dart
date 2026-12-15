import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/entry_edit.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/templates_repository.dart';
import 'package:shared_ledger/domain/usecase/template/template_use_cases.dart';

import '../../../../testing/fakes.dart';

const september = YearMonth(2026, 9);
const october = YearMonth(2026, 10);
const november = YearMonth(2026, 11);

/// 9·10·11월 가계부가 있는 가계부. 10월을 고치면 11월이 뒤 달이다.
final ledger = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  months: {september, october, november},
);

const rent = ExpenseTemplate(
  id: 'template-rent',
  title: '관리비',
  amount: 200000,
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
  memberId: 'owner',
  dueDay: 25,
);

/// 항목 입력 화면이 넘기는 고정 지출 값.
const phone = EntryDraft(
  kind: EntryKind.planned,
  memberId: 'partner',
  title: '통신비',
  amount: 50000,
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
);

/// [rent]로 [month]에 만든 그달 항목. [paidOn]이 있으면 지급한 것이다.
/// [title]·[dueDay]를 주면 그 뒤에 반복 설정이 바뀐 것처럼 그 값으로 만든다.
PlannedExpense rentIn(
  YearMonth month, {
  DateTime? paidOn,
  int? amount,
  String? title,
  int? dueDay,
}) => PlannedExpense(
  id: rent.id,
  categoryId: rent.categoryId!,
  memberId: rent.memberId,
  title: title ?? rent.title,
  paymentMethodId: rent.paymentMethodId!,
  amount: amount ?? rent.amount,
  dueOn: dueDateIn(month, dueDay ?? rent.dueDay, holidays: const Holidays()),
  paidOn: paidOn,
);

const salary = ExpenseTemplate(
  id: 'template-salary',
  kind: EntryKind.fixedIncome,
  title: '월급',
  amount: 3000000,
  memberId: 'owner',
  dueDay: 25,
);

/// [salary]로 [month]에 만든 그달 고정 수입. [receivedOn]이 있으면 받은 것이다.
FixedIncome salaryIn(YearMonth month, {DateTime? receivedOn, int? amount}) =>
    FixedIncome(
      id: salary.id,
      memberId: salary.memberId,
      title: salary.title,
      amount: amount ?? salary.amount!,
      dueOn: salary.dueOn(month, holidays: const Holidays()),
      receivedOn: receivedOn,
    );

/// 반복 설정과 그달 항목을 잇는 가짜 저장소들.
({FakeTemplatesRepository templates, FakeEntriesRepository entries}) fakes({
  List<ExpenseTemplate> templates = const [rent],
  Map<YearMonth, MonthLedger> months = const {},
}) {
  final entries = FakeEntriesRepository(months);
  return (
    templates: FakeTemplatesRepository(templates)..entries = entries,
    entries: entries,
  );
}

void main() {
  test('그 가계부의 반복 설정을 지켜본다', () async {
    final templates = FakeTemplatesRepository([rent]);

    expect(
      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).watchTemplates('l1').first,
      [rent],
    );
    expect(templates.watched, ['l1']);
  });

  group('고정 지출 더하기', () {
    test('반복 설정과 그달 항목(예정일 포함)을 같은 id로 만들고, 뒤 달에도 지급 전으로 만든다', () async {
      final (:templates, :entries) = fakes(templates: const []);

      final problems =
          await TemplateUseCases(
            templates,
            FakeHolidaysRepository(),
          ).addFixedEntry(
            ledger: ledger,
            month: october,
            entry: phone,
            dueDay: 21,
            uid: 'me',
          );

      expect(problems, isEmpty);
      final template = templates.templates.single;
      expect(TemplateDraft.of(template).dueDay, 21);
      expect(template.amount, 50000);
      expect(
        entries.monthOf(october).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 21),
      );
      expect(entries.monthOf(october).plannedExpenses.single.id, template.id);
      // 9월(앞의 달)은 건드리지 않고 11월(뒤 달)에만 만든다.
      expect(templates.added.single.laterMonths, [november]);
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 20),
      );
      expect(entries.monthOf(september).plannedExpenses, isEmpty);
    });

    test('매달 예정일을 고르지 않았으면 쓰지 않고 문제를 돌려준다', () async {
      final (:templates, entries: _) = fakes(templates: const []);

      final problems =
          await TemplateUseCases(
            templates,
            FakeHolidaysRepository(),
          ).addFixedEntry(
            ledger: ledger,
            month: october,
            entry: phone,
            dueDay: null,
            uid: 'me',
          );

      expect(problems, {EntryProblem.dueDayMissing});
      expect(templates.added, isEmpty);
    });

    test('연결이 없으면 offline으로 실패한다', () async {
      final (:templates, entries: _) = fakes(templates: const []);
      templates.offline = true;

      await expectLater(
        TemplateUseCases(templates, FakeHolidaysRepository()).addFixedEntry(
          ledger: ledger,
          month: october,
          entry: phone,
          dueDay: 21,
          uid: 'me',
        ),
        throwsA(
          isA<TemplateWriteException>().having(
            (e) => e.reason,
            'reason',
            TemplateWriteFailure.offline,
          ),
        ),
      );
    });
  });

  group('고정 지출 고치기', () {
    EntryDraft edited({int amount = 230000}) => EntryDraft(
      kind: EntryKind.planned,
      memberId: 'partner',
      title: '관리비(난방)',
      amount: amount,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
    );

    test('금액은 그달만 바꾸고, 다른 칸과 예정일은 반복 설정과 뒤 달의 지급 전 항목에도 맞춘다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: rent,
        original: rentIn(october),
        entry: edited(),
        dueDay: lastDueDay,
        amountForLater: false,
        uid: 'me',
      );

      final template = templates.templates.single;
      expect(template.amount, 200000);
      expect(template.title, '관리비(난방)');
      expect(template.dueDay, lastDueDay);
      final thisMonth = entries.monthOf(october).plannedExpenses.single;
      expect(thisMonth.amount, 230000);
      expect(thisMonth.dueOn, DateTime(2026, 10, 30));
      final later = entries.monthOf(november).plannedExpenses.single;
      expect(later.amount, 200000);
      expect(later.title, '관리비(난방)');
      expect(later.memberId, 'partner');
      expect(later.dueOn, DateTime(2026, 11, 30));
    });

    test('다음 달부터도 이 금액이면 반복 설정과 뒤 달의 지급 전 항목 금액도 바꾼다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: rent,
        original: rentIn(october),
        entry: edited(),
        dueDay: 25,
        amountForLater: true,
        uid: 'me',
      );

      expect(templates.templates.single.amount, 230000);
      expect(entries.monthOf(november).plannedExpenses.single.amount, 230000);
    });

    test('뒤 달에 이미 지급한 항목은 실제로 나간 돈이라 그대로 둔다', () async {
      final paid = rentIn(november, paidOn: DateTime(2026, 11, 25));
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [paid]),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: rent,
        original: rentIn(october),
        entry: edited(),
        dueDay: 25,
        amountForLater: true,
        uid: 'me',
      );

      expect(entries.monthOf(november).plannedExpenses.single, paid);
    });
  });

  group('고정 지출 고치기와 반복 설정의 다른 변경', () {
    /// 화면을 연 [original]에서 [memo]·[categoryId]만 바꾼 값. 화면은 그달 예정일을 그대로 넘긴다.
    EntryDraft from(LedgerEntry original, {String? memo, String? categoryId}) {
      final draft = EntryDraft.of(original);
      return EntryDraft(
        kind: draft.kind,
        memberId: draft.memberId,
        amount: draft.amount,
        title: draft.title,
        categoryId: categoryId ?? draft.categoryId,
        paymentMethodId: draft.paymentMethodId,
        date: draft.date,
        dueOn: draft.dueOn,
        memo: memo ?? draft.memo,
      );
    }

    // 11월에서 제목을 '관리비(난방)', 예정일을 10일로 바꾼 반복 설정. 10월 항목은 옛 값 그대로다.
    const retitled = ExpenseTemplate(
      id: 'template-rent',
      title: '관리비(난방)',
      amount: 200000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      memberId: 'owner',
      dueDay: 10,
    );

    test('지난달 메모만 고치면 반복 설정과 뒤 달은 그대로고, 그달 예정일도 옮기지 않는다', () async {
      final (:templates, :entries) = fakes(
        templates: const [retitled],
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(
            plannedExpenses: [rentIn(november, title: '관리비(난방)', dueDay: 10)],
          ),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: retitled,
        original: rentIn(october),
        entry: from(rentIn(october), memo: '난방 포함'),
        dueDay: null,
        amountForLater: false,
        uid: 'me',
      );

      expect(templates.templates.single, retitled);
      final thisMonth = entries.monthOf(october).plannedExpenses.single;
      expect(thisMonth.memo, '난방 포함');
      expect(thisMonth.title, '관리비');
      // 저장돼 있던 그달 예정일 그대로다(10월 25일이 일요일이라 반복 설정으로 만들 때 24일이 됐다).
      expect(thisMonth.dueOn, rentIn(october).dueOn);
      final later = entries.monthOf(november).plannedExpenses.single;
      expect(later.title, '관리비(난방)');
      expect(later.dueOn, DateTime(2026, 11, 10));
    });

    test('바꾼 칸만 반복 설정과 뒤 달에 맞추고, 뒤 달의 다른 칸은 덮지 않는다', () async {
      final (:templates, :entries) = fakes(
        templates: const [retitled],
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(
            plannedExpenses: [rentIn(november, title: '관리비(11월)', dueDay: 12)],
          ),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: retitled,
        original: rentIn(october),
        entry: from(rentIn(october), categoryId: 'c-home'),
        dueDay: null,
        amountForLater: false,
        uid: 'me',
      );

      final template = templates.templates.single;
      expect(template.categoryId, 'c-home');
      expect(template.title, '관리비(난방)');
      expect(template.dueDay, 10);
      final later = entries.monthOf(november).plannedExpenses.single;
      expect(later.categoryId, 'c-home');
      expect(later.title, '관리비(11월)');
      expect(later.dueOn, DateTime(2026, 11, 12));
    });

    group('예정일을 상대와 다르게 바꾸면', () {
      // 25일이던 것을 화면을 연 사이 상대가 20일로 바꿨다(반복 설정과 뒤 달도 20일). 나는 15일로 바꾼다.
      const moved = ExpenseTemplate(
        id: 'template-rent',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'owner',
        dueDay: 20,
      );

      Future<
        ({FakeTemplatesRepository templates, FakeEntriesRepository entries})
      >
      saveWith(EditConflictChoice? choice) async {
        final repositories = fakes(
          templates: const [moved],
          months: {
            october: MonthLedger(
              plannedExpenses: [rentIn(october, dueDay: 20)],
            ),
            november: MonthLedger(
              plannedExpenses: [rentIn(november, dueDay: 20)],
            ),
          },
        );
        await TemplateUseCases(
          repositories.templates,
          FakeHolidaysRepository(),
        ).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: rent,
          original: rentIn(october),
          entry: from(rentIn(october)),
          dueDay: 15,
          amountForLater: false,
          uid: 'me',
          choice: choice,
        );
        return repositories;
      }

      test('고르기 전에는 쓰지 않고 겹친 칸을 알린다', () async {
        await expectLater(
          saveWith(null),
          throwsA(
            isA<EntryEditConflict>().having((e) => e.fields, 'fields', {
              EntryField.dueOn,
            }),
          ),
        );
      });

      test('상대 값을 고르면 그달·반복 설정·뒤 달 모두 상대 예정일이다', () async {
        final (:templates, :entries) = await saveWith(
          EditConflictChoice.theirs,
        );

        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 20),
        );
        expect(templates.templates.single.dueDay, 20);
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 20),
        );
      });

      test('내 값을 고르면 그달·반복 설정·뒤 달 모두 내 예정일이다', () async {
        final (:templates, :entries) = await saveWith(EditConflictChoice.mine);

        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 15),
        );
        expect(templates.templates.single.dueDay, 15);
        // 11월 15일은 일요일이고 14일(토)도 쉬는 날이라 뒤 달 예정일은 13일(금)로 앞당긴다.
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 13),
        );
      });
    });

    group('앞당긴 그달 예정일이 같아도 매달 예정일을 새로 고르면', () {
      // 매달 25일은 10월 25일이 일요일이라 그달 예정일이 24일이다. 나는 매달 24일로 바꾼다(그달 예정일은 그대로 24일).
      // 화면을 연 사이 상대는 매달 26일로 바꿨다(반복 설정과 그달·뒤 달도 26일).
      const movedTo26 = ExpenseTemplate(
        id: 'template-rent',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'owner',
        dueDay: 26,
      );

      Future<
        ({FakeTemplatesRepository templates, FakeEntriesRepository entries})
      >
      saveWith(EditConflictChoice? choice, {bool partnerMoved = true}) async {
        final repositories = fakes(
          templates: [partnerMoved ? movedTo26 : rent],
          months: {
            october: MonthLedger(
              plannedExpenses: [
                partnerMoved ? rentIn(october, dueDay: 26) : rentIn(october),
              ],
            ),
            november: MonthLedger(
              plannedExpenses: [
                partnerMoved ? rentIn(november, dueDay: 26) : rentIn(november),
              ],
            ),
          },
        );
        await TemplateUseCases(
          repositories.templates,
          FakeHolidaysRepository(),
        ).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: rent,
          original: rentIn(october),
          entry: from(rentIn(october)),
          dueDay: 24,
          amountForLater: false,
          uid: 'me',
          choice: choice,
        );
        return repositories;
      }

      test('화면을 열 때의 그달 예정일이 23일인지 먼저 확인한다', () {
        expect(rentIn(october).dueOn, DateTime(2026, 10, 23));
      });

      test('상대도 예정일을 바꿨으면 쓰지 않고 예정일 겹침을 알린다', () async {
        await expectLater(
          saveWith(null),
          throwsA(
            isA<EntryEditConflict>().having((e) => e.fields, 'fields', {
              EntryField.dueOn,
            }),
          ),
        );
      });

      test('내 값을 고르면 그달 10/23, 반복 설정 24일, 뒤 달 11/24다', () async {
        final (:templates, :entries) = await saveWith(EditConflictChoice.mine);

        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(templates.templates.single.dueDay, 24);
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 24),
        );
      });

      test('상대 값을 고르면 그달 10/26, 반복 설정 26일, 뒤 달 11/26이다', () async {
        final (:templates, :entries) = await saveWith(
          EditConflictChoice.theirs,
        );

        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 26),
        );
        expect(templates.templates.single.dueDay, 26);
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 26),
        );
      });

      test('상대가 예정일을 바꾸지 않았으면 겹침 없이 내 24일이 반복 설정에 들어간다', () async {
        final (:templates, :entries) = await saveWith(
          null,
          partnerMoved: false,
        );

        expect(templates.templates.single.dueDay, 24);
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 24),
        );
      });
    });

    group('서로 다른 매달 예정일이 같은 그달 예정일로 앞당겨지면', () {
      // 매달 27일인 관리비를 두 사람이 10월에 열었다. 상대가 먼저 매달 24일로 저장했다(반복 설정과 10·11월 항목도 24일).
      // 나는 매달 25일로 바꾼다. 10월 25일은 일요일, 24일은 토요일이라 두 10월 예정일 모두 23일(금)이다(토요일도 쉬는 날, 2026-12-15).
      const at27 = ExpenseTemplate(
        id: 'template-rent',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'owner',
        dueDay: 27,
      );
      const at24 = ExpenseTemplate(
        id: 'template-rent',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'owner',
        dueDay: 24,
      );

      Future<
        ({FakeTemplatesRepository templates, FakeEntriesRepository entries})
      >
      saveWith(
        int dueDay, {
        EditConflictChoice? choice,
        ExpenseTemplate template = at27,
        int? startDueDay,
      }) async {
        final repositories = fakes(
          templates: const [at24],
          months: {
            october: MonthLedger(
              plannedExpenses: [rentIn(october, dueDay: 24)],
            ),
            november: MonthLedger(
              plannedExpenses: [rentIn(november, dueDay: 24)],
            ),
          },
        );
        await TemplateUseCases(
          repositories.templates,
          FakeHolidaysRepository(),
        ).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: template,
          original: rentIn(october, dueDay: 27),
          entry: from(rentIn(october, dueDay: 27)),
          dueDay: dueDay,
          amountForLater: false,
          uid: 'me',
          startDueDay: startDueDay,
          choice: choice,
        );
        return repositories;
      }

      test('두 날이 정말 10월 23일로 앞당겨지는지 먼저 확인한다', () {
        expect(rentIn(october, dueDay: 27).dueOn, DateTime(2026, 10, 27));
        expect(rentIn(october, dueDay: 25).dueOn, DateTime(2026, 10, 23));
        expect(rentIn(october, dueDay: 24).dueOn, DateTime(2026, 10, 23));
      });

      test('그달 예정일이 같아도 쓰지 않고 두 매달 예정일로 겹침을 알린다', () async {
        await expectLater(
          saveWith(25),
          throwsA(
            isA<FixedEntryEditConflict>()
                .having((e) => e.fields, 'fields', {EntryField.dueOn})
                .having((e) => e.theirsDueDay, 'theirsDueDay', 24)
                .having((e) => e.mineDueDay, 'mineDueDay', 25),
          ),
        );
      });

      test('화면이 지금 반복 설정을 넘겨도 화면을 열 때의 매달 예정일로 견주어 겹친다', () async {
        // 입력 화면은 저장할 때 받은 지금 반복 설정(24일)과 화면을 열 때의 매달 예정일(27일)을 따로 넘긴다.
        await expectLater(
          saveWith(25, template: at24, startDueDay: 27),
          throwsA(isA<FixedEntryEditConflict>()),
        );
      });

      test('내 값을 고르면 반복 설정 25일, 그달 10/23, 뒤 달 11/25다', () async {
        final (:templates, :entries) = await saveWith(
          25,
          choice: EditConflictChoice.mine,
        );

        expect(templates.templates.single.dueDay, 25);
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 25),
        );
      });

      test('상대 값을 고르면 반복 설정 24일, 그달 10/23, 뒤 달 11/24다', () async {
        final (:templates, :entries) = await saveWith(
          25,
          choice: EditConflictChoice.theirs,
        );

        expect(templates.templates.single.dueDay, 24);
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 24),
        );
      });

      test('두 사람이 같은 매달 예정일을 골랐으면 겹치지 않는다', () async {
        final (:templates, :entries) = await saveWith(24);

        expect(templates.templates.single.dueDay, 24);
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 24),
        );
      });
    });
  });

  group('고정 지출 그만하기와 되돌리기', () {
    test('반복 설정을 지우고 그달과 뒤 달의 지급 전 항목을 휴지통에 넣는다. 앞의 달은 남는다', () async {
      final (:templates, :entries) = fakes(
        months: {
          september: MonthLedger(
            plannedExpenses: [rentIn(september, paidOn: DateTime(2026, 9, 25))],
          ),
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );

      final months = await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).stopFixedEntry(ledger: ledger, month: october, id: rent.id, uid: 'me');

      expect(months, [october, november]);
      expect(templates.templates, isEmpty);
      expect(entries.monthOf(october).plannedExpenses, isEmpty);
      expect(entries.monthOf(november).plannedExpenses, isEmpty);
      expect(entries.monthOf(september).plannedExpenses, hasLength(1));
      // 다시 만들어지지 않으니 보통처럼 자동으로 지워진다.
      expect(entries.monthOf(october).trashed.single.purgeAt, isNotNull);
    });

    test('그달 항목을 이미 지급했으면 그달 것은 남기고 다음 달부터 그만한다', () async {
      final paid = rentIn(october, paidOn: DateTime(2026, 10, 25));
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [paid]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );

      final months = await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).stopFixedEntry(ledger: ledger, month: october, id: rent.id, uid: 'me');

      expect(months, [november]);
      expect(entries.monthOf(october).plannedExpenses, [paid]);
    });

    test('되돌리기는 반복 설정을 같은 id로 되살리고 그때 휴지통에 넣은 항목을 꺼낸다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );
      final useCases = TemplateUseCases(templates, FakeHolidaysRepository());
      final months = await useCases.stopFixedEntry(
        ledger: ledger,
        month: october,
        id: rent.id,
        uid: 'me',
      );

      await useCases.resumeFixedEntry(
        ledgerId: 'l1',
        template: rent,
        months: months,
        uid: 'me',
      );

      expect(templates.templates, [rent]);
      for (final month in [october, november]) {
        final restored = entries.monthOf(month).plannedExpenses.single;
        expect(restored.id, rent.id, reason: '$month');
        expect(
          restored.dueOn,
          rent.dueOn(month, holidays: const Holidays()),
          reason: '$month',
        );
        expect(entries.monthOf(month).trashed, isEmpty, reason: '$month');
      }
    });

    test('그사이 상대가 그만했으면 notFound로 실패한다', () async {
      final (:templates, entries: _) = fakes(
        templates: const [],
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
        },
      );

      await expectLater(
        TemplateUseCases(templates, FakeHolidaysRepository()).stopFixedEntry(
          ledger: ledger,
          month: october,
          id: rent.id,
          uid: 'me',
        ),
        throwsA(
          isA<TemplateWriteException>().having(
            (e) => e.reason,
            'reason',
            TemplateWriteFailure.notFound,
          ),
        ),
      );
    });
  });

  group('고정 수입', () {
    const pay = EntryDraft(
      kind: EntryKind.fixedIncome,
      memberId: 'owner',
      title: '월급',
      amount: 3000000,
    );

    test('금액이 없으면 쓰지 않고 문제를 돌려준다', () async {
      final (:templates, entries: _) = fakes(templates: const []);

      final problems =
          await TemplateUseCases(
            templates,
            FakeHolidaysRepository(),
          ).addFixedEntry(
            ledger: ledger,
            month: october,
            entry: const EntryDraft(
              kind: EntryKind.fixedIncome,
              memberId: 'owner',
              title: '월급',
            ),
            dueDay: 25,
            uid: 'me',
          );

      expect(problems, {EntryProblem.amountMissing});
      expect(templates.added, isEmpty);
    });

    test('더하면 고정 수입 반복 설정과 그달·뒤 달의 받기 전 고정 수입을 만든다', () async {
      final (:templates, :entries) = fakes(templates: const []);

      final problems =
          await TemplateUseCases(
            templates,
            FakeHolidaysRepository(),
          ).addFixedEntry(
            ledger: ledger,
            month: october,
            entry: pay,
            dueDay: 25,
            uid: 'me',
          );

      expect(problems, isEmpty);
      final template = templates.templates.single;
      expect(template.kind, EntryKind.fixedIncome);
      expect(template.categoryId, isNull);
      for (final month in [october, november]) {
        final income = entries.monthOf(month).fixedIncomes.single;
        expect(income.id, template.id, reason: '$month');
        expect(income.isReceived, isFalse, reason: '$month');
        // 10월 25일은 일요일이고 24일(토)도 쉬는 날이라 23일(금)로 앞당긴다. 11월 25일은 수요일이다.
        expect(
          income.dueOn,
          month == october ? DateTime(2026, 10, 23) : DateTime(2026, 11, 25),
          reason: '$month',
        );
        expect(entries.monthOf(month).plannedExpenses, isEmpty);
      }
    });

    test('다음 달부터도 이 금액이면 뒤 달의 받기 전 고정 수입만 맞추고, 받은 것은 그대로 둔다', () async {
      final received = salaryIn(november, receivedOn: DateTime(2026, 11, 25));
      final (:templates, :entries) = fakes(
        templates: const [salary],
        months: {
          october: MonthLedger(fixedIncomes: [salaryIn(october)]),
          november: MonthLedger(fixedIncomes: [received]),
        },
      );
      final longer = Ledger(
        id: 'l1',
        name: '우리 가계부',
        ownerUid: 'me',
        months: {october, november, const YearMonth(2026, 12)},
      );
      await entries.fillPlanned(
        ledgerId: 'l1',
        month: const YearMonth(2026, 12),
        templates: const [salary],
        holidays: const Holidays(),
        uid: 'me',
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository(),
      ).updateFixedEntry(
        ledger: longer,
        month: october,
        template: salary,
        original: salaryIn(october),
        entry: EntryDraft.of(salaryIn(october, amount: 3200000)),
        dueDay: 25,
        amountForLater: true,
        uid: 'me',
      );

      expect(templates.templates.single.amount, 3200000);
      expect(entries.monthOf(october).fixedIncomes.single.amount, 3200000);
      expect(entries.monthOf(november).fixedIncomes.single, received);
      expect(
        entries.monthOf(const YearMonth(2026, 12)).fixedIncomes.single.amount,
        3200000,
      );
    });

    test('그만하면 받은 그달 것은 남기고 뒤 달의 받기 전 것만 휴지통에 넣으며, 되돌리기로 돌아온다', () async {
      final received = salaryIn(october, receivedOn: DateTime(2026, 10, 25));
      final (:templates, :entries) = fakes(
        templates: const [salary],
        months: {
          october: MonthLedger(fixedIncomes: [received]),
          november: MonthLedger(fixedIncomes: [salaryIn(november)]),
        },
      );
      final useCases = TemplateUseCases(templates, FakeHolidaysRepository());

      final months = await useCases.stopFixedEntry(
        ledger: ledger,
        month: october,
        id: salary.id,
        uid: 'me',
      );

      expect(months, [november]);
      expect(entries.monthOf(october).fixedIncomes, [received]);
      expect(entries.monthOf(november).fixedIncomes, isEmpty);
      expect(
        entries.monthOf(november).trashed.single.entry.kind,
        EntryKind.fixedIncome,
      );

      await useCases.resumeFixedEntry(
        ledgerId: 'l1',
        template: salary,
        months: months,
        uid: 'me',
      );

      expect(templates.templates, [salary]);
      expect(entries.monthOf(november).fixedIncomes.single.id, salary.id);
    });
  });

  group('빨간 날 예정일', () {
    // 2026-10-25는 일요일, 2026-11-25(수)는 가상의 임시공휴일, 2026-11-01은 일요일이다.
    const holidays2026 = Holidays({'2026-11-25': '임시공휴일'});

    test('더할 때 그달과 뒤 달의 예정일이 빨간 날이면 앞당기고, 읽은 공휴일을 저장소에 넘긴다', () async {
      final (:templates, :entries) = fakes(templates: const []);
      final holidays = FakeHolidaysRepository({2026: holidays2026});

      await TemplateUseCases(templates, holidays).addFixedEntry(
        ledger: ledger,
        month: october,
        entry: phone,
        dueDay: 25,
        uid: 'me',
      );

      expect(holidays.loaded, [2026]);
      expect(templates.added.single.holidays, holidays2026);
      expect(
        entries.monthOf(october).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 23),
      );
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 24),
      );
      // 반복 설정의 매달 예정일은 고른 날 그대로다.
      expect(templates.templates.single.dueDay, 25);
    });

    test('공휴일을 읽지 못하면 더하지 않고 그 실패를 던진다', () async {
      final (:templates, entries: _) = fakes(templates: const []);

      await expectLater(
        TemplateUseCases(
          templates,
          FakeHolidaysRepository()..failing = true,
        ).addFixedEntry(
          ledger: ledger,
          month: october,
          entry: phone,
          dueDay: 25,
          uid: 'me',
        ),
        throwsA(isA<FakeFailure>()),
      );
      expect(templates.added, isEmpty);
    });

    test('연결이 없어 공휴일을 못 읽으면 쓰기의 오프라인과 같이 실패하고 더하지 않는다', () async {
      final (:templates, entries: _) = fakes(templates: const []);

      await expectLater(
        TemplateUseCases(
          templates,
          FakeHolidaysRepository()..offline = true,
        ).addFixedEntry(
          ledger: ledger,
          month: october,
          entry: phone,
          dueDay: 25,
          uid: 'me',
        ),
        throwsA(
          isA<TemplateWriteException>().having(
            (e) => e.reason,
            'reason',
            TemplateWriteFailure.offline,
          ),
        ),
      );
      expect(templates.added, isEmpty);
    });

    test('매달 예정일을 바꾸면 뒤 달 예정일도 다시 정하고, 1일이 쉬는 날이어도 지난달로 넘어가지 않는다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );

      await TemplateUseCases(
        templates,
        FakeHolidaysRepository({2026: holidays2026}),
      ).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: rent,
        original: rentIn(october),
        entry: EntryDraft.of(rentIn(october)),
        dueDay: 1,
        amountForLater: false,
        uid: 'me',
      );

      expect(templates.templates.single.dueDay, 1);
      // 2026-10-01은 목요일이라 그대로, 11월 1일은 일요일이지만 기간 첫날이라 그대로다(2026-12-15).
      expect(
        entries.monthOf(october).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 1),
      );
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 1),
      );
    });

    test('매달 예정일을 바꾸지 않은 고치기는 이미 저장된 예정일을 다시 계산하지 않는다', () async {
      // 11월 25일이 공휴일이 되기 전에 만든 항목이라 예정일이 25일로 저장돼 있다.
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
          november: MonthLedger(plannedExpenses: [rentIn(november)]),
        },
      );
      final before = entries.monthOf(november).plannedExpenses.single.dueOn;
      final holidays = FakeHolidaysRepository({2026: holidays2026});

      await TemplateUseCases(templates, holidays).updateFixedEntry(
        ledger: ledger,
        month: october,
        template: rent,
        original: rentIn(october),
        entry: EntryDraft.of(rentIn(october, title: '관리비(난방)')),
        dueDay: null,
        amountForLater: false,
        uid: 'me',
      );

      // 예정일을 새로 정하지 않으니 공휴일을 읽지 않고, 저장소에는 빈 공휴일을 넘긴다.
      expect(holidays.loaded, isEmpty);
      expect(templates.updated.single.holidays, const Holidays());
      expect(before, DateTime(2026, 11, 25));
      expect(entries.monthOf(november).plannedExpenses.single.title, '관리비(난방)');
      expect(entries.monthOf(november).plannedExpenses.single.dueOn, before);
      expect(
        entries.monthOf(october).plannedExpenses.single.dueOn,
        rentIn(october).dueOn,
      );
    });

    group('빨간 날 규칙 전에 저장된 항목', () {
      // 일요일인 10월 25일과 임시공휴일인 11월 25일이 앞당기지 않은 채 저장돼 있다.
      PlannedExpense savedIn(YearMonth month) => PlannedExpense(
        id: rent.id,
        categoryId: rent.categoryId!,
        memberId: rent.memberId,
        title: rent.title,
        paymentMethodId: rent.paymentMethodId!,
        amount: rent.amount,
        dueOn: DateTime(month.year, month.month, 25),
      );

      Future<
        ({
          FakeTemplatesRepository templates,
          FakeEntriesRepository entries,
          FakeHolidaysRepository holidays,
        })
      >
      saveWith(int dueDay) async {
        final (:templates, :entries) = fakes(
          months: {
            october: MonthLedger(plannedExpenses: [savedIn(october)]),
            november: MonthLedger(plannedExpenses: [savedIn(november)]),
          },
        );
        final holidays = FakeHolidaysRepository({2026: holidays2026});
        await TemplateUseCases(templates, holidays).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: rent,
          original: savedIn(october),
          entry: EntryDraft.of(savedIn(october)),
          dueDay: dueDay,
          amountForLater: false,
          uid: 'me',
        );
        return (templates: templates, entries: entries, holidays: holidays);
      }

      test('이미 고른 25일을 다시 고르면 예정일을 바꾼 것이 아니라 그달·뒤 달 예정일을 그대로 둔다', () async {
        final (:templates, :entries, :holidays) = await saveWith(25);

        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 25),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 25),
        );
        expect(templates.templates.single.dueDay, 25);
        expect(holidays.loaded, isEmpty);
      });

      test('다른 날을 고르면 새 규칙으로 그달·뒤 달 예정일을 정한다', () async {
        final (:templates, :entries, :holidays) = await saveWith(18);

        // 2026-10-18은 일요일이고 17일(토)도 쉬는 날이라 16일(금)로 앞당기고, 2026-11-18은 수요일이라 그대로다.
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 16),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 18),
        );
        expect(templates.templates.single.dueDay, 18);
        expect(holidays.loaded, [2026]);
      });

      test(
        '화면을 연 뒤 상대가 매달 24일로 바꿨어도, 열 때의 25일을 다시 누른 것은 바꾼 것이 아니라 상대 값을 되돌리지 않는다',
        () async {
          // 상대가 저장한 뒤의 서버: 반복 설정은 매달 24일, 10월·11월 예정일도 24일이다.
          PlannedExpense theirsIn(YearMonth month) => PlannedExpense(
            id: rent.id,
            categoryId: rent.categoryId!,
            memberId: rent.memberId,
            title: rent.title,
            paymentMethodId: rent.paymentMethodId!,
            amount: rent.amount,
            dueOn: DateTime(month.year, month.month, 24),
          );
          const theirsRent = ExpenseTemplate(
            id: 'template-rent',
            title: '관리비',
            amount: 200000,
            categoryId: 'c-living',
            paymentMethodId: 'p-account',
            memberId: 'owner',
            dueDay: 24,
          );
          final (:templates, :entries) = fakes(
            templates: const [theirsRent],
            months: {
              october: MonthLedger(plannedExpenses: [theirsIn(october)]),
              november: MonthLedger(plannedExpenses: [theirsIn(november)]),
            },
          );
          final holidays = FakeHolidaysRepository({2026: holidays2026});

          // 나는 매달 25일일 때 열어(10월 25일로 저장된 항목) 25일을 다시 누르고 메모만 고쳤다.
          await TemplateUseCases(templates, holidays).updateFixedEntry(
            ledger: ledger,
            month: october,
            template: theirsRent,
            original: savedIn(october),
            entry: EntryDraft.of(savedIn(october)),
            dueDay: 25,
            startDueDay: 25,
            amountForLater: false,
            uid: 'me',
          );

          expect(holidays.loaded, isEmpty);
          expect(templates.templates.single.dueDay, 24);
          expect(
            entries.monthOf(october).plannedExpenses.single.dueOn,
            DateTime(2026, 10, 24),
          );
          expect(
            entries.monthOf(november).plannedExpenses.single.dueOn,
            DateTime(2026, 11, 24),
          );
        },
      );
    });

    test('고칠 때 공휴일을 읽지 못하면 쓰지 않고 그 실패를 던진다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
        },
      );

      await expectLater(
        TemplateUseCases(
          templates,
          FakeHolidaysRepository()..failing = true,
        ).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: rent,
          original: rentIn(october),
          entry: EntryDraft.of(rentIn(october)),
          dueDay: 1,
          amountForLater: false,
          uid: 'me',
        ),
        throwsA(isA<FakeFailure>()),
      );
      expect(templates.updated, isEmpty);
      expect(
        EntryDraft.of(entries.monthOf(october).plannedExpenses.single),
        EntryDraft.of(rentIn(october)),
      );
    });

    test('고칠 때 연결이 없어 공휴일을 못 읽으면 쓰기의 오프라인과 같이 실패하고 쓰지 않는다', () async {
      final (:templates, :entries) = fakes(
        months: {
          october: MonthLedger(plannedExpenses: [rentIn(october)]),
        },
      );

      await expectLater(
        TemplateUseCases(
          templates,
          FakeHolidaysRepository()..offline = true,
        ).updateFixedEntry(
          ledger: ledger,
          month: october,
          template: rent,
          original: rentIn(october),
          entry: EntryDraft.of(rentIn(october)),
          dueDay: 1,
          amountForLater: false,
          uid: 'me',
        ),
        throwsA(
          isA<TemplateWriteException>().having(
            (e) => e.reason,
            'reason',
            TemplateWriteFailure.offline,
          ),
        ),
      );
      expect(templates.updated, isEmpty);
      expect(
        EntryDraft.of(entries.monthOf(october).plannedExpenses.single),
        EntryDraft.of(rentIn(october)),
      );
    });
  });
}
