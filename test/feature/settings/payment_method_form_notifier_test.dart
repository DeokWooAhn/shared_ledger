import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/name_problem.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/settings/payment_method_form_notifier.dart';
import 'package:shared_ledger/feature/settings/setting_form.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const account = PaymentMethod(
  id: 'p-account',
  name: '공동 통장',
  kind: PaymentKind.account,
);
const skyCard = PaymentMethod(
  id: 'p-sky',
  name: '하늘 카드',
  kind: PaymentKind.card,
);

/// 로그인하고 가계부와 결제수단까지 받은 컨테이너.
Future<ProviderContainer> ready(
  FakeSettingsRepository settings, {
  Ledger ledger = mine,
  FakeLedgerRepository? ledgers,
  FakeEntriesRepository? entries,
}) async {
  final container = createContainer(
    auth: FakeAuthRepository(signedIn: me),
    ledgers: ledgers ?? FakeLedgerRepository([ledger]),
    settings: settings,
    entries: entries,
  );
  await loadSignedInUser(container);
  container
    ..listen(myLedgersProvider, (_, _) {})
    ..listen(paymentMethodsProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  await container.read(paymentMethodsProvider.future);
  return container;
}

FakeSettingsRepository settingsWith() =>
    FakeSettingsRepository(paymentMethods: const [account, skyCard]);

(PaymentMethodFormNotifier, List<PaymentMethodFormState>) notifierOf(
  ProviderContainer container,
  PaymentMethodFormArgs args,
) {
  final states = recordStates(
    container,
    paymentMethodFormNotifierProvider(args),
  );
  return (
    container.read(paymentMethodFormNotifierProvider(args).notifier),
    states,
  );
}

void main() {
  test('새 결제수단은 종류를 고르지 않은 채로, 고치기는 그 종류로 시작한다', () async {
    final container = await ready(settingsWith());

    expect(
      container.read(
        paymentMethodFormNotifierProvider(const PaymentMethodFormArgs.add()),
      ),
      const PaymentMethodFormState(),
    );
    expect(
      container
          .read(
            paymentMethodFormNotifierProvider(
              const PaymentMethodFormArgs.edit(skyCard),
            ),
          )
          .kind,
      PaymentKind.card,
    );
  });

  group('더하기', () {
    test('카드를 골라 이름과 함께 맨 뒤에 더한다', () async {
      final settings = settingsWith();
      final container = await ready(settings);
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.add(),
      );

      notifier.selectKind(PaymentKind.card);
      await notifier.save(' 바다 카드 ');

      expect(settings.addedPaymentMethods, [
        (
          ledgerId: 'l1',
          draft: (name: '바다 카드', kind: PaymentKind.card),
          order: 2,
          uid: 'me',
        ),
      ]);
      expect(states.last.outcome, SettingFormOutcome.saved);
      expect(settings.paymentMethods.last.kind, PaymentKind.card);
    });

    test('종류를 고르지 않거나 이름이 겹치면 둘 다 알리고 쓰지 않는다', () async {
      final settings = settingsWith();
      final container = await ready(settings);
      const args = PaymentMethodFormArgs.add();
      final (notifier, _) = notifierOf(container, args);

      await notifier.save('하늘 카드');

      expect(
        container.read(paymentMethodFormNotifierProvider(args)),
        const PaymentMethodFormState(
          problem: NameProblem.taken,
          kindMissing: true,
        ),
      );
      expect(settings.addedPaymentMethods, isEmpty);

      // 종류를 고르면 그 안내만 지우고, 이름 문제는 남는다.
      notifier.selectKind(PaymentKind.account);
      expect(
        container.read(paymentMethodFormNotifierProvider(args)),
        const PaymentMethodFormState(
          kind: PaymentKind.account,
          problem: NameProblem.taken,
        ),
      );
    });

    test('이름이 20자를 넘으면 쓰지 않는다', () async {
      final settings = settingsWith();
      final container = await ready(settings);
      const args = PaymentMethodFormArgs.add();
      final (notifier, _) = notifierOf(container, args);

      notifier.selectKind(PaymentKind.card);
      await notifier.save('카' * 21);

      expect(
        container.read(paymentMethodFormNotifierProvider(args)).problem,
        NameProblem.tooLong,
      );
      expect(settings.addedPaymentMethods, isEmpty);
    });
  });

  group('고치기', () {
    test('이름만 바꾸고 종류는 바꿀 수 없다', () async {
      final settings = settingsWith();
      final container = await ready(settings);
      const args = PaymentMethodFormArgs.edit(skyCard);
      final (notifier, states) = notifierOf(container, args);

      notifier.selectKind(PaymentKind.account);
      await notifier.save('하늘 체크카드');

      expect(settings.renamedPaymentMethods, [
        (ledgerId: 'l1', id: 'p-sky', name: '하늘 체크카드', uid: 'me'),
      ]);
      expect(settings.paymentMethods.last, isA<PaymentMethod>());
      expect(settings.paymentMethods.last.kind, PaymentKind.card);
      expect(states.last.outcome, SettingFormOutcome.saved);
    });

    test('숨기면 hidden 결과로 닫히고, 연결이 없으면 offline으로 남는다', () async {
      final settings = settingsWith();
      final container = await ready(settings);
      final (hide, hideStates) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      settings.offline = true;
      await hide.setHidden(true);
      expect(hideStates.last.failure, SettingFormFailure.offline);
      expect(settings.hiddenChanges, isEmpty);

      settings.offline = false;
      await hide.setHidden(true);
      expect(settings.hiddenChanges, [
        (collection: 'paymentMethods', id: 'p-sky', hidden: true, uid: 'me'),
      ]);
      expect(hideStates.last.outcome, SettingFormOutcome.hidden);
    });
  });

  group('지우기', () {
    const october = YearMonth(2026, 10);
    // 항목 있는 달 목록을 모은 가계부. 달 목록이 없으면(mine) 어느 달을 볼지 몰라 지우지 않는다.
    final collected = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {october},
    );
    // 10월에 하늘 카드로 쓴 추가 지출이 있다.
    FakeEntriesRepository usedInOctober() => FakeEntriesRepository({
      october: const MonthLedger(
        extraExpenses: [
          ExtraExpense(
            id: 'e1',
            memberId: 'owner',
            title: '점심',
            paymentMethodId: 'p-sky',
            amount: 12000,
          ),
        ],
      ),
    });

    test('어디에도 쓰지 않았으면 지우는 중을 거쳐 deleted 결과로 닫힌다', () async {
      final settings = settingsWith();
      final container = await ready(settings, ledger: collected);
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      await notifier.delete();

      expect(settings.deletedPaymentMethods, [
        (ledgerId: 'l1', id: 'p-sky', uid: 'me'),
      ]);
      expect(states, [
        const PaymentMethodFormState(
          kind: PaymentKind.card,
          pending: SettingFormAction.delete,
        ),
        const PaymentMethodFormState(
          kind: PaymentKind.card,
          outcome: SettingFormOutcome.deleted,
        ),
      ]);
    });

    test('쓴 항목이 있으면 지우지 않고 inUse를 알리며, 이름을 고치면 그 안내를 지운다', () async {
      final settings = settingsWith();
      final container = await ready(
        settings,
        ledger: collected,
        entries: usedInOctober(),
      );
      const args = PaymentMethodFormArgs.edit(skyCard);
      final (notifier, _) = notifierOf(container, args);

      await notifier.delete();

      expect(settings.deletedPaymentMethods, isEmpty);
      expect(
        container.read(paymentMethodFormNotifierProvider(args)),
        const PaymentMethodFormState(
          kind: PaymentKind.card,
          deleteProblem: PaymentMethodDeleteProblem.inUse,
        ),
      );

      notifier.nameEdited();
      expect(
        container.read(paymentMethodFormNotifierProvider(args)).deleteProblem,
        isNull,
      );
    });

    test('화면이 받은 달 목록이 옛것이어도 서버의 새 달 항목이 쓰면 지우지 않는다', () async {
      const november = YearMonth(2026, 11);
      final settings = settingsWith();
      final ledgers = FakeLedgerRepository([collected]);
      // 상대 기기가 11월에 하늘 카드로 적었다. 서버의 달 목록에는 11월이 있지만 내 구독은 아직 10월만 안다.
      final entries = FakeEntriesRepository({
        november: const MonthLedger(
          extraExpenses: [
            ExtraExpense(
              id: 'e2',
              memberId: 'partner',
              title: '저녁',
              paymentMethodId: 'p-sky',
              amount: 30000,
            ),
          ],
        ),
      });
      final container = await ready(
        settings,
        ledgers: ledgers,
        entries: entries,
      );
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      ledgers.addMonth('l1', november);
      expect(container.read(currentLedgerProvider)?.months, {october});
      await notifier.delete();

      expect(states.last.deleteProblem, PaymentMethodDeleteProblem.inUse);
      expect(settings.deletedPaymentMethods, isEmpty);
      expect(entries.inUseChecks.single.months, contains(november));
    });

    test('달 목록을 아직 모으지 않은 가계부면 지우지 않고 monthsUnknown을 알린다', () async {
      final settings = settingsWith();
      final entries = FakeEntriesRepository();
      final container = await ready(settings, entries: entries);
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      await notifier.delete();

      expect(
        states.last.deleteProblem,
        PaymentMethodDeleteProblem.monthsUnknown,
      );
      expect(entries.inUseChecks, isEmpty);
      expect(settings.deletedPaymentMethods, isEmpty);
    });

    test('쓴 적을 확인할 연결이 없으면 offline으로 남고 지우지 않는다', () async {
      final settings = settingsWith();
      final entries = FakeEntriesRepository();
      final container = await ready(
        settings,
        ledger: collected,
        entries: entries,
      );
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      entries.offline = true;
      await notifier.delete();

      expect(states.last.failure, SettingFormFailure.offline);
      expect(states.last.outcome, isNull);
      expect(settings.deletedPaymentMethods, isEmpty);
    });

    test('그사이 없어졌으면 gone, 예상 못 한 실패면 delete 실패로 남는다', () async {
      final settings = settingsWith();
      final container = await ready(settings, ledger: collected);
      final (notifier, states) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      settings.failNextWrite = true;
      await notifier.delete();
      expect(states.last.failure, SettingFormFailure.delete);

      settings.put(paymentMethods: const [account]);
      await notifier.delete();
      expect(states.last.failure, SettingFormFailure.gone);
      expect(settings.deletedPaymentMethods, isEmpty);
    });

    test('지우는 중에 두 번 눌러도 한 번만 확인하고 지운다', () async {
      final settings = settingsWith();
      final entries = FakeEntriesRepository();
      final container = await ready(
        settings,
        ledger: collected,
        entries: entries,
      );
      final (notifier, _) = notifierOf(
        container,
        const PaymentMethodFormArgs.edit(skyCard),
      );

      await Future.wait([notifier.delete(), notifier.delete()]);

      expect(entries.inUseChecks, hasLength(1));
      expect(settings.deletedPaymentMethods, hasLength(1));
    });
  });
}
