import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/templates/firestore_templates_repository.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

void main() {
  final serverTime = FieldValue.serverTimestamp();
  final delete = FieldValue.delete();

  const draft = TemplateDraft(
    memberId: 'partner',
    title: '  관리비 ',
    amount: 200000,
    categoryId: 'c1',
    paymentMethodId: 'p1',
    dueDay: lastDueDay,
  );

  group('쉬는 날 처리 쓰기', () {
    test('기본값(그 전 영업일)은 새 문서에 쓰지 않고, 다른 값은 after·none으로 쓴다', () {
      expect(
        newTemplateData(draft, uid: 'me').containsKey('dueDayOff'),
        isFalse,
      );
      const after = TemplateDraft(
        memberId: 'partner',
        title: '관리비',
        amount: 200000,
        categoryId: 'c1',
        paymentMethodId: 'p1',
        dueDay: 25,
        dayOff: DueDayOffShift.after,
      );
      expect(newTemplateData(after, uid: 'me')['dueDayOff'], 'after');
      expect(dueDayOffToFirestore(DueDayOffShift.none), 'none');
      expect(dueDayOffToFirestore(DueDayOffShift.before), isNull);
    });

    test('고칠 때 기본값으로 돌리면 필드를 지운다', () {
      expect(templateUpdateData(draft, uid: 'me')['dueDayOff'], delete);
    });
  });

  group('고정 지출 쓰기 데이터', () {
    test('새 문서는 보안 규칙(validTemplate·createdNow)이 받는 필드만 담는다', () {
      final data = newTemplateData(draft, uid: 'me');

      expect(data.keys.toSet(), {
        'title',
        'amount',
        'categoryId',
        'paymentMethodId',
        'memberId',
        'dueDay',
        'createdBy',
        'updatedBy',
        'createdAt',
        'updatedAt',
      });
      expect(data['title'], '관리비');
      expect(data['amount'], 200000);
      expect(data['categoryId'], 'c1');
      expect(data['paymentMethodId'], 'p1');
      expect(data['memberId'], 'partner');
      expect(data['dueDay'], 31);
      expect(data['createdBy'], 'me');
      expect(data['updatedBy'], 'me');
      expect(data['createdAt'], serverTime);
      expect(data['updatedAt'], serverTime);
    });

    test('고정 수입은 kind를 income으로 적고 분류·결제수단은 넣지 않는다', () {
      const salary = TemplateDraft(
        kind: EntryKind.fixedIncome,
        memberId: 'owner',
        title: '월급',
        amount: 3000000,
        dueDay: 25,
      );

      final data = newTemplateData(salary, uid: 'me');

      expect(data.keys.toSet(), {
        'kind',
        'title',
        'amount',
        'memberId',
        'dueDay',
        'createdBy',
        'updatedBy',
        'createdAt',
        'updatedAt',
      });
      expect(data['kind'], 'income');
      // 고칠 때는 종류를 쓰지 않는다(규칙의 keepsKind가 막는다).
      expect(
        templateUpdateData(salary, uid: 'me').keys,
        isNot(contains('kind')),
      );
    });

    test('금액 미정이면 새 문서에 금액을 넣지 않는다', () {
      const unpriced = TemplateDraft(
        memberId: 'owner',
        title: '관리비',
        categoryId: 'c1',
        paymentMethodId: 'p1',
        dueDay: 25,
      );

      expect(
        newTemplateData(unpriced, uid: 'me').keys,
        isNot(contains('amount')),
      );
    });

    test('고칠 때는 모든 칸을 다시 쓰고, 비운 금액은 필드를 지우고, 만든 기록은 건드리지 않는다', () {
      const unpriced = TemplateDraft(
        memberId: 'owner',
        title: '관리비',
        categoryId: 'c1',
        paymentMethodId: 'p1',
        dueDay: 25,
      );

      final data = templateUpdateData(unpriced, uid: 'partner-uid');

      expect(data.keys.toSet(), {
        'title',
        'amount',
        'categoryId',
        'paymentMethodId',
        'memberId',
        'dueDay',
        'dueDayOff',
        'updatedBy',
        'updatedAt',
      });
      expect(data['amount'], delete);
      // 쉬는 날 처리가 기본값(그 전 영업일)이면 필드를 지운다(2026-12-15).
      expect(data['dueDayOff'], delete);
      expect(data['dueDay'], 25);
      expect(data['updatedBy'], 'partner-uid');
      expect(data['updatedAt'], serverTime);
    });
  });

  group('뒤 달의 고정 지출 항목', () {
    const draft = TemplateDraft(
      memberId: 'partner',
      title: ' 관리비 ',
      amount: 200000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      dueDay: 30,
    );

    test('반복 설정으로 지급 전 항목을 만들고, 그달에 없는 예정일은 말일로 맞춘다', () {
      // 2026-02-28은 토요일이라 쉬는 날을 피해 27일(금)이다(토요일도 쉬는 날, 2026-12-15).
      final entry = laterEntryDraft(
        draft,
        const YearMonth(2026, 2),
        holidays: const Holidays(),
      );

      expect(entry.kind, EntryKind.planned);
      expect(entry.title, '관리비');
      expect(entry.amount, 200000);
      expect(entry.date, isNull);
      expect(entry.dueOn, DateTime(2026, 2, 27));
    });

    test('뒤 달 예정일이 쉬는 날이면 앞당긴다', () {
      // 2027-02-28은 일요일이고 27일(토)도 쉬는 날이라 26일(금)이다.
      expect(
        laterEntryDraft(
          draft,
          const YearMonth(2027, 2),
          holidays: const Holidays(),
        ).dueOn,
        DateTime(2027, 2, 26),
      );
      // 2026-11-30(월)이 공휴일이면 29일(일)·28일(토)도 건너뛰어 27일(금)이다.
      expect(
        laterEntryDraft(
          draft,
          const YearMonth(2026, 11),
          holidays: const Holidays({'2026-11-30': '임시공휴일'}),
        ).dueOn,
        DateTime(2026, 11, 27),
      );
    });

    test('고정 수입 반복 설정이면 받기 전 고정 수입 항목을 만든다', () {
      final entry = laterEntryDraft(
        const TemplateDraft(
          kind: EntryKind.fixedIncome,
          memberId: 'owner',
          title: '월급',
          amount: 3000000,
          dueDay: 25,
        ),
        const YearMonth(2026, 11),
        holidays: const Holidays(),
      );

      expect(entry.kind, EntryKind.fixedIncome);
      expect(entry.amount, 3000000);
      expect(entry.date, isNull);
      expect(entry.dueOn, DateTime(2026, 11, 25));
      expect(entryProblemsOf(entry), isEmpty);
    });

    test('맞출 때는 반복 설정에서 바뀐 칸만 쓰고, 바뀐 칸이 없으면 쓰지 않는다', () {
      const before = TemplateDraft(
        memberId: 'partner',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueDay: 30,
      );
      expect(
        laterEntryUpdate(
          draft,
          const YearMonth(2026, 11),
          before: before,
          dueDay: null,
          holidays: const Holidays(),
          uid: 'me',
        ),
        isNull,
      );

      final retitled = laterEntryUpdate(
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비(난방)',
          amount: 200000,
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: 25,
        ),
        const YearMonth(2026, 11),
        before: before,
        dueDay: 25,
        holidays: const Holidays(),
        uid: 'me',
      );
      expect(retitled, {
        'title': '관리비(난방)',
        'dueOn': '2026-11-25',
        'updatedBy': 'me',
        'updatedAt': serverTime,
      });

      // 금액을 비우면(금액 미정) 필드를 지운다.
      final cleared = laterEntryUpdate(
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비',
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: 30,
        ),
        const YearMonth(2026, 11),
        before: before,
        dueDay: null,
        holidays: const Holidays(),
        uid: 'me',
      );
      expect(cleared?.keys, {'amount', 'updatedBy', 'updatedAt'});
      expect(cleared?['amount'], delete);
    });

    test('매달 예정일이 바뀌면 앞당긴 예정일을 쓰고, 안 바뀌면 이미 저장된 예정일을 쓰지 않는다', () {
      const before = TemplateDraft(
        memberId: 'partner',
        title: '관리비',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        dueDay: 25,
      );
      // 2026-11-25(수)는 가상의 임시공휴일, 2026-11-01은 일요일이다(기간 첫날이라 지난달로 넘어가지 않는다, 2026-12-15).
      const holidays = Holidays({'2026-11-25': '임시공휴일'});

      final moved = laterEntryUpdate(
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비',
          amount: 200000,
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: 1,
        ),
        const YearMonth(2026, 11),
        before: before,
        dueDay: 1,
        holidays: holidays,
        uid: 'me',
      );
      expect(moved?['dueOn'], '2026-11-01');

      final retitled = laterEntryUpdate(
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비(난방)',
          amount: 200000,
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: 25,
        ),
        const YearMonth(2026, 11),
        before: before,
        dueDay: null,
        holidays: holidays,
        uid: 'me',
      );
      expect(retitled?.keys, {'title', 'updatedBy', 'updatedAt'});

      // 지금 반복 설정과 같은 날을 고른 것도 예정일을 바꾼 것이 아니다.
      final samePicked = laterEntryUpdate(
        const TemplateDraft(
          memberId: 'partner',
          title: '관리비(난방)',
          amount: 200000,
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          dueDay: 25,
        ),
        const YearMonth(2026, 11),
        before: before,
        dueDay: 25,
        holidays: holidays,
        uid: 'me',
      );
      expect(samePicked?.keys, {'title', 'updatedBy', 'updatedAt'});
    });

    test('지금 반복 설정을 읽지 못했으면 반복 설정이 정하는 칸을 모두 맞추되, 예정일은 새로 골랐을 때만 쓴다', () {
      final all = laterEntryUpdate(
        draft,
        const YearMonth(2026, 11),
        before: null,
        dueDay: null,
        holidays: const Holidays(),
        uid: 'me',
      );

      expect(all, {
        'title': '관리비',
        'memberId': 'partner',
        'categoryId': 'c-living',
        'paymentMethodId': 'p-account',
        'amount': 200000,
        'updatedBy': 'me',
        'updatedAt': serverTime,
      });

      // 2026-11-30은 월요일이고, 가상의 임시공휴일이면 전날(일요일)과 토요일을 건너 11월 27일(금)로 앞당긴다.
      final picked = laterEntryUpdate(
        draft,
        const YearMonth(2026, 11),
        before: null,
        dueDay: 30,
        holidays: const Holidays({'2026-11-30': '임시공휴일'}),
        uid: 'me',
      );
      expect(picked?['dueOn'], '2026-11-27');
    });
  });

  group('고정 지출 문서 읽기', () {
    const valid = {
      'title': '관리비',
      'amount': 200000,
      'categoryId': 'c1',
      'paymentMethodId': 'p1',
      'memberId': 'partner',
      'dueDay': 31,
    };

    test('모든 값을 읽고, 금액이 비어 있으면 금액 미정이다', () {
      expect(
        templateFromFirestore('t1', valid),
        const ExpenseTemplate(
          id: 't1',
          title: '관리비',
          amount: 200000,
          categoryId: 'c1',
          paymentMethodId: 'p1',
          memberId: 'partner',
          dueDay: lastDueDay,
        ),
      );
      final unpriced = Map<String, dynamic>.of(valid)..remove('amount');
      expect(templateFromFirestore('t1', unpriced)?.amount, isNull);
      expect(
        templateFromFirestore('t1', {...valid, 'amount': null}),
        isNotNull,
      );
    });

    test('그달 고정 지출을 만드는 데 쓰는 값이 없거나 잘못된 문서는 건너뛴다', () {
      for (final broken in [
        {...valid, 'dueDay': 0},
        {...valid, 'dueDay': 32},
        {...valid, 'dueDay': '25'},
        {...valid, 'dueDay': null},
        {...valid, 'amount': -1},
        {...valid, 'amount': 10.5},
        {...valid, 'memberId': null},
        {...valid, 'categoryId': 3},
        {...valid, 'paymentMethodId': null},
      ]) {
        expect(templateFromFirestore('t', broken), isNull, reason: '$broken');
      }
    });

    test('쉬는 날 처리(dueDayOff)를 읽고, 없거나 모르는 값이면 그 전 영업일이다', () {
      DueDayOffShift? read(Object? value) =>
          templateFromFirestore('t', {...valid, 'dueDayOff': value})?.dayOff;

      expect(templateFromFirestore('t', valid)?.dayOff, DueDayOffShift.before);
      expect(read('after'), DueDayOffShift.after);
      expect(read('none'), DueDayOffShift.none);
      expect(read('before'), DueDayOffShift.before);
      expect(read('sideways'), DueDayOffShift.before);
      expect(read(1), DueDayOffShift.before);
    });

    test('제목이 없거나 잘못돼도 빈 제목으로 살린다', () {
      expect(templateFromFirestore('t', {...valid, 'title': 3})?.title, '');
    });

    test('kind가 income이면 고정 수입이고, 분류·결제수단 없이 금액이 있어야 읽는다', () {
      const salary = {
        'kind': 'income',
        'title': '월급',
        'amount': 3000000,
        'memberId': 'owner',
        'dueDay': 25,
      };

      expect(
        templateFromFirestore('t2', salary),
        const ExpenseTemplate(
          id: 't2',
          kind: EntryKind.fixedIncome,
          title: '월급',
          amount: 3000000,
          memberId: 'owner',
          dueDay: 25,
        ),
      );
      expect(templateKindFromFirestore(salary), EntryKind.fixedIncome);
      expect(templateKindFromFirestore(valid), EntryKind.planned);
      final unpriced = Map<String, dynamic>.of(salary)..remove('amount');
      expect(templateFromFirestore('t2', unpriced), isNull);
    });
  });
}
