import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/activity.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/trashed_entry.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/entries_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/usecase/settings/settings_use_cases.dart';

import '../../../../testing/fakes.dart';

const principal = Category(
  id: 'c-principal',
  name: '대출원금',
  countsAsSaving: true,
);
const spending = Category(id: 'c-spending', name: '소비');
const gift = Category(id: 'c-gift', name: '경조사', hidden: true);
const account = PaymentMethod(
  id: 'p-account',
  name: '공동 통장',
  kind: PaymentKind.account,
);
const oldCard = PaymentMethod(
  id: 'p-old',
  name: '예전 카드',
  kind: PaymentKind.card,
  hidden: true,
);
const members = [
  Member(slot: MemberSlot.owner, name: '하늘'),
  Member(slot: MemberSlot.partner, name: '바다'),
];

void main() {
  test('이름표·분류·결제수단을 그 가계부 것으로 지켜본다', () async {
    final settings = FakeSettingsRepository(
      categories: const [principal, spending],
      paymentMethods: const [account],
    );
    final useCases = SettingsUseCases(settings, FakeEntriesRepository());

    expect(await useCases.watchMembers('l1').first, members);
    expect(await useCases.watchCategories('l1').first, [principal, spending]);
    expect(await useCases.watchPaymentMethods('l1').first, [account]);
    expect(settings.watched, ['l1', 'l1', 'l1']);
  });

  group('이름표 이름 바꾸기', () {
    test('바꾸면 그 자리 이름표에 쓴다', () async {
      final settings = FakeSettingsRepository();

      final problem = await SettingsUseCases(settings, FakeEntriesRepository())
          .renameMember(
            ledgerId: 'l1',
            slot: MemberSlot.partner,
            name: ' 구름 ',
            members: members,
            uid: 'me',
          );

      expect(problem, isNull);
      expect(settings.renamedMembers, [
        (ledgerId: 'l1', slot: MemberSlot.partner, name: ' 구름 ', uid: 'me'),
      ]);
    });

    test('10자를 넘거나 지금 이름과 같으면 쓰지 않는다', () async {
      final settings = FakeSettingsRepository();
      final useCases = SettingsUseCases(settings, FakeEntriesRepository());
      Future<NameProblem?> rename(String name) => useCases.renameMember(
        ledgerId: 'l1',
        slot: MemberSlot.owner,
        name: name,
        members: members,
        uid: 'me',
      );

      expect(await rename('가' * 11), NameProblem.tooLong);
      expect(await rename(' 하늘 '), isNull);
      expect(settings.renamedMembers, isEmpty);
    });

    test('이름표가 없던 가계부는 이름이 같아 보여도 이름표를 새로 만든다', () async {
      final settings = FakeSettingsRepository(members: const []);

      await SettingsUseCases(settings, FakeEntriesRepository()).renameMember(
        ledgerId: 'l1',
        slot: MemberSlot.partner,
        name: defaultPartnerName,
        members: const [],
        uid: 'me',
      );

      expect(settings.renamedMembers.single.name, defaultPartnerName);
    });
  });

  group('분류 저장', () {
    const categories = [principal, spending, gift];

    test('새 분류는 이름의 앞뒤 공백을 빼고 맨 뒤에 붙인다', () async {
      final settings = FakeSettingsRepository();

      final problem = await SettingsUseCases(settings, FakeEntriesRepository())
          .saveCategory(
            ledgerId: 'l1',
            name: ' 여행 ',
            countsAsSaving: true,
            categories: categories,
            uid: 'me',
          );

      expect(problem, isNull);
      expect(settings.addedCategories, [
        (
          ledgerId: 'l1',
          draft: (name: '여행', countsAsSaving: true),
          order: 3,
          uid: 'me',
        ),
      ]);
    });

    test('숨긴 분류를 포함해 다른 분류와 이름이 같으면 쓰지 않는다', () async {
      final settings = FakeSettingsRepository();

      final problem = await SettingsUseCases(settings, FakeEntriesRepository())
          .saveCategory(
            ledgerId: 'l1',
            name: '경조사',
            countsAsSaving: false,
            categories: categories,
            uid: 'me',
          );

      expect(problem, NameProblem.taken);
      expect(settings.addedCategories, isEmpty);
    });

    test('고치는 분류는 제 이름과 겹쳐도 되고, 바뀐 것만 쓴다', () async {
      final settings = FakeSettingsRepository();
      final useCases = SettingsUseCases(settings, FakeEntriesRepository());

      await useCases.saveCategory(
        ledgerId: 'l1',
        editing: principal,
        name: '대출원금',
        countsAsSaving: false,
        categories: categories,
        uid: 'me',
      );

      expect(settings.updatedCategories, [
        (
          ledgerId: 'l1',
          id: 'c-principal',
          draft: (name: '대출원금', countsAsSaving: false),
          uid: 'me',
        ),
      ]);
    });

    test('바꾼 것이 없으면 쓰지 않는다', () async {
      final settings = FakeSettingsRepository();

      final problem = await SettingsUseCases(settings, FakeEntriesRepository())
          .saveCategory(
            ledgerId: 'l1',
            editing: spending,
            name: ' 소비 ',
            countsAsSaving: false,
            categories: categories,
            uid: 'me',
          );

      expect(problem, isNull);
      expect(settings.updatedCategories, isEmpty);
    });

    test('숨기거나 다시 보이게 한다', () async {
      final settings = FakeSettingsRepository(categories: categories);
      final useCases = SettingsUseCases(settings, FakeEntriesRepository());

      await useCases.setCategoryHidden(
        ledgerId: 'l1',
        id: 'c-spending',
        hidden: true,
        uid: 'me',
      );
      await useCases.setCategoryHidden(
        ledgerId: 'l1',
        id: 'c-gift',
        hidden: false,
        uid: 'me',
      );

      expect(settings.hiddenChanges, [
        (collection: 'categories', id: 'c-spending', hidden: true, uid: 'me'),
        (collection: 'categories', id: 'c-gift', hidden: false, uid: 'me'),
      ]);
    });

    test('연결이 없으면 저장소의 실패를 그대로 던진다', () async {
      final useCases = SettingsUseCases(
        FakeSettingsRepository()..offline = true,
        FakeEntriesRepository(),
      );

      await expectLater(
        useCases.saveCategory(
          ledgerId: 'l1',
          name: '여행',
          countsAsSaving: false,
          categories: categories,
          uid: 'me',
        ),
        throwsA(isA<SettingsWriteException>()),
      );
    });
  });

  group('결제수단 저장', () {
    const methods = [account, oldCard];

    test('새 결제수단은 고른 종류로 맨 뒤에 붙인다', () async {
      final settings = FakeSettingsRepository();

      final problem = await SettingsUseCases(settings, FakeEntriesRepository())
          .savePaymentMethod(
            ledgerId: 'l1',
            name: ' 하늘 카드 ',
            kind: PaymentKind.card,
            methods: methods,
            uid: 'me',
          );

      expect(problem, isNull);
      expect(settings.addedPaymentMethods, [
        (
          ledgerId: 'l1',
          draft: (name: '하늘 카드', kind: PaymentKind.card),
          order: 2,
          uid: 'me',
        ),
      ]);
    });

    test('숨긴 결제수단과 이름이 같거나 20자를 넘으면 쓰지 않는다', () async {
      final settings = FakeSettingsRepository();
      final useCases = SettingsUseCases(settings, FakeEntriesRepository());
      Future<NameProblem?> save(String name) => useCases.savePaymentMethod(
        ledgerId: 'l1',
        name: name,
        kind: PaymentKind.card,
        methods: methods,
        uid: 'me',
      );

      expect(await save('예전 카드'), NameProblem.taken);
      expect(await save('가' * 21), NameProblem.tooLong);
      expect(settings.addedPaymentMethods, isEmpty);
    });

    test('고칠 때는 이름만 바꾸고, 이름이 그대로면 쓰지 않는다', () async {
      final settings = FakeSettingsRepository(paymentMethods: methods);
      final useCases = SettingsUseCases(settings, FakeEntriesRepository());
      Future<NameProblem?> rename(String name) => useCases.savePaymentMethod(
        ledgerId: 'l1',
        editing: account,
        name: name,
        kind: PaymentKind.card,
        methods: methods,
        uid: 'me',
      );

      await rename(' 공동 통장 ');
      await rename('생활비 통장');

      expect(settings.renamedPaymentMethods, [
        (ledgerId: 'l1', id: 'p-account', name: '생활비 통장', uid: 'me'),
      ]);
      expect(settings.paymentMethods.first.kind, PaymentKind.account);
    });

    test('숨기거나 다시 보이게 한다', () async {
      final settings = FakeSettingsRepository(paymentMethods: methods);

      await SettingsUseCases(
        settings,
        FakeEntriesRepository(),
      ).setPaymentMethodHidden(
        ledgerId: 'l1',
        id: 'p-old',
        hidden: false,
        uid: 'me',
      );

      expect(settings.hiddenChanges, [
        (collection: 'paymentMethods', id: 'p-old', hidden: false, uid: 'me'),
      ]);
    });
  });

  group('결제수단 지우기', () {
    const card = PaymentMethod(
      id: 'p-card',
      name: '하늘 카드',
      kind: PaymentKind.card,
    );
    const october = YearMonth(2026, 10);
    const november = YearMonth(2026, 11);
    final defaultLedger = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {october, november},
    );

    // 가짜 저장소를 이어 지우기 UseCase를 부른다. 반복 설정·할부는 항목 저장소가 같이 보고,
    // 볼 달은 이은 가계부 저장소의 지금 값(실제의 서버 값)에서 읽는다(실제와 같다).
    Future<
      ({
        PaymentMethodDeleteProblem? problem,
        FakeSettingsRepository settings,
        FakeEntriesRepository entries,
      })
    >
    delete({
      Ledger? ledger,
      Map<YearMonth, MonthLedger> months = const {},
      List<ExpenseTemplate> templates = const [],
      List<Installment> installments = const [],
    }) async {
      final settings = FakeSettingsRepository(paymentMethods: [account, card]);
      final entries = FakeEntriesRepository(months)
        ..ledgers = FakeLedgerRepository([ledger ?? defaultLedger])
        ..templateSource = FakeTemplatesRepository(templates)
        ..installmentSource = FakeInstallmentsRepository(installments);
      final problem = await SettingsUseCases(
        settings,
        entries,
      ).deletePaymentMethod(ledgerId: 'l1', id: 'p-card', uid: 'me');
      return (problem: problem, settings: settings, entries: entries);
    }

    test('어디에도 쓰지 않았으면 가계부의 모든 달을 확인하고 지운다', () async {
      final result = await delete(
        months: {
          october: const MonthLedger(
            extraExpenses: [
              ExtraExpense(
                id: 'e1',
                memberId: 'owner',
                title: '장보기',
                paymentMethodId: 'p-account',
                amount: 10000,
              ),
            ],
          ),
        },
      );

      expect(result.problem, isNull);
      final check = result.entries.inUseChecks.single;
      expect((check.ledgerId, check.paymentMethodId), ('l1', 'p-card'));
      expect(check.months, unorderedEquals([october, november]));
      expect(result.settings.deletedPaymentMethods, [
        (ledgerId: 'l1', id: 'p-card', uid: 'me'),
      ]);
      expect(result.settings.paymentMethods, [account]);
    });

    test('고정 지출의 반복 설정이 쓰면 지우지 않는다', () async {
      final result = await delete(
        templates: const [
          ExpenseTemplate(
            id: 't1',
            title: '통신비',
            memberId: 'owner',
            dueDay: 25,
            categoryId: 'c-spending',
            paymentMethodId: 'p-card',
          ),
        ],
      );

      expect(result.problem, PaymentMethodDeleteProblem.inUse);
      expect(result.settings.deletedPaymentMethods, isEmpty);
    });

    test('할부가 쓰면 지우지 않는다', () async {
      final result = await delete(
        installments: const [
          Installment(
            id: 'i1',
            title: '냉장고',
            amount: 1200000,
            months: 6,
            startMonth: october,
            paymentMethodId: 'p-card',
            memberId: 'owner',
          ),
        ],
      );

      expect(result.problem, PaymentMethodDeleteProblem.inUse);
      expect(result.settings.deletedPaymentMethods, isEmpty);
    });

    test('가계부의 어느 달의 고정 지출이나 추가 지출이 쓰면 지우지 않는다', () async {
      final planned = await delete(
        months: {
          november: const MonthLedger(
            plannedExpenses: [
              PlannedExpense(
                id: 'pl1',
                categoryId: 'c-spending',
                memberId: 'owner',
                title: '관리비',
                paymentMethodId: 'p-card',
              ),
            ],
          ),
        },
      );
      final extra = await delete(
        months: {
          october: const MonthLedger(
            extraExpenses: [
              ExtraExpense(
                id: 'e1',
                memberId: 'partner',
                title: '점심',
                paymentMethodId: 'p-card',
                amount: 12000,
              ),
            ],
          ),
        },
      );

      expect(planned.problem, PaymentMethodDeleteProblem.inUse);
      expect(extra.problem, PaymentMethodDeleteProblem.inUse);
      expect(planned.settings.deletedPaymentMethods, isEmpty);
      expect(extra.settings.deletedPaymentMethods, isEmpty);
    });

    test('신용카드 지출의 카드로 쓰였으면 지우지 않는다', () async {
      final result = await delete(
        months: {
          october: const MonthLedger(
            cardBills: [
              CardBill(
                id: 'b1',
                memberId: 'owner',
                cardId: 'p-card',
                amount: 300000,
              ),
            ],
          ),
        },
      );

      expect(result.problem, PaymentMethodDeleteProblem.inUse);
      expect(result.settings.deletedPaymentMethods, isEmpty);
    });

    test('휴지통에 든 항목만 쓰고 있어도 지우지 않는다', () async {
      final result = await delete(
        months: {
          october: const MonthLedger(
            trashed: [
              TrashedEntry(
                entry: ExtraExpense(
                  id: 'e1',
                  memberId: 'owner',
                  title: '점심',
                  paymentMethodId: 'p-card',
                  amount: 12000,
                ),
              ),
            ],
          ),
        },
      );

      expect(result.problem, PaymentMethodDeleteProblem.inUse);
      expect(result.settings.deletedPaymentMethods, isEmpty);
    });

    test('가계부의 달 목록이 아직 없으면 확인하지도 지우지도 않는다', () async {
      final result = await delete(
        ledger: const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      );

      expect(result.problem, PaymentMethodDeleteProblem.monthsUnknown);
      expect(result.entries.inUseChecks, isEmpty);
      expect(result.settings.deletedPaymentMethods, isEmpty);
    });

    test('연결이 없으면 쓴 적을 확인하지 못한 실패를 그대로 던지고 지우지 않는다', () async {
      final settings = FakeSettingsRepository(paymentMethods: [account, card]);
      final entries = FakeEntriesRepository()..offline = true;

      await expectLater(
        SettingsUseCases(
          settings,
          entries,
        ).deletePaymentMethod(ledgerId: 'l1', id: 'p-card', uid: 'me'),
        throwsA(
          isA<EntryWriteException>().having(
            (e) => e.reason,
            'reason',
            EntryWriteFailure.offline,
          ),
        ),
      );
      expect(settings.deletedPaymentMethods, isEmpty);
    });

    test('서버에 가계부가 없으면 확인에서 notFound로 실패하고 지우지 않는다', () async {
      final settings = FakeSettingsRepository(paymentMethods: [account, card]);
      final entries = FakeEntriesRepository()..ledgers = FakeLedgerRepository();

      await expectLater(
        SettingsUseCases(
          settings,
          entries,
        ).deletePaymentMethod(ledgerId: 'l1', id: 'p-card', uid: 'me'),
        throwsA(
          isA<EntryWriteException>().having(
            (e) => e.reason,
            'reason',
            EntryWriteFailure.notFound,
          ),
        ),
      );
      expect(settings.deletedPaymentMethods, isEmpty);
    });

    test('그사이 없어진 결제수단이면 저장소의 실패를 그대로 던진다', () async {
      final settings = FakeSettingsRepository(paymentMethods: [account]);

      await expectLater(
        SettingsUseCases(
          settings,
          FakeEntriesRepository()
            ..ledgers = FakeLedgerRepository([defaultLedger]),
        ).deletePaymentMethod(ledgerId: 'l1', id: 'p-card', uid: 'me'),
        throwsA(
          isA<SettingsWriteException>().having(
            (e) => e.reason,
            'reason',
            SettingsWriteFailure.notFound,
          ),
        ),
      );
    });

    test('지우면 결제수단 삭제 변경 기록을 남긴다', () async {
      final settings = FakeSettingsRepository(paymentMethods: [account, card]);
      final activity = FakeActivityRepository();
      settings.activity = activity;

      await SettingsUseCases(
        settings,
        FakeEntriesRepository()
          ..ledgers = FakeLedgerRepository([defaultLedger]),
      ).deletePaymentMethod(ledgerId: 'l1', id: 'p-card', uid: 'me');

      expect(activity.logged, [
        const ActivityDraft(ActivityAction.paymentMethodDelete, "신용카드 '하늘 카드'"),
      ]);
    });
  });
}
