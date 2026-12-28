import '../../repository/auth_repository.dart';
import '../../repository/deletion_feedback_repository.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/notifications_repository.dart';
import '../../repository/product_events_repository.dart';
import '../../repository/push_repository.dart';
import 'cancel_sign_up_use_case.dart';
import 'delete_account_use_case.dart';
import 'sign_in_with_apple_use_case.dart';
import 'sign_in_with_google_use_case.dart';
import 'sign_out_use_case.dart';
import 'update_display_name_use_case.dart';
import 'watch_auth_user_use_case.dart';

/// 로그인·로그아웃·탈퇴·닉네임·회원가입 취소 UseCase 묶음. 로그인 상태 공급자, 로그인 화면,
/// 닉네임 화면(닉네임 저장·회원가입 취소), 로그아웃 도우미, 회원 탈퇴 화면이 읽는다.
class AuthUseCases {
  AuthUseCases(
    AuthRepository auth,
    LedgerRepository ledgers,
    PushRepository push,
    DeletionFeedbackRepository deletionFeedback,
    NotificationsRepository notifications, {
    ProductEventsRepository events = const NoProductEventsRepository(),
  }) : watchAuthUser = WatchAuthUserUseCase(auth),
       signInWithGoogle = SignInWithGoogleUseCase(auth, events),
       signInWithApple = SignInWithAppleUseCase(auth, events),
       updateDisplayName = UpdateDisplayNameUseCase(auth),
       signOut = SignOutUseCase(auth, push),
       deleteAccount = DeleteAccountUseCase(
         auth,
         ledgers,
         push,
         deletionFeedback,
         notifications,
       ),
       cancelSignUp = CancelSignUpUseCase(auth, push, notifications);

  final WatchAuthUserUseCase watchAuthUser;
  final SignInWithGoogleUseCase signInWithGoogle;
  final SignInWithAppleUseCase signInWithApple;
  final UpdateDisplayNameUseCase updateDisplayName;
  final SignOutUseCase signOut;
  final DeleteAccountUseCase deleteAccount;
  final CancelSignUpUseCase cancelSignUp;
}
