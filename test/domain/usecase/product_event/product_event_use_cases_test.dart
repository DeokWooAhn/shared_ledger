import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/usecases.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/product_event.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/ledger_repository.dart';

import '../../../../testing/fakes.dart';
import '../../../../testing/provider_container.dart';

// 사용 기록은 여러 영역의 UseCase가 남긴다. 홀더 공급자로 꺼내서, 공급자가 기록 저장소를 빠뜨리지 않았는지도 같이 본다.

const october = YearMonth(2026, 10);
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me', months: {});

const lunch = ExtraExpense(
  id: 'x-lunch',
  memberId: 'owner',
  title: '점심',
  paymentMethodId: 'p-account',
  amount: 9000,
);

const snack = EntryDraft(
  kind: EntryKind.extra,
  memberId: 'owner',
  amount: 3000,
  title: '간식',
  paymentMethodId: 'p-account',
);

const phone = EntryDraft(
  kind: EntryKind.planned,
  categoryId: 'c-living',
  memberId: 'owner',
  amount: 50000,
  title: '통신비',
  paymentMethodId: 'p-account',
);

void main() {
  late FakeProductEventsRepository events;
  late FakeAuthRepository auth;
  late FakeLedgerRepository ledgers;
  late ProviderContainer container;

  setUp(() {
    events = FakeProductEventsRepository();
    auth = FakeAuthRepository();
    ledgers = FakeLedgerRepository([mine]);
    container = createContainer(
      auth: auth,
      ledgers: ledgers,
      entries: FakeEntriesRepository({
        october: const MonthLedger(extraExpenses: [lunch]),
      }),
      productEvents: events,
    );
  });

  group('로그인', () {
    test('로그인한 방법을 남긴다', () async {
      final useCases = container.read(authUseCasesProvider);

      await useCases.signInWithGoogle();
      await useCases.signInWithApple();

      expect(events.logged, const [
        LoggedIn(LoginMethod.google),
        LoggedIn(LoginMethod.apple),
      ]);
    });

    test('로그인 창을 닫으면 남기지 않는다', () async {
      auth.cancelNextSignIn = true;

      expect(
        await container.read(authUseCasesProvider).signInWithGoogle(),
        isFalse,
      );
      expect(events.logged, isEmpty);
    });
  });

  group('가계부', () {
    test('가계부를 만들면 남기고, 만들지 못하면 남기지 않는다', () async {
      final create = container.read(ledgerUseCasesProvider).createLedger;
      Future<void> call({int startDay = 1}) => create(
        name: '우리 가계부',
        owner: const AuthUser(uid: 'me'),
        firstMonth: october,
        monthStartDay: startDay,
      );

      await call(startDay: 29);
      ledgers.failNextCreate = true;
      await expectLater(call(), throwsA(isA<Exception>()));
      expect(events.logged, isEmpty);

      await call();
      expect(events.logged, [isA<LedgerCreatedEvent>()]);
    });

    test('초대 코드를 만들면 남기고, 만들지 못하면 남기지 않는다', () async {
      Future<void> call() => container
          .read(ledgerUseCasesProvider)
          .createInvite(
            ledgerId: 'l1',
            role: MemberRole.editor,
            createdBy: 'me',
          );

      ledgers.failNextInvite = true;
      await expectLater(call(), throwsA(isA<Exception>()));
      expect(events.logged, isEmpty);

      await call();
      expect(events.logged, [isA<InviteCreated>()]);
    });

    test('초대 코드로 들어가면 남기고, 들어가지 못하면 남기지 않는다', () async {
      ledgers.joinable['ABCD2345'] = (
        ledger: const Ledger(id: 'l2', name: '바다네 가계부', ownerUid: 'partner'),
        role: MemberRole.editor,
      );
      final join = container.read(ledgerUseCasesProvider).joinLedger;

      ledgers.nextJoinFailure = JoinFailure.expired;
      expect(await join(input: 'ABCD2345', uid: 'me'), isNotNull);
      expect(events.logged, isEmpty);

      expect(await join(input: 'ABCD2345', uid: 'me'), isNull);
      expect(events.logged, [isA<LedgerJoined>()]);
    });
  });

  group('항목', () {
    test('새 항목은 종류를 남기고, 입력 문제가 있거나 고치기면 남기지 않는다', () async {
      final save = container.read(entryUseCasesProvider).saveEntry;

      final problems = await save(
        ledger: mine,
        month: october,
        draft: const EntryDraft(kind: EntryKind.extra, memberId: 'owner'),
        uid: 'me',
      );
      expect(problems, isNotEmpty);
      expect(events.logged, isEmpty);

      await save(ledger: mine, month: october, draft: snack, uid: 'me');
      expect(events.logged, const [EntryAdded(EntryKind.extra)]);

      await save(
        ledger: mine,
        month: october,
        original: lunch,
        draft: snack,
        uid: 'me',
      );
      expect(events.logged, hasLength(1));
    });

    test('고정 지출은 종류를 남기고, 예정일이 없으면 남기지 않는다', () async {
      final add = container.read(templateUseCasesProvider).addFixedEntry;

      await add(
        ledger: mine,
        month: october,
        entry: phone,
        dueDay: null,
        uid: 'me',
      );
      expect(events.logged, isEmpty);

      await add(
        ledger: mine,
        month: october,
        entry: phone,
        dueDay: 21,
        uid: 'me',
      );
      expect(events.logged, const [EntryAdded(EntryKind.planned)]);
    });

    test('할부는 회차와 상관없이 한 번 남기고, 입력 문제가 있으면 남기지 않는다', () async {
      Future<void> call({required int months}) => container
          .read(installmentUseCasesProvider)
          .addInstallment(
            ledger: mine,
            month: october,
            entry: const EntryDraft(
              kind: EntryKind.extra,
              memberId: 'owner',
              amount: 600000,
              title: '냉장고',
              paymentMethodId: 'p-card',
            ),
            months: months,
            fee: 0,
            freeMonths: 0,
            paidByCard: true,
            uid: 'me',
          );

      await call(months: 1);
      expect(events.logged, isEmpty);

      await call(months: 6);
      expect(events.logged, [isA<InstallmentAdded>()]);
    });
  });

  test('그달 가계부를 만들면 남긴다', () async {
    await container
        .read(monthUseCasesProvider)
        .addMonth(
          ledgerId: 'l1',
          month: const YearMonth(2026, 11),
          uid: 'me',
          templates: () async => const [],
          startDay: 1,
        );

    expect(events.logged, [isA<MonthAdded>()]);
  });

  test('연 화면을 남긴다', () {
    container.read(productEventUseCasesProvider).logScreenView('/stats');

    expect(events.screens, ['/stats']);
  });
}
