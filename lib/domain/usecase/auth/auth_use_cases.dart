import '../../repository/auth_repository.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/push_repository.dart';
import 'delete_account_use_case.dart';
import 'sign_in_with_apple_use_case.dart';
import 'sign_in_with_google_use_case.dart';
import 'sign_out_use_case.dart';
import 'update_display_name_use_case.dart';
import 'watch_auth_user_use_case.dart';

/// 로그인·로그아웃·탈퇴·닉네임 UseCase 묶음. 로그인 상태 공급자, 로그인 화면, 닉네임 화면, 로그아웃 도우미, 계정 화면이 읽는다.
class AuthUseCases {
  AuthUseCases(
    AuthRepository auth,
    LedgerRepository ledgers,
    PushRepository push,
  ) : watchAuthUser = WatchAuthUserUseCase(auth),
      signInWithGoogle = SignInWithGoogleUseCase(auth),
      signInWithApple = SignInWithAppleUseCase(auth),
      updateDisplayName = UpdateDisplayNameUseCase(auth),
      signOut = SignOutUseCase(auth, push),
      deleteAccount = DeleteAccountUseCase(auth, ledgers, push);

  final WatchAuthUserUseCase watchAuthUser;
  final SignInWithGoogleUseCase signInWithGoogle;
  final SignInWithAppleUseCase signInWithApple;
  final UpdateDisplayNameUseCase updateDisplayName;
  final SignOutUseCase signOut;
  final DeleteAccountUseCase deleteAccount;
}
