import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/analytics/firebase_product_events_repository.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/product_event.dart';

void main() {
  // 콘솔의 보고서가 이 이름으로 쌓인다. 바꾸면 앞의 기록과 이어지지 않으므로 글자를 그대로 못 박는다.
  test('이벤트마다 정해진 이름과 값으로 바꾼다', () {
    final expected = <ProductEvent, (String, Map<String, Object>)>{
      LoggedIn(LoginMethod.google): ('login', {'method': 'google'}),
      LoggedIn(LoginMethod.apple): ('login', {'method': 'apple'}),
      LedgerCreatedEvent(): ('ledger_created', {}),
      InviteCreated(): ('invite_created', {}),
      LedgerJoined(): ('ledger_joined', {}),
      EntryAdded(EntryKind.income): ('entry_added', {'kind': 'income'}),
      EntryAdded(EntryKind.fixedIncome): (
        'entry_added',
        {'kind': 'fixed_income'},
      ),
      EntryAdded(EntryKind.planned): ('entry_added', {'kind': 'fixed_expense'}),
      EntryAdded(EntryKind.extra): ('entry_added', {'kind': 'extra_expense'}),
      EntryAdded(EntryKind.cardBill): ('entry_added', {'kind': 'card_bill'}),
      InstallmentAdded(): ('entry_added', {'kind': 'installment'}),
      MonthAdded(): ('month_added', {}),
      ScreenViewed('/settings/trash'): (
        'screen_view',
        {'screen_name': '/settings/trash'},
      ),
    };

    for (final MapEntry(key: event, value: (name, parameters))
        in expected.entries) {
      final actual = analyticsEventOf(event);
      expect(actual.name, name, reason: '$event');
      expect(actual.parameters, parameters, reason: '$event');
    }
  });
}
