import '../../model/product_event.dart';
import '../../repository/auth_repository.dart';
import '../../repository/product_events_repository.dart';

/// Apple로 로그인한다. 로그인했으면 true, 사용자가 로그인 창을 닫았으면 false다(실패가 아니다). iOS에서만 쓴다.
class SignInWithAppleUseCase {
  const SignInWithAppleUseCase(this._auth, this._events);

  final AuthRepository _auth;
  final ProductEventsRepository _events;

  Future<bool> call() async {
    final signedIn = await _auth.signInWithApple();
    if (signedIn) _events.log(const LoggedIn(LoginMethod.apple));
    return signedIn;
  }
}
