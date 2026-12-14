import '../../model/member.dart';
import '../../model/name_problem.dart';
import '../../repository/auth_repository.dart';

/// 닉네임 화면에서 정한 이름을 로그인 계정의 표시 이름으로 저장한다.
///
/// 이름표 이름과 같은 규칙으로 검사하고([nameProblemOf], [memberNameMaxLength]자까지), 문제가 있으면 쓰지 않고 그 문제를 돌려준다.
/// 저장한 이름은 새 가계부의 내 이름표(`CreateLedgerUseCase`)와, 초대로 들어간 가계부의 내 이름표(`JoinLedgerUseCase`)에 쓰인다.
/// 저장하지 못하면 저장소의 실패를 그대로 던진다.
class UpdateDisplayNameUseCase {
  const UpdateDisplayNameUseCase(this._auth);

  final AuthRepository _auth;

  Future<NameProblem?> call(String name) async {
    final problem = nameProblemOf(name, maxLength: memberNameMaxLength);
    if (problem != null) return problem;
    await _auth.updateDisplayName(name.trim());
    return null;
  }
}
