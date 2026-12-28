import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';

import '../../domain/model/ledger_entries.dart';
import '../../domain/model/product_event.dart';
import '../../domain/repository/product_events_repository.dart';

/// [ProductEventsRepository]의 Google Analytics 구현.
///
/// 사용자를 알아볼 값은 보내지 않는다. `setUserId`와 `setUserProperty`를 쓰지 않는다.
class FirebaseProductEventsRepository implements ProductEventsRepository {
  /// [onFailure]는 남기지 못한 까닭을 받는다. 사용자가 하던 일은 그대로 이어진다.
  const FirebaseProductEventsRepository(
    this._analytics, {
    required this.onFailure,
  });

  final FirebaseAnalytics _analytics;
  final void Function(Exception error) onFailure;

  /// 수집을 켜거나 끈다. 네이티브 기본값은 꺼짐이고(AndroidManifest.xml, Info.plist), 고른 값은 기기에 남는다.
  /// 꺼져 있으면 [log]로 남긴 것도 SDK가 버린다.
  void setEnabled(bool enabled) =>
      _send(() => _analytics.setAnalyticsCollectionEnabled(enabled));

  @override
  void log(ProductEvent event) {
    final (:name, :parameters) = analyticsEventOf(event);
    _send(() => _analytics.logEvent(name: name, parameters: parameters));
  }

  // 기다리지 않는다. 플랫폼 채널이 부른 차례를 지키므로 켜기 바로 뒤에 남긴 것도 켜진 다음에 들어간다.
  void _send(Future<void> Function() call) => unawaited(_quietly(call));

  Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on Exception catch (e) {
      onFailure(e);
    }
  }
}

/// [event]의 Google Analytics 이벤트 이름과 값. 콘솔의 보고서가 이 이름으로 쌓이므로 바꾸면 앞의 기록과 이어지지 않는다.
({String name, Map<String, Object> parameters}) analyticsEventOf(
  ProductEvent event,
) => switch (event) {
  LoggedIn(:final method) => (
    name: 'login',
    parameters: {
      'method': switch (method) {
        LoginMethod.google => 'google',
        LoginMethod.apple => 'apple',
      },
    },
  ),
  LedgerCreatedEvent() => (name: 'ledger_created', parameters: {}),
  InviteCreated() => (name: 'invite_created', parameters: {}),
  LedgerJoined() => (name: 'ledger_joined', parameters: {}),
  EntryAdded(:final kind) => (
    name: 'entry_added',
    parameters: {
      'kind': switch (kind) {
        EntryKind.income => 'income',
        EntryKind.fixedIncome => 'fixed_income',
        EntryKind.planned => 'fixed_expense',
        EntryKind.extra => 'extra_expense',
        EntryKind.cardBill => 'card_bill',
      },
    },
  ),
  InstallmentAdded() => (
    name: 'entry_added',
    parameters: {'kind': 'installment'},
  ),
  MonthAdded() => (name: 'month_added', parameters: {}),
  ScreenViewed(:final screen) => (
    name: 'screen_view',
    parameters: {'screen_name': screen},
  ),
};
