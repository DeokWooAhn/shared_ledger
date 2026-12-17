import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../domain/model/auth_user.dart';
import '../../domain/repository/auth_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    required FirebaseAuth auth,
    required GoogleSignIn googleSignIn,
    String? iosClientId,
  }) : _auth = auth,
       _googleSignIn = googleSignIn,
       _iosClientId = iosClientId;

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;
  final String? _iosClientId;
  Future<void>? _googleInitialization;

  /// 탈퇴 직전 [reauthenticate]에서 확인한 로그인 방법과, Apple이면 토큰을 취소할 때 쓸 인증 코드.
  SignInMethod? _reauthenticatedWith;
  String? _appleAuthorizationCode;

  /// 이번 앱 실행에서 [signInWithGoogle]·[signInWithApple]로 로그인한 방법과, Apple이면 그 로그인에서 받은 인증 코드.
  /// 다시 로그인 없이 계정을 지울 때([deleteRecentlySignedInAccount]) 쓴다. 탈퇴 전 확인([reauthenticate])의 값과는 따로 둔다.
  /// 로그아웃하거나 계정을 지우면 잊는다. 앱을 다시 켜 세션만 이어졌으면 null이다.
  SignInMethod? _signedInWith;
  String? _signInAppleCode;

  // authStateChanges()는 로그인·로그아웃 때만 값을 보낸다. 표시 이름을 바꾼 것까지 받으려고 userChanges()를 쓴다.
  @override
  Stream<AuthUser?> authStateChanges() => _auth.userChanges().map(
    (user) => user == null
        ? null
        : AuthUser(
            uid: user.uid,
            displayName: user.displayName,
            email: user.email,
            signInMethod: signInMethodOf([
              for (final info in user.providerData) info.providerId,
            ]),
          ),
  );

  @override
  Future<void> updateDisplayName(String name) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('로그인하지 않아 이름을 바꿀 계정이 없다');
    await user.updateDisplayName(name.trim());
  }

  // GoogleSignIn.initialize는 앱에서 한 번만 불러야 한다.
  Future<void> _initializeGoogle() => _googleInitialization ??= _googleSignIn
      .initialize(clientId: _iosClientId);

  @override
  Future<bool> signInWithGoogle() async {
    await _initializeGoogle();
    final GoogleSignInAccount account;
    try {
      account = await _googleSignIn.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google 로그인에서 idToken을 받지 못했습니다.');
    }
    await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    _signedInWith = SignInMethod.google;
    _signInAppleCode = null;
    return true;
  }

  @override
  Future<bool> signInWithApple() async {
    final provider = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    final UserCredential credential;
    try {
      credential = await _auth.signInWithProvider(provider);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'canceled') return false;
      rethrow;
    }
    _signedInWith = SignInMethod.apple;
    _signInAppleCode = credential.additionalUserInfo?.authorizationCode;
    return true;
  }

  @override
  Future<bool> reauthenticate() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('로그인하지 않아 다시 확인할 계정이 없다');
    final method = signInMethodOf([
      for (final info in user.providerData) info.providerId,
    ]);
    try {
      switch (method) {
        case SignInMethod.google:
          await _initializeGoogle();
          final GoogleSignInAccount account;
          try {
            account = await _googleSignIn.authenticate();
          } on GoogleSignInException catch (e) {
            if (e.code == GoogleSignInExceptionCode.canceled) return false;
            rethrow;
          }
          final idToken = account.authentication.idToken;
          if (idToken == null) {
            throw StateError('Google 로그인에서 idToken을 받지 못했습니다.');
          }
          await user.reauthenticateWithCredential(
            GoogleAuthProvider.credential(idToken: idToken),
          );
        case SignInMethod.apple:
          final credential = await user.reauthenticateWithProvider(
            AppleAuthProvider(),
          );
          _appleAuthorizationCode =
              credential.additionalUserInfo?.authorizationCode;
        case null:
          // 모르는 로그인 방법이면 다시 확인할 수 없다. 최근에 로그인했으면 지우기가 되고, 아니면 지우기가 실패한다.
          break;
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'canceled' || e.code == 'web-context-canceled') {
        return false;
      }
      if (e.code == 'user-mismatch') {
        throw const AccountDeletionException(
          AccountDeletionFailure.wrongAccount,
        );
      }
      rethrow;
    }
    _reauthenticatedWith = method;
    return true;
  }

  @override
  Future<void> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('로그인하지 않아 지울 계정이 없다');
    final method = _reauthenticatedWith;
    final appleCode = _appleAuthorizationCode;
    _reauthenticatedWith = null;
    _appleAuthorizationCode = null;
    // 토큰 취소는 지금 로그인한 사용자로 하므로 계정을 지우기 전에 한다(App Store 심사 지침의 Apple 토큰 취소).
    switch (method) {
      case SignInMethod.apple when appleCode != null:
        await _auth.revokeTokenWithAuthorizationCode(appleCode);
      case SignInMethod.google:
        await _googleSignIn.disconnect();
      case SignInMethod.apple || null:
        break;
    }
    await user.delete();
    _forgetSignIn();
  }

  @override
  Future<bool> deleteRecentlySignedInAccount() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('로그인하지 않아 지울 계정이 없다');
    final method = _signedInWith;
    // 이번 실행에서 로그인하지 않았으면(세션만 이어짐) 최근 로그인이 아니라서 다시 로그인해야 한다.
    if (method == null) return false;
    final appleCode = _signInAppleCode;
    // Apple인데 토큰을 취소할 인증 코드가 없으면 지우지 않는다. 계정을 지우고 나면 Apple 토큰을 취소할 길이 없다
    // (App Store 심사 지침). false를 돌려주면 부르는 쪽이 다시 로그인해 새 코드를 받아 [deleteAccount]로 지운다.
    if (method == SignInMethod.apple && appleCode == null) return false;
    // 토큰 취소는 지금 로그인한 사용자로 하므로 계정을 지우기 전에 한다(App Store 심사 지침의 Apple 토큰 취소).
    // Apple 인증 코드와 Firebase의 최근 로그인은 모두 약 5분이다. 지났으면 false를 돌려주고, 부르는 쪽이 다시 로그인해
    // 새 코드로 다시 취소한다(두 번 취소해도 괜찮다).
    try {
      switch (method) {
        case SignInMethod.apple:
          if (appleCode != null) {
            await _auth.revokeTokenWithAuthorizationCode(appleCode);
          }
        case SignInMethod.google:
          await _googleSignIn.disconnect();
      }
    } on FirebaseAuthException catch (e) {
      // 코드가 만료됐거나 오래된 로그인이라 거부됐으면 계정은 그대로 두고 다시 로그인하는 길로 넘긴다.
      // 그 밖의 실패(연결 등)는 다시 로그인해도 풀리지 않으니 그대로 던져 화면이 알리게 한다.
      if (_staleSignInCodes.contains(e.code)) return false;
      rethrow;
    }
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') return false;
      rethrow;
    }
    _forgetSignIn();
    return true;
  }

  // 로그아웃하거나 계정을 지우면 이번 실행의 로그인은 더 쓸 수 없다.
  void _forgetSignIn() {
    _signedInWith = null;
    _signInAppleCode = null;
  }

  @override
  Future<void> signOut() async {
    _forgetSignIn();
    if (_googleInitialization != null) {
      await _googleSignIn.signOut();
    }
    await _auth.signOut();
  }
}

/// 다시 로그인하면 풀리는 토큰 취소 실패 코드. 인증 코드가 만료됐거나 로그인이 오래됐다.
const _staleSignInCodes = {
  'invalid-credential',
  'requires-recent-login',
  'user-token-expired',
};

/// Firebase 로그인 제공자 id(`google.com`, `apple.com`)로 로그인 방법을 정한다. 아는 것이 없으면 null.
SignInMethod? signInMethodOf(List<String> providerIds) {
  for (final id in providerIds) {
    switch (id) {
      case 'google.com':
        return SignInMethod.google;
      case 'apple.com':
        return SignInMethod.apple;
    }
  }
  return null;
}
