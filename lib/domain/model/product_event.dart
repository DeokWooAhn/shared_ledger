import 'ledger_entries.dart';

/// 로그인한 방법.
enum LoginMethod { google, apple }

/// 앱을 어떻게 쓰는지 보려고 남기는 일. 가입 흐름에서 어디서 멈추는지와 기록하는 습관을 본다.
///
/// 정해진 선택지만 담는다. 금액·제목·메모·이름·uid·가계부 id·초대 코드는 넣지 않는다(AGENTS.md '보안·공개 저장소').
sealed class ProductEvent {
  const ProductEvent();
}

/// 로그인했다. 로그인 창을 닫은 것은 남기지 않는다.
final class LoggedIn extends ProductEvent {
  const LoggedIn(this.method);

  final LoginMethod method;

  @override
  bool operator ==(Object other) => other is LoggedIn && other.method == method;

  @override
  int get hashCode => method.hashCode;

  @override
  String toString() => 'LoggedIn($method)';
}

/// 가계부를 만들었다.
final class LedgerCreatedEvent extends ProductEvent {
  const LedgerCreatedEvent();
}

/// 초대 코드를 만들었다. 코드와 QR이 같이 보여서 무엇으로 전했는지는 알 수 없다.
final class InviteCreated extends ProductEvent {
  const InviteCreated();
}

/// 초대 코드로 상대의 가계부에 들어갔다.
final class LedgerJoined extends ProductEvent {
  const LedgerJoined();
}

/// 항목을 새로 더했다. 고치기와 자동으로 생긴 항목은 남기지 않는다.
final class EntryAdded extends ProductEvent {
  const EntryAdded(this.kind);

  final EntryKind kind;

  @override
  bool operator ==(Object other) => other is EntryAdded && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => 'EntryAdded($kind)';
}

/// 신용카드 할부를 새로 더했다. 회차가 몇 개든 한 번이다.
final class InstallmentAdded extends ProductEvent {
  const InstallmentAdded();
}

/// 달력이나 달 고르기에서 그달 가계부를 만들었다.
final class MonthAdded extends ProductEvent {
  const MonthAdded();
}

/// 화면을 열었다. [screen]은 경로의 틀이다(예: `/settings/trash`). 실제 주소가 아니라서 초대 코드 같은 값이 들어가지 않는다.
final class ScreenViewed extends ProductEvent {
  const ScreenViewed(this.screen);

  final String screen;

  @override
  bool operator ==(Object other) =>
      other is ScreenViewed && other.screen == screen;

  @override
  int get hashCode => screen.hashCode;

  @override
  String toString() => 'ScreenViewed($screen)';
}
