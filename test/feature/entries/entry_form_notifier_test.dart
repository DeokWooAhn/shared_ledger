import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/entry_preferences_provider.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/entries/entry_form_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const october = YearMonth(2026, 10);

/// 로그인하고 가계부 목록까지 받은 컨테이너. Notifier가 내 uid와 지금 가계부를 바로 읽을 수 있다.
Future<ProviderContainer> ready({
  FakeEntriesRepository? entries,
  FakeEntryPreferencesRepository? preferences,
  FakeSettingsRepository? settings,
  FakeTemplatesRepository? templates,
  Ledger ledger = mine,
}) async {
  final container = createContainer(
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
    entries: entries,
    entryPreferences: preferences,
    settings: settings,
    templates: templates,
  );
  await loadSignedInUser(container);
  container.listen(myLedgersProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  return container;
}

EntryFormArgs add(EntryKind kind, [YearMonth month = october]) =>
    EntryFormArgs.add(kind: kind, month: month);

const rent = PlannedExpense(
  id: 'template-rent',
  categoryId: 'c-living',
  memberId: 'partner',
  title: '관리비',
  paymentMethodId: 'p-account',
);

void main() {
  group('일상 지출의 최근 결제수단', () {
    const key = ('me', 'l1');
    const account = PaymentMethod(
      id: 'p-account',
      name: '공동 통장',
      kind: PaymentKind.account,
    );
    const card = PaymentMethod(
      id: 'p-card',
      name: '공동 신용카드',
      kind: PaymentKind.card,
    );

    test('일상 지출에만 추천하고 숨기거나 삭제한 수단이면 비운다', () async {
      final preferences = FakeEntryPreferencesRepository()
        ..methods[key] = account.id;
      final settings = FakeSettingsRepository();
      final container = await ready(
        preferences: preferences,
        settings: settings,
      );
      final provider = entryFormNotifierProvider(add(EntryKind.planned));
      container.listen(provider, (_, _) {});
      await container.read(lastPaymentMethodProvider.future);
      await container.read(paymentMethodsProvider.future);
      expect(container.read(provider).paymentMethodId, isNull);
      final form = container.read(provider.notifier);
      form.selectKind(EntryKind.extra);
      expect(container.read(provider).paymentMethodId, account.id);
      form.selectKind(EntryKind.planned);
      expect(container.read(provider).paymentMethodId, isNull);
      form.selectKind(EntryKind.extra);
      settings.put(
        paymentMethods: const [
          PaymentMethod(
            id: 'p-account',
            name: '공동 통장',
            kind: PaymentKind.account,
            hidden: true,
          ),
        ],
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).paymentMethodId, isNull);
      settings.put(paymentMethods: const [account]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).paymentMethodId, account.id);
      settings.put(paymentMethods: const []);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).paymentMethodId, isNull);
    });

    test('직접 고른 신용카드를 상대가 삭제하면 할부도 풀고 다른 수단을 다시 고르게 한다', () async {
      final preferences = FakeEntryPreferencesRepository()
        ..methods[key] = account.id;
      final settings = FakeSettingsRepository(
        paymentMethods: const [account, card],
      );
      final entries = FakeEntriesRepository();
      final container = await ready(
        preferences: preferences,
        settings: settings,
        entries: entries,
      );
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      container.listen(provider, (_, _) {});
      await container.read(lastPaymentMethodProvider.future);
      await container.read(paymentMethodsProvider.future);
      final form = container.read(provider.notifier)
        ..selectPaymentMethod(card.id)
        ..setInstallment(true);
      expect(container.read(provider).installment, isTrue);

      settings.put(paymentMethods: const [account]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).paymentMethodId, isNull);
      expect(container.read(provider).installment, isFalse);
      expect(
        container.read(provider).problems,
        contains(EntryProblem.paymentMethodMissing),
      );
      await form.save(amount: '1000', title: '우유', memo: '');
      expect(entries.added, isEmpty);
      expect(preferences.methods[key], account.id);
      form.selectPaymentMethod(account.id);
      await form.save(amount: '1000', title: '우유', memo: '');
      expect(entries.added.single.draft.paymentMethodId, account.id);
    });

    test('먼저 고른 수단을 유지하고 항목 저장이 성공한 뒤에만 기억한다', () async {
      final preferences = FakeEntryPreferencesRepository()
        ..methods[key] = account.id;
      final container = await ready(
        preferences: preferences,
        entries: FakeEntriesRepository()..failNextWrite = true,
        settings: FakeSettingsRepository(paymentMethods: const [account, card]),
      );
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      container.listen(provider, (_, _) {});
      final form = container.read(provider.notifier)
        ..selectPaymentMethod(card.id);
      await container.read(lastPaymentMethodProvider.future);
      await container.read(paymentMethodsProvider.future);
      expect(container.read(provider).paymentMethodId, card.id);
      await form.save(amount: '1000', title: '우유', memo: '');
      expect(container.read(provider).failure, EntryFormFailure.save);
      expect(preferences.methods[key], account.id);
      form.failureShown();
      await form.save(amount: '1000', title: '우유', memo: '');
      expect(container.read(provider).outcome, EntryFormOutcome.saved);
      expect(preferences.methods[key], card.id);
    });

    test('기기 설정을 읽거나 쓸 수 없어도 직접 선택해 지출을 저장한다', () async {
      final preferences = FakeEntryPreferencesRepository()..fail = true;
      final container = await ready(preferences: preferences);
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      container.listen(provider, (_, _) {});
      await container.read(lastPaymentMethodProvider.future);
      expect(container.read(provider).paymentMethodId, isNull);
      final form = container.read(provider.notifier)
        ..selectPaymentMethod(account.id);
      await form.save(amount: '1000', title: '우유', memo: '');
      expect(container.read(provider).outcome, EntryFormOutcome.saved);
      expect(preferences.methods, isEmpty);
    });
  });

  group('새 항목', () {
    test('누가는 나, 날짜는 보는 달이 이번 달이면 오늘로 시작하고 고정 지출은 지급 전이다', () async {
      final container = await ready();

      final extra = container.read(
        entryFormNotifierProvider(add(EntryKind.extra)),
      );
      final planned = container.read(
        entryFormNotifierProvider(add(EntryKind.planned)),
      );
      final nextMonth = container.read(
        entryFormNotifierProvider(
          add(EntryKind.extra, const YearMonth(2026, 11)),
        ),
      );

      expect(extra.memberId, 'owner');
      expect(extra.date, DateTime(2026, 10, 15));
      expect(planned.date, isNull);
      expect(planned.paid, isFalse);
      expect(nextMonth.date, isNull);
    });

    test('달력에서 고른 날로 열면 그 날짜로 시작하고, 종류를 바꿔도 유지한다(고정 지출은 지급 전)', () async {
      final container = await ready();
      final provider = entryFormNotifierProvider(
        EntryFormArgs.add(
          kind: EntryKind.extra,
          month: october,
          date: DateTime(2026, 10, 18, 21, 30),
        ),
      );
      container.listen(provider, (_, _) {});

      expect(container.read(provider).date, DateTime(2026, 10, 18));
      container.read(provider.notifier).selectKind(EntryKind.planned);
      expect(container.read(provider).date, isNull);
      container.read(provider.notifier).selectKind(EntryKind.income);
      expect(container.read(provider).date, DateTime(2026, 10, 18));
    });

    test('초대로 들어온 사람의 새 항목은 상대 자리로 시작한다', () async {
      final container = await ready(
        ledger: const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner-uid',
          roles: {'me': MemberRole.editor},
        ),
      );

      expect(
        container.read(entryFormNotifierProvider(add(EntryKind.extra))),
        isA<EntryFormState>().having((s) => s.memberId, 'memberId', 'partner'),
      );
    });

    test('추가 지출을 저장하면 보고 있는 달에 더하고 저장 결과로 닫힌다', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      final states = recordStates(container, provider);
      container.read(provider.notifier)
        ..selectMember(MemberSlot.partner)
        ..selectPaymentMethod('p-account');

      await container
          .read(provider.notifier)
          .save(amount: '186,000', title: ' 마트 장보기 ', memo: ' ');

      expect(entries.added, [
        (
          ledgerId: 'l1',
          month: october,
          draft: EntryDraft(
            kind: EntryKind.extra,
            memberId: 'partner',
            amount: 186000,
            title: '마트 장보기',
            paymentMethodId: 'p-account',
            date: DateTime(2026, 10, 15),
          ),
          uid: 'me',
        ),
      ]);
      expect(states.map((s) => s.pending), [
        null,
        null,
        EntryFormAction.save,
        null,
      ]);
      expect(states.last.outcome, EntryFormOutcome.saved);
    });

    test('그달에 처음 넣는 항목이면 가계부의 달 목록에 그달을 더하고, 이미 있으면 다시 더하지 않는다', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(
        entries: entries,
        ledger: Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {const YearMonth(2026, 9)},
        ),
      );
      Future<void> saveExtra() async {
        final provider = entryFormNotifierProvider(add(EntryKind.extra));
        recordStates(container, provider);
        container.read(provider.notifier).selectPaymentMethod('p-account');
        await container
            .read(provider.notifier)
            .save(amount: '5,000', title: '간식', memo: '');
      }

      await saveExtra();
      await pumpEventQueue();
      expect(entries.recordedMonths, [october]);
      expect(container.read(currentLedgerProvider)?.months, {
        const YearMonth(2026, 9),
        october,
      });

      await saveExtra();
      expect(entries.recordedMonths, [october]);
    });

    test('달 목록을 아직 모으지 않은 가계부면 더하지 않는다(모을 때 같이 찾는다)', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(add(EntryKind.income));
      recordStates(container, provider);

      await container
          .read(provider.notifier)
          .save(amount: '3,000,000', title: '월급', memo: '');

      expect(entries.added, hasLength(1));
      expect(entries.recordedMonths, isEmpty);
    });

    test('화면을 연 뒤 지금 가계부가 다른 가계부로 바뀌면 그 가계부에 저장하지 않고 알린다', () async {
      final ledgers = FakeLedgerRepository([mine]);
      final entries = FakeEntriesRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
        entries: entries,
      );
      await loadSignedInUser(container);
      container.listen(myLedgersProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      container.listen(provider, (_, _) {});

      // 화면을 연 가계부(l1)가 빠지고 다른 가계부(l2)가 지금 가계부가 됐다.
      ledgers.replaceAll([
        const Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentLedgerProvider)?.id, 'l2');

      await container
          .read(provider.notifier)
          .save(amount: '5,000', title: '간식', memo: '');

      expect(entries.added, isEmpty);
      expect(container.read(provider).failure, EntryFormFailure.ledgerChanged);
    });

    test('연결이 없어도 새 항목은 저장된다', () async {
      final entries = FakeEntriesRepository()..offline = true;
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(add(EntryKind.income));
      recordStates(container, provider);

      await container
          .read(provider.notifier)
          .save(amount: '3,000,000', title: '월급', memo: '');

      expect(entries.added.single.draft.kind, EntryKind.income);
      expect(container.read(provider).outcome, EntryFormOutcome.saved);
    });

    test('꼭 필요한 칸이 비어 있으면 저장하지 않고 칸마다 문제를 알린다', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(entries: entries);
      final planned = entryFormNotifierProvider(add(EntryKind.planned));
      final extra = entryFormNotifierProvider(add(EntryKind.extra));
      final bill = entryFormNotifierProvider(add(EntryKind.cardBill));
      for (final provider in [planned, extra, bill]) {
        recordStates(container, provider);
        await container
            .read(provider.notifier)
            .save(amount: '', title: '  ', memo: '');
      }

      // 고정 지출은 금액을 비워 둘 수 있다(금액 미정).
      expect(container.read(planned).problems, {
        EntryProblem.titleMissing,
        EntryProblem.categoryMissing,
        EntryProblem.paymentMethodMissing,
        EntryProblem.dueDayMissing,
      });
      expect(container.read(extra).problems, {
        EntryProblem.amountMissing,
        EntryProblem.titleMissing,
        EntryProblem.paymentMethodMissing,
      });
      // 카드 지출은 제목이 없다.
      expect(container.read(bill).problems, {
        EntryProblem.amountMissing,
        EntryProblem.cardMissing,
      });
      expect(entries.added, isEmpty);
    });

    test('고정 수입은 받기 전으로 시작하고, 금액·내용·매달 예정일이 없으면 저장하지 않는다', () async {
      final templates = FakeTemplatesRepository();
      final container = await ready(templates: templates);
      final provider = entryFormNotifierProvider(add(EntryKind.fixedIncome));
      recordStates(container, provider);

      expect(container.read(provider).date, isNull);
      await container
          .read(provider.notifier)
          .save(amount: '', title: '', memo: '');

      // 고정 지출과 달리 금액을 비워 둘 수 없고, 분류·결제수단은 묻지 않는다.
      expect(container.read(provider).problems, {
        EntryProblem.amountMissing,
        EntryProblem.titleMissing,
        EntryProblem.dueDayMissing,
      });
      expect(templates.added, isEmpty);
    });

    test('칸을 고치거나 고르면 그 칸의 문제만 지운다', () async {
      final container = await ready();
      final provider = entryFormNotifierProvider(add(EntryKind.planned));
      recordStates(container, provider);
      final notifier = container.read(provider.notifier);
      await notifier.save(amount: '', title: '', memo: '');

      notifier
        ..textEdited(EntryTextField.title)
        ..selectCategory('c-living')
        ..selectDueDay(25);

      expect(container.read(provider).problems, {
        EntryProblem.paymentMethodMissing,
      });
      expect(container.read(provider).dueDay, 25);
    });

    test('종류를 바꾸면 누가·결제수단은 남기고 분류·날짜는 그 종류의 처음 값으로 돌린다', () async {
      final container = await ready();
      final provider = entryFormNotifierProvider(add(EntryKind.planned));
      recordStates(container, provider);
      container.read(provider.notifier)
        ..selectMember(MemberSlot.partner)
        ..selectCategory('c-living')
        ..selectPaymentMethod('p-account')
        ..setPaid(true)
        ..selectKind(EntryKind.extra);

      expect(
        container.read(provider),
        EntryFormState(
          kind: EntryKind.extra,
          memberId: 'partner',
          paymentMethodId: 'p-account',
          date: DateTime(2026, 10, 15),
        ),
      );

      container.read(provider.notifier).selectKind(EntryKind.cardBill);
      expect(container.read(provider).paymentMethodId, isNull);
    });

    test('지급 완료를 켜면 오늘로 채우고, 그달 밖이면 그달 첫날·말일로 채우며, 끄면 비운다', () async {
      final container = await ready();
      DateTime? paidDate(YearMonth month) {
        final provider = entryFormNotifierProvider(
          add(EntryKind.planned, month),
        );
        recordStates(container, provider);
        container.read(provider.notifier).setPaid(true);
        return container.read(provider).date;
      }

      expect(paidDate(october), DateTime(2026, 10, 15));
      expect(paidDate(const YearMonth(2026, 9)), DateTime(2026, 9, 30));
      expect(paidDate(const YearMonth(2026, 11)), DateTime(2026, 11, 1));

      final provider = entryFormNotifierProvider(add(EntryKind.planned));
      container.read(provider.notifier).setPaid(false);
      expect(container.read(provider).paid, isFalse);
    });

    test('날짜를 고르면 시각을 버리고, 비우면 날짜가 없다', () async {
      final container = await ready();
      final provider = entryFormNotifierProvider(add(EntryKind.extra));
      recordStates(container, provider);
      final notifier = container.read(provider.notifier);

      notifier.selectDate(DateTime(2026, 10, 3, 13, 20));
      expect(container.read(provider).date, DateTime(2026, 10, 3));
      // 그달 가계부의 기간 밖 날은 고르지 않는다(시트를 연 동안 기간이 바뀐 경우). 고른 날은 그대로다.
      notifier.selectDate(DateTime(2026, 11, 1));
      expect(container.read(provider).date, DateTime(2026, 10, 3));
      notifier.clearDate();
      expect(container.read(provider).date, isNull);
    });

    test('저장 중에 다시 누르면 무시한다', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(add(EntryKind.income));
      recordStates(container, provider);
      final notifier = container.read(provider.notifier);

      await Future.wait([
        notifier.save(amount: '1000', title: '용돈', memo: ''),
        notifier.save(amount: '1000', title: '용돈', memo: ''),
      ]);

      expect(entries.added, hasLength(1));
    });

    test('예상 못 한 오류면 스낵바로 알릴 실패를 켜고, 알린 뒤 끈다', () async {
      final container = await ready(
        entries: FakeEntriesRepository()..failNextWrite = true,
      );
      final provider = entryFormNotifierProvider(add(EntryKind.income));
      recordStates(container, provider);
      final notifier = container.read(provider.notifier);

      await notifier.save(amount: '1000', title: '용돈', memo: '');
      expect(container.read(provider).failure, EntryFormFailure.save);
      expect(container.read(provider).outcome, isNull);

      notifier.failureShown();
      expect(container.read(provider).failure, isNull);
      expect(container.read(provider).busy, isFalse);
    });
  });

  group('고치기와 휴지통', () {
    FakeEntriesRepository withRent() => FakeEntriesRepository({
      october: const MonthLedger(plannedExpenses: [rent]),
    });

    EntryFormArgs edit() => EntryFormArgs.edit(entry: rent, month: october);

    test(
      '반복 설정 목록을 늦게 받은 뒤 상대가 매달 예정일을 바꿔도, 처음 받은 날을 다시 고른 것은 바꾼 것이 아니다',
      () async {
        ExpenseTemplate rentOn(int dueDay) => ExpenseTemplate(
          id: rent.id,
          title: rent.title,
          amount: 200000,
          categoryId: rent.categoryId,
          paymentMethodId: rent.paymentMethodId,
          memberId: rent.memberId,
          dueDay: dueDay,
        );
        final scheduled = PlannedExpense(
          id: rent.id,
          categoryId: rent.categoryId,
          memberId: rent.memberId,
          title: rent.title,
          paymentMethodId: rent.paymentMethodId,
          amount: 200000,
          dueOn: DateTime(2026, 10, 25),
        );
        final templates = FakeTemplatesRepository([rentOn(25)]);
        final entries = FakeEntriesRepository({
          october: MonthLedger(plannedExpenses: [scheduled]),
        });
        final container = await ready(entries: entries, templates: templates);
        // 반복 설정 목록을 아직 받지 않은 채 화면을 연다.
        final provider = entryFormNotifierProvider(
          EntryFormArgs.edit(entry: scheduled, month: october),
        );
        recordStates(container, provider);
        // 목록이 늦게 와서 화면에 매달 25일이 보인다.
        expect(
          (await container.read(templatesProvider.future)).single.dueDay,
          25,
        );

        // 그사이 상대가 매달 24일로 저장했다.
        templates.put([rentOn(24)]);
        entries.putFixed(
          october,
          rent.id,
          rentOn(24).draftFor(october, holidays: const Holidays()),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(templatesProvider).value?.single.dueDay, 24);

        // 나는 보이던 25일을 다시 누르고 저장한다.
        final notifier = container.read(provider.notifier)..selectDueDay(25);
        await notifier.save(amount: '200000', title: '관리비', memo: '');

        expect(templates.templates.single.dueDay, 24);
        // 상대가 저장한 그달 예정일 그대로다. 10/24는 토요일이라 그 전 영업일인 10/23이다.
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
      },
    );

    test('있는 항목의 값으로 시작하고, 종류는 바꿀 수 없다', () async {
      final container = await ready(entries: withRent());
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      container.read(provider.notifier).selectKind(EntryKind.extra);

      expect(
        container.read(provider),
        const EntryFormState(
          kind: EntryKind.planned,
          memberId: 'partner',
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
        ),
      );
    });

    test('금액을 채우고 지급 완료로 고치면 같은 항목을 바꾸고 닫힌다', () async {
      final entries = withRent();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);
      final notifier = container.read(provider.notifier)..setPaid(true);

      await notifier.save(amount: '210,000', title: '관리비', memo: '10월분');

      expect(entries.updated.single.id, 'template-rent');
      expect(entries.updated.single.uid, 'me');
      final updated = entries.monthOf(october).plannedExpenses.single;
      expect(updated.amount, 210000);
      expect(updated.paidOn, DateTime(2026, 10, 15));
      expect(updated.memo, '10월분');
      expect(entries.added, isEmpty);
      expect(container.read(provider).outcome, EntryFormOutcome.saved);
    });

    test('고정 지출에서 옮긴 예정일은 고쳐도 그대로 남는다', () async {
      final scheduled = PlannedExpense(
        id: 'template-rent',
        categoryId: 'c-living',
        memberId: 'partner',
        title: '관리비',
        paymentMethodId: 'p-account',
        dueOn: DateTime(2026, 10, 31),
      );
      final entries = FakeEntriesRepository({
        october: MonthLedger(plannedExpenses: [scheduled]),
      });
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(
        EntryFormArgs.edit(entry: scheduled, month: october),
      );
      recordStates(container, provider);

      await container
          .read(provider.notifier)
          .save(amount: '210,000', title: '관리비', memo: '');

      expect(entries.updated.single.draft.dueOn, DateTime(2026, 10, 31));
      expect(
        entries.monthOf(october).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 31),
      );
    });

    test('연결이 없으면 고치지 않고 연결된 뒤에 하라고 알린다', () async {
      final entries = withRent()..offline = true;
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      await container
          .read(provider.notifier)
          .save(amount: '210,000', title: '관리비', memo: '');

      expect(entries.updated, isEmpty);
      expect(container.read(provider).failure, EntryFormFailure.offline);
      expect(container.read(provider).outcome, isNull);
    });

    test('그사이 휴지통에 들어간 항목이면 알린다', () async {
      final container = await ready(entries: FakeEntriesRepository());
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      await container
          .read(provider.notifier)
          .save(amount: '210,000', title: '관리비', memo: '');

      expect(container.read(provider).failure, EntryFormFailure.gone);
    });

    test('휴지통에 넣으면 목록에서 빠지고 휴지통 결과로 닫힌다', () async {
      final entries = withRent();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(edit());
      final states = recordStates(container, provider);

      await container.read(provider.notifier).trash();

      expect(entries.trashed, [
        (
          ledgerId: 'l1',
          month: october,
          kind: EntryKind.planned,
          id: 'template-rent',
        ),
      ]);
      expect(entries.monthOf(october).plannedExpenses, isEmpty);
      expect(states.map((s) => s.pending), [EntryFormAction.trash, null]);
      expect(states.last.outcome, EntryFormOutcome.trashed);
    });

    test('연결이 없으면 휴지통에 넣지 않고 알린다', () async {
      final entries = withRent()..offline = true;
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      await container.read(provider.notifier).trash();

      expect(entries.monthOf(october).plannedExpenses, [rent]);
      expect(container.read(provider).failure, EntryFormFailure.offline);
    });

    test('새 항목 화면에서는 휴지통에 넣을 것이 없다', () async {
      final entries = withRent();
      final container = await ready(entries: entries);
      final provider = entryFormNotifierProvider(add(EntryKind.planned));
      recordStates(container, provider);

      await container.read(provider.notifier).trash();

      expect(entries.trashed, isEmpty);
      expect(container.read(provider).pending, isNull);
    });
  });

  group('반복 설정이 있는 고정 지출', () {
    const rentTemplate = ExpenseTemplate(
      id: 'template-rent',
      title: '관리비',
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      memberId: 'partner',
      dueDay: 25,
    );

    EntryFormArgs edit() => EntryFormArgs.edit(entry: rent, month: october);

    Future<(ProviderContainer, FakeEntriesRepository, FakeTemplatesRepository)>
    withTemplate({
      List<ExpenseTemplate> templates = const [rentTemplate],
    }) async {
      final entries = FakeEntriesRepository({
        october: const MonthLedger(plannedExpenses: [rent]),
      });
      final fake = FakeTemplatesRepository(templates);
      final container = await ready(entries: entries, templates: fake);
      return (container, entries, fake);
    }

    test('id가 같아도 종류가 다른 반복 설정은 그 항목의 반복 설정이 아니다', () async {
      final (container, _, _) = await withTemplate(
        templates: [
          ExpenseTemplate(
            id: rentTemplate.id,
            kind: EntryKind.fixedIncome,
            title: '월급',
            amount: 1,
            memberId: 'owner',
            dueDay: 25,
          ),
        ],
      );
      final provider = entryFormNotifierProvider(edit());
      container.listen(templatesProvider, (_, _) {});
      final templates = await container.read(templatesProvider.future);

      expect(container.read(provider.notifier).templateOf(templates), isNull);
    });

    test('목록을 받기 전에 휴지통을 눌렀어도 반복 설정이 있으면 휴지통에 넣지 않는다', () async {
      final (container, entries, _) = await withTemplate();
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      await container.read(provider.notifier).trash();

      expect(entries.trashed, isEmpty);
      expect(container.read(provider).failure, EntryFormFailure.trash);
      expect(container.read(provider).pending, isNull);
    });

    test('그만하면 휴지통에 넣은 달과 그만하기 전 반복 설정을 결과로 남긴다', () async {
      final (container, _, templates) = await withTemplate();
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);

      await container.read(provider.notifier).stop();

      expect(templates.templates, isEmpty);
      final outcome = container.read(provider).outcome;
      expect(
        outcome,
        isA<FixedEntryStopped>()
            .having((o) => o.template, 'template', rentTemplate)
            .having((o) => o.months, 'months', [october]),
      );
    });

    test('그사이 상대가 그만했으면 gone을 알리고, 알린 뒤 끈다', () async {
      final (container, _, _) = await withTemplate(templates: const []);
      final provider = entryFormNotifierProvider(edit());
      final states = recordStates(container, provider);
      final notifier = container.read(provider.notifier);

      await notifier.stop();

      expect(states.first.pending, EntryFormAction.stop);
      expect(container.read(provider).failure, EntryFormFailure.gone);
      expect(container.read(provider).pending, isNull);
      notifier.failureShown();
      expect(container.read(provider).failure, isNull);
    });

    test('연결이 없으면 offline을 알리고 반복 설정은 그대로다', () async {
      final (container, _, templates) = await withTemplate();
      templates.offline = true;
      final provider = entryFormNotifierProvider(edit());
      recordStates(container, provider);
      final notifier = container.read(provider.notifier);

      await notifier.stop();

      expect(container.read(provider).failure, EntryFormFailure.offline);
      expect(container.read(provider).pending, isNull);
      expect(templates.templates, [rentTemplate]);
      notifier.failureShown();
      expect(container.read(provider).failure, isNull);
    });
  });
}
