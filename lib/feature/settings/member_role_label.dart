import '../../domain/model/ledger.dart';

/// 화면에 보이는 역할 이름.
String memberRoleLabel(MemberRole role) => switch (role) {
  MemberRole.owner => '관리자',
  MemberRole.editor => '편집자',
  MemberRole.viewer => '보기 전용',
};
