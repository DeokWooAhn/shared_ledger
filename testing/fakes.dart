import 'dart:async';
import 'dart:typed_data';

import 'package:shared_ledger/domain/repository/activity_repository.dart';
import 'package:shared_ledger/domain/activity/activity_summary.dart';
import 'package:shared_ledger/domain/repository/auth_repository.dart';
import 'package:shared_ledger/domain/repository/deletion_feedback_repository.dart';
import 'package:shared_ledger/domain/repository/entries_repository.dart';
import 'package:shared_ledger/domain/repository/entry_preferences_repository.dart';
import 'package:shared_ledger/domain/repository/holidays_repository.dart';
import 'package:shared_ledger/domain/repository/installments_repository.dart';
import 'package:shared_ledger/domain/repository/ledger_repository.dart';
import 'package:shared_ledger/domain/repository/member_photo_repository.dart';
import 'package:shared_ledger/domain/repository/notifications_repository.dart';
import 'package:shared_ledger/domain/repository/product_events_repository.dart';
import 'package:shared_ledger/domain/repository/push_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/repository/templates_repository.dart';
import 'package:shared_ledger/domain/repository/theme_mode_repository.dart';
import 'package:shared_ledger/domain/model/activity.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';
import 'package:shared_ledger/domain/model/app_theme_mode.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/deletion_feedback.dart';
import 'package:shared_ledger/domain/model/entry_edit.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/domain/model/invite.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/product_event.dart';
import 'package:shared_ledger/domain/model/trashed_entry.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

import 'provider_container.dart' show testNow;

/// 쓸 때마다 변경 기록을 남기는 가짜 저장소. [activity]가 있으면 실제 저장소와 같은 요약으로 남긴다.
///
/// `pumpApp`·`createContainer`가 같은 [FakeActivityRepository]를 이어 준다.
mixin LogsActivity {
  FakeActivityRepository? activity;

  /// 남긴 기록의 id. [activity]가 없으면 null.
  String? logActivity(ActivityDraft draft, String uid) =>
      activity?.log(draft, uid: uid);
}

/// 화면 테스트용 가짜 로그인. 로그인하면 [signInAs]로 바뀐다.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({AuthUser? signedIn}) : _user = signedIn;

  AuthUser? _user;
  final _changes = StreamController<AuthUser?>.broadcast();
  AuthUser signInAs = const AuthUser(uid: 'me');
  bool cancelNextSignIn = false;

  /// true면 다음 로그인이 오류로 실패한다(취소와 다름).
  bool failNextSignIn = false;

  /// true면 다음 로그아웃이 실패한다.
  bool failNextSignOut = false;
  int googleCalls = 0;
  int appleCalls = 0;
  int signOutCalls = 0;

  /// true면 다음 다시 로그인(탈퇴 전 확인)을 사용자가 취소한다.
  bool cancelNextReauth = false;

  /// true면 다음 다시 로그인에서 다른 계정을 고른다([AccountDeletionFailure.wrongAccount]).
  bool wrongAccountOnReauth = false;

  /// true면 다음 계정 지우기가 오류로 실패한다.
  bool failNextDelete = false;
  int reauthCalls = 0;
  int deleteCalls = 0;

  /// 값을 넣으면 계정을 지우기 전에 이것이 끝나기를 기다린다. 탈퇴하는 동안의 화면을 보는 테스트가 쓴다.
  Future<void>? holdDelete;
  bool _reauthenticated = false;

  /// true면 다시 로그인 없이 지우기([deleteRecentlySignedInAccount])가 계정을 그대로 두고 false다.
  /// 앱을 다시 켜 세션만 이어졌거나 로그인이 오래된 경우를 흉내 낸다. 스위치가 아니라 상태라 저절로 꺼지지 않는다.
  bool needsReauthToDelete = false;
  int recentDeleteCalls = 0;

  /// 바꾼 표시 이름 기록(앞뒤 공백을 뺀 것).
  final displayNames = <String>[];

  /// true면 다음 표시 이름 바꾸기가 오류로 실패한다.
  bool failNextDisplayName = false;

  /// 값을 넣으면 표시 이름 바꾸기는 바로 끝나고, 새 이름의 사용자는 이것이 끝난 뒤에야 [authStateChanges]로 보낸다.
  /// 실제 기기에서 저장이 끝난 뒤 로그인 사용자 흐름이 늦게 오는 순서를 흉내 낸다.
  Future<void>? holdDisplayNameEvent;

  @override
  Stream<AuthUser?> authStateChanges() async* {
    yield _user;
    yield* _changes.stream;
  }

  /// 실제처럼 로그인하지 않았으면 [StateError]이고, 바꾸면 새 이름의 사용자를 [authStateChanges]로 보낸다.
  @override
  Future<void> updateDisplayName(String name) async {
    final user = _user;
    if (user == null) throw StateError('로그인하지 않아 이름을 바꿀 계정이 없다');
    if (failNextDisplayName) {
      failNextDisplayName = false;
      throw FakeFailure('updateDisplayName failed');
    }
    displayNames.add(name.trim());
    final renamed = AuthUser(
      uid: user.uid,
      displayName: name.trim(),
      email: user.email,
      signInMethod: user.signInMethod,
    );
    final hold = holdDisplayNameEvent;
    if (hold == null) {
      _set(renamed);
    } else {
      unawaited(hold.then((_) => _set(renamed)));
    }
  }

  @override
  Future<bool> signInWithGoogle() async {
    googleCalls++;
    return _signIn();
  }

  @override
  Future<bool> signInWithApple() async {
    appleCalls++;
    return _signIn();
  }

  Future<bool> _signIn() async {
    if (failNextSignIn) {
      failNextSignIn = false;
      throw FakeFailure('sign-in failed');
    }
    if (cancelNextSignIn) return false;
    _set(signInAs);
    return true;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (failNextSignOut) {
      failNextSignOut = false;
      throw FakeFailure('sign-out failed');
    }
    _set(null);
  }

  @override
  Future<bool> reauthenticate() async {
    reauthCalls++;
    if (cancelNextReauth) {
      cancelNextReauth = false;
      return false;
    }
    if (wrongAccountOnReauth) {
      wrongAccountOnReauth = false;
      throw const AccountDeletionException(AccountDeletionFailure.wrongAccount);
    }
    _reauthenticated = true;
    return true;
  }

  /// 실제처럼 바로 전에 다시 로그인했어야 지운다. 지우면 로그아웃 상태가 된다.
  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    if (!_reauthenticated) {
      throw StateError('다시 로그인하지 않고 계정을 지우려 했다');
    }
    _reauthenticated = false;
    await holdDelete;
    if (failNextDelete) {
      failNextDelete = false;
      throw FakeFailure('delete failed');
    }
    _set(null);
  }

  /// 실제처럼 로그인하지 않았으면 [StateError]다. [needsReauthToDelete]면 아무것도 하지 않고 false,
  /// 아니면 [deleteAccount]처럼 [holdDelete]를 기다리고 [failNextDelete]면 실패하며, 지우면 로그아웃 상태가 된다.
  @override
  Future<bool> deleteRecentlySignedInAccount() async {
    recentDeleteCalls++;
    if (_user == null) throw StateError('로그인하지 않아 지울 계정이 없다');
    if (needsReauthToDelete) return false;
    await holdDelete;
    if (failNextDelete) {
      failNextDelete = false;
      throw FakeFailure('delete failed');
    }
    _set(null);
    return true;
  }

  void _set(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }
}

/// 가짜 저장소가 흉내 내는 예상 밖 실패(네트워크 오류 등). 실제 저장소의 `FirebaseException`처럼 [Exception]이라
/// Notifier가 화면용 실패로 바꾼다. 프로그래밍 오류(`StateError` 같은 [Error])와 섞이지 않게 따로 둔다.
class FakeFailure implements Exception {
  const FakeFailure(this.message);

  final String message;

  @override
  String toString() => 'FakeFailure($message)';
}

/// 화면 테스트용 가짜 가계부 저장소.
class FakeLedgerRepository with LogsActivity implements LedgerRepository {
  FakeLedgerRepository([List<Ledger> initial = const []])
    : _ledgers = [...initial];

  final List<Ledger> _ledgers;
  final _changes = StreamController<void>.broadcast();
  final created =
      <
        ({String name, String ownerUid, String ownerName, YearMonth firstMonth})
      >[];

  /// 만들 때 넘겨받은 한 달의 시작일. [created]와 같은 순서다.
  final createdStartDays = <int>[];
  final invites = <({String ledgerId, MemberRole role, String createdBy})>[];
  final joins = <({String code, String uid})>[];

  /// 참여할 수 있는 초대 코드 → 들어갈 가계부와 받을 역할.
  final joinable = <String, ({Ledger ledger, MemberRole role})>{};

  /// 값을 넣으면 다음 참여가 이 이유로 실패한다.
  JoinFailure? nextJoinFailure;

  /// 이 횟수만큼 참여가 서버에 닿지 못한 것처럼 [JoinFailure.offline]으로 실패한다.
  /// 실제 저장소처럼 가계부를 바꾸기 전(초대 코드를 읽을 때) 실패해서 아무것도 바뀌지 않는다.
  int offlineJoins = 0;

  /// true면 다음 호출이 네트워크 오류처럼 [JoinLedgerException]이 아닌 오류로 실패한다.
  bool failNextCreate = false;
  bool failNextInvite = false;
  bool failNextJoin = false;

  /// 내 이름표 자리를 물은 기록([mySlotIn]).
  final slotReads = <({String ledgerId, String uid})>[];

  /// true면 다음 자리 묻기가 가계부를 읽지 못한 것처럼(연결 없음 등) null을 돌려준다.
  bool failNextSlotRead = false;

  /// 값을 넣으면 다음 자리 묻기가 읽기 전에 이것을 한 번 부른다. 참여한 사이 관리자가 나간 것처럼 흉내 낼 때 쓴다.
  Future<void> Function()? beforeNextSlotRead;

  /// 가계부 이름을 바꾼 기록.
  final renames = <({String ledgerId, String name})>[];

  /// true면 연결이 없는 것처럼 이름 바꾸기가 [SettingsWriteFailure.offline]으로 실패한다.
  bool offline = false;

  /// true면 다음 이름 바꾸기가 [SettingsWriteException]이 아닌 오류로 실패한다.
  bool failNextRename = false;

  /// 가계부에서 나간 기록.
  final leaves = <({String ledgerId, String uid})>[];

  /// 한 달의 시작일을 바꾼 기록([setMonthStartDay]). 가계부 문서를 쓴 것만 남는다(같은 값이면 쓰지 않는다).
  final monthStartDays = <({String ledgerId, int startDay, String uid})>[];

  /// 시작일 바꾸기에서 예정일 다시 정하기까지 마친 기록([setMonthStartDay]). 넘겨받은 시작일·달·반복 설정 id·공휴일과
  /// 실제로 예정일을 바꾼 개수를 남긴다. 같은 값이라 가계부 문서를 쓰지 않은 것도 남고, 실패한 것은 남지 않는다.
  final redates =
      <
        ({
          String ledgerId,
          int startDay,
          List<YearMonth> months,
          List<String> templateIds,
          Holidays holidays,
          int changed,
          String uid,
        })
      >[];

  /// 값을 넣으면 시작일 바꾸기([setMonthStartDay])가 이것이 끝날 때까지 기다린다. 저장이 겹치는 경우를 흉내 낸다.
  Future<void>? holdMonthStartDay;

  /// 시작일을 바꿀 때 예정일을 같은 트랜잭션처럼 다시 정할 가짜 항목 저장소. 항목 저장소에 이 저장소를 이으면
  /// (`FakeEntriesRepository.ledgers`, [linkActivity]) 같이 이어진다. 반복 설정은 그 항목 저장소의 `templateSource`에서 읽는다.
  FakeEntriesRepository? entries;

  /// true면 다음 나가기가 [SettingsWriteException]이 아닌 오류로 실패한다.
  bool failNextLeave = false;

  /// 값을 넣으면 [watchMyLedgers]가 서버의 지금 목록 대신 이것을 낸다. 다른 기기에서 바뀐 것을 아직 받지 못한
  /// 기기 캐시를 흉내 낸다. [fetchMyLedgers]는 그대로 서버의 목록을 읽는다.
  List<Ledger>? cachedLedgers;

  /// true면 다음 [fetchMyLedgers]만 서버에 닿지 못해 [SettingsWriteFailure.offline]으로 실패한다.
  bool failNextFetch = false;

  static Never _fail(String what) => throw FakeFailure('$what failed');

  /// 그사이 가계부 목록이 바뀐 것처럼(나간 가계부가 빠지거나 다른 가계부가 앞에 오거나) 목록을 [ledgers]로 바꾼다.
  void replaceAll(List<Ledger> ledgers) {
    _ledgers
      ..clear()
      ..addAll(ledgers);
    _changes.add(null);
  }

  // 실제 가계부처럼 같은 id의 문서를 바꾼다.
  static Ledger _copy(
    Ledger ledger, {
    String? name,
    String? ownerUid,
    Map<String, MemberRole>? roles,
    MemberSlot? ownerSlot,
    Set<YearMonth>? months,
    int? monthStartDay,
  }) => Ledger(
    id: ledger.id,
    name: name ?? ledger.name,
    ownerUid: ownerUid ?? ledger.ownerUid,
    roles: roles ?? ledger.roles,
    ownerSlot: ownerSlot ?? ledger.ownerSlot,
    createdAt: ledger.createdAt,
    months: months ?? ledger.months,
    monthStartDay: monthStartDay ?? ledger.monthStartDay,
  );

  /// 처음 모아 적은 항목 있는 달([recordMonths] 호출).
  final recordedMonths = <({String ledgerId, Set<YearMonth> months})>[];

  /// 실제 arrayUnion처럼 [ledgerId] 가계부의 달 목록에 [month]를 더한다. 목록이 없었으면 새로 생긴다.
  /// 가짜 항목 저장소가 항목을 더하면서 부른다.
  void addMonth(String ledgerId, YearMonth month) {
    final index = _ledgers.indexWhere((l) => l.id == ledgerId);
    if (index < 0) return;
    final ledger = _ledgers[index];
    _ledgers[index] = _copy(ledger, months: {...?ledger.months, month});
    _changes.add(null);
  }

  List<Ledger> _of(String uid, {bool cached = false}) =>
      ((cached ? cachedLedgers : null) ?? _ledgers)
          .where((l) => l.memberUids.contains(uid))
          .toList();

  @override
  Future<List<Ledger>> fetchMyLedgers(String uid) async {
    if (offline || failNextFetch) {
      failNextFetch = false;
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
    return _of(uid);
  }

  /// 실제 구독처럼 첫 값을 보내기 전에 변경을 듣기 시작한다. 첫 값 바로 뒤에 바뀐 것(달 목록 더하기)도 놓치지 않는다.
  @override
  Stream<List<Ledger>> watchMyLedgers(String uid) {
    StreamSubscription<void>? changes;
    late final StreamController<List<Ledger>> controller;
    controller = StreamController<List<Ledger>>(
      onListen: () {
        changes = _changes.stream.listen(
          (_) => controller.add(_of(uid, cached: true)),
        );
        controller.add(_of(uid, cached: true));
      },
      // 취소를 기다리게 하지 않는다. 방송 구독의 취소 Future는 위젯 테스트의 가짜 시간 밖에서 끝나서
      // 돌려주면 `.first`가 테스트 안에서 끝나지 않는다.
      onCancel: () {
        final subscription = changes;
        if (subscription != null) unawaited(subscription.cancel());
      },
    );
    return controller.stream;
  }

  @override
  Future<String> create({
    required String name,
    required String ownerUid,
    required String ownerName,
    required YearMonth firstMonth,
    int monthStartDay = ledgerCalendarStartDay,
  }) async {
    if (failNextCreate) {
      failNextCreate = false;
      _fail('create');
    }
    created.add((
      name: name,
      ownerUid: ownerUid,
      ownerName: ownerName,
      firstMonth: firstMonth,
    ));
    createdStartDays.add(monthStartDay);
    final id = 'ledger-${created.length}';
    _ledgers.add(
      Ledger(
        id: id,
        name: name,
        ownerUid: ownerUid,
        months: {firstMonth},
        monthStartDay: monthStartDay,
      ),
    );
    _changes.add(null);
    return id;
  }

  @override
  Future<Invite> createInvite({
    required String ledgerId,
    required MemberRole role,
    required String createdBy,
  }) async {
    if (failNextInvite) {
      failNextInvite = false;
      _fail('createInvite');
    }
    invites.add((ledgerId: ledgerId, role: role, createdBy: createdBy));
    return Invite(
      code: 'TESTCODE${invites.length}A',
      ledgerId: ledgerId,
      role: role,
      expiresAt: DateTime(2026, 10, 28, 15, 5),
    );
  }

  /// 실제 저장소처럼 들어간 가계부 id만 돌려준다. 내 자리는 [mySlotIn]으로 묻는다.
  @override
  Future<String> joinWithInvite({
    required String code,
    required String uid,
  }) async {
    joins.add((code: code, uid: uid));
    if (failNextJoin) {
      failNextJoin = false;
      _fail('joinWithInvite');
    }
    if (offlineJoins > 0) {
      offlineJoins--;
      throw const JoinLedgerException(JoinFailure.offline);
    }
    final failure = nextJoinFailure;
    nextJoinFailure = null;
    if (failure != null) throw JoinLedgerException(failure);
    final target = joinable[code];
    if (target == null) throw const JoinLedgerException(JoinFailure.notFound);
    // 실제 저장소처럼: 이미 있는 가계부면 그 문서를 바꾸고, 두 명이 찼거나 이미 구성원이면
    // 보안 규칙이 거부하므로 unavailable로 실패한다.
    final index = _ledgers.indexWhere((l) => l.id == target.ledger.id);
    final current = index >= 0 ? _ledgers[index] : target.ledger;
    if (current.isFull || current.memberUids.contains(uid)) {
      throw const JoinLedgerException(JoinFailure.unavailable);
    }
    final joined = _copy(current, roles: {...current.roles, uid: target.role});
    if (index >= 0) {
      _ledgers[index] = joined;
    } else {
      _ledgers.add(joined);
    }
    _changes.add(null);
    return joined.id;
  }

  /// 실제 저장소처럼 지금 가계부 문서에서 [Ledger.slotOf]로 자리를 찾는다. 가계부가 없거나 구성원이 아니면 null,
  /// [failNextSlotRead]면 읽지 못한 것처럼 null이다. [beforeNextSlotRead]가 있으면 읽기 전에 한 번 부른다.
  @override
  Future<MemberSlot?> mySlotIn({
    required String ledgerId,
    required String uid,
  }) async {
    final before = beforeNextSlotRead;
    beforeNextSlotRead = null;
    if (before != null) await before();
    slotReads.add((ledgerId: ledgerId, uid: uid));
    if (failNextSlotRead) {
      failNextSlotRead = false;
      return null;
    }
    return _ledgers.where((l) => l.id == ledgerId).firstOrNull?.slotOf(uid);
  }

  @override
  Future<void> rename({
    required String ledgerId,
    required String name,
    required String uid,
  }) async {
    if (failNextRename) {
      failNextRename = false;
      _fail('rename');
    }
    if (offline) {
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
    final index = _ledgers.indexWhere((l) => l.id == ledgerId);
    if (index < 0) {
      throw const SettingsWriteException(SettingsWriteFailure.notFound);
    }
    renames.add((ledgerId: ledgerId, name: name));
    final before = _ledgers[index].name;
    _ledgers[index] = _copy(_ledgers[index], name: name.trim());
    _changes.add(null);
    logActivity(ledgerRenameActivity(from: before, to: name), uid);
  }

  /// 실제 저장소처럼 관리자만 바꾼다. 관리자가 아니면 규칙이 거부한 것처럼 [FakeFailure]로 실패한다.
  /// 1(달력대로)은 실제처럼 필드를 지워서 다시 읽으면 1이다. 변경 기록은 남기지 않는다.
  ///
  /// 실제처럼 한 트랜잭션이다: 실패하면 시작일도 예정일도 바꾸지 않는다. 예정일은 잇는 항목 저장소([entries])의
  /// 지금 항목을, 반복 설정은 그 `templateSource`의 지금 값을 보고 다시 정한다(없어진 반복 설정은 건너뛴다).
  /// 지금 시작일과 같으면 가계부는 쓰지 않는다([monthStartDays]에 남지 않는다).
  @override
  Future<void> setMonthStartDay({
    required String ledgerId,
    required int startDay,
    required String uid,
    List<YearMonth> redateMonths = const [],
    List<String> templateIds = const [],
    Holidays holidays = const Holidays(),
  }) async {
    await holdMonthStartDay;
    if (offline) {
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
    final index = _ledgers.indexWhere((l) => l.id == ledgerId);
    if (index < 0) {
      throw const SettingsWriteException(SettingsWriteFailure.notFound);
    }
    final ledger = _ledgers[index];
    if (!ledger.canChangeMonthStartDay(uid) ||
        monthStartDayProblemOf(startDay) != null) {
      throw FakeFailure('setMonthStartDay permission-denied');
    }
    final changed = redateMonths.isEmpty || templateIds.isEmpty
        ? 0
        : _redate(redateMonths, templateIds, holidays, startDay);
    redates.add((
      ledgerId: ledgerId,
      startDay: startDay,
      months: redateMonths,
      templateIds: templateIds,
      holidays: holidays,
      changed: changed,
      uid: uid,
    ));
    if (startDay == ledger.monthStartDay) return;
    monthStartDays.add((ledgerId: ledgerId, startDay: startDay, uid: uid));
    _ledgers[index] = _copy(ledger, monthStartDay: startDay);
    _changes.add(null);
  }

  // 실제처럼 지금 항목으로 다시 보고, 휴지통에 있거나 지급·받음 완료했거나 자동 완료된 적이 있거나 예정일이 같으면
  // 건너뛴다([redatesFixed]). 예정일만 바꾸고 바꾼 개수를 돌려준다.
  int _redate(
    List<YearMonth> months,
    List<String> templateIds,
    Holidays holidays,
    int startDay,
  ) {
    final entries =
        this.entries ?? (throw StateError('entries를 잇지 않았다(linkActivity)'));
    final source =
        entries.templateSource ??
        (throw StateError('templateSource를 잇지 않았다(linkActivity)'));
    var changed = 0;
    for (final id in templateIds) {
      final template = source.templates.where((t) => t.id == id).firstOrNull;
      if (template == null) continue;
      for (final month in months) {
        final dueOn = template.dueOn(
          month,
          holidays: holidays,
          startDay: startDay,
        );
        final entry = entries.liveFixed(month, template.kind, id);
        if (entry == null || !redatesFixed(entry, dueOn)) continue;
        entries.putFixed(
          month,
          id,
          fixedEntryDueOn(EntryDraft.of(entry), dueOn),
        );
        changed++;
      }
    }
    return changed;
  }

  /// 실제 저장소처럼 초대로 들어온 사람은 빠지고, 관리자는 남은 사람에게 관리자를 넘기며(이름표 자리는 그대로),
  /// 혼자 쓰던 관리자가 나가면 가계부가 없어진다(서버 함수가 지운다). 상대를 두고 나가는 관리자·편집자만 기록을 남긴다.
  @override
  Future<LeaveOutcome> leave({
    required String ledgerId,
    required String uid,
  }) async {
    if (failNextLeave) {
      failNextLeave = false;
      _fail('leave');
    }
    if (offline) {
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
    final index = _ledgers.indexWhere((l) => l.id == ledgerId);
    final ledger = index < 0 ? null : _ledgers[index];
    final outcome = ledger?.leaveOutcomeOf(uid);
    if (ledger == null || outcome == null) {
      throw const SettingsWriteException(SettingsWriteFailure.notFound);
    }
    leaves.add((ledgerId: ledgerId, uid: uid));
    switch (outcome) {
      case LeaveOutcome.memberLeaves:
        _ledgers[index] = _copy(ledger, roles: {...ledger.roles}..remove(uid));
      case LeaveOutcome.handsOver:
        _ledgers[index] = _copy(
          ledger,
          ownerUid: ledger.roles.keys.first,
          roles: const {},
          ownerSlot: ledger.ownerSlot.other,
        );
      case LeaveOutcome.closes:
        _ledgers.removeAt(index);
    }
    _changes.add(null);
    if (ledger.roleOf(uid)?.canWrite ?? false) {
      if (ledgerLeaveActivity(outcome) case final draft?) {
        logActivity(draft, uid);
      }
    }
    return outcome;
  }

  @override
  Future<void> recordMonths({
    required String ledgerId,
    required Iterable<YearMonth> months,
  }) async {
    if (offline) throw FakeFailure('recordMonths offline');
    final index = _ledgers.indexWhere((l) => l.id == ledgerId);
    if (index < 0) return;
    recordedMonths.add((ledgerId: ledgerId, months: {...months}));
    // 실제처럼 그사이 더해진 달은 지우지 않고 합친다.
    final ledger = _ledgers[index];
    _ledgers[index] = _copy(ledger, months: {...?ledger.months, ...months});
    _changes.add(null);
  }
}

/// 화면 테스트용 가짜 설정 저장소. 어느 가계부를 물어도 같은 설정을 돌려준다.
/// 이름표의 프로필 사진만 가계부·자리마다 따로 둔다([photoOf], [setPhoto]). 이름을 바꿔도 사진은 그대로다.
///
/// 실제 저장소처럼 쓰기는 모두 [offline]이면 [SettingsWriteFailure.offline]으로 실패하고,
/// 없는 분류·결제수단을 고치면 [SettingsWriteFailure.notFound]로 실패한다. 이름표는 없으면 새로 만든다.
/// 쓴 값은 실제 저장소처럼 이름 앞뒤 공백을 빼고 목록에 들어가 구독 중인 곳에 다시 알린다.
class FakeSettingsRepository with LogsActivity implements SettingsRepository {
  FakeSettingsRepository({
    List<Member> members = const [
      Member(slot: MemberSlot.owner, name: '하늘'),
      Member(slot: MemberSlot.partner, name: '바다'),
    ],
    List<Category> categories = const [
      Category(id: 'c-principal', name: '대출원금', countsAsSaving: true),
      Category(id: 'c-spending', name: '소비'),
    ],
    List<PaymentMethod> paymentMethods = const [
      PaymentMethod(id: 'p-account', name: '공동 통장', kind: PaymentKind.account),
    ],
  }) : _members = [...members],
       _categories = [...categories],
       _paymentMethods = [...paymentMethods];

  final List<Member> _members;
  final List<Category> _categories;
  final List<PaymentMethod> _paymentMethods;
  final _changes = StreamController<void>.broadcast();

  // 가계부·자리별 사진 포인터. 값이 null이면 그 가계부에서 사진을 지운 것이다(넘겨받은 이름표의 사진보다 앞선다).
  final _photos = <(String, MemberSlot), MemberPhoto?>{};

  /// 구독한 가계부 id. 읽기 비용을 확인할 때 쓴다.
  final watched = <String>[];

  /// 쓴 기록. 더한 분류·결제수단은 넘겨받은 순서(order)도 남긴다.
  final renamedMembers =
      <({String ledgerId, MemberSlot slot, String name, String uid})>[];
  final addedCategories =
      <({String ledgerId, CategoryDraft draft, int order, String uid})>[];
  final updatedCategories =
      <({String ledgerId, String id, CategoryDraft draft, String uid})>[];
  final addedPaymentMethods =
      <({String ledgerId, PaymentMethodDraft draft, int order, String uid})>[];
  final renamedPaymentMethods =
      <({String ledgerId, String id, String name, String uid})>[];

  /// 숨기거나 다시 보이게 한 기록. [collection]은 `categories`·`paymentMethods`.
  final hiddenChanges =
      <({String collection, String id, bool hidden, String uid})>[];

  /// 지운 결제수단 기록.
  final deletedPaymentMethods = <({String ledgerId, String id, String uid})>[];

  /// true면 연결이 없는 것처럼 모든 쓰기가 실패한다.
  bool offline = false;

  /// true면 다음 쓰기가 [SettingsWriteException]이 아닌 오류(권한 등)로 실패한다.
  bool failNextWrite = false;

  List<Member> get members => List.unmodifiable(_members);
  List<Category> get categories => List.unmodifiable(_categories);
  List<PaymentMethod> get paymentMethods => List.unmodifiable(_paymentMethods);

  /// 그사이 상대가 바꾼 것처럼 목록을 바꾼다. 넘긴 것만 바꾸고 구독 중인 곳에 다시 알린다.
  void put({
    List<Member>? members,
    List<Category>? categories,
    List<PaymentMethod>? paymentMethods,
  }) {
    if (members != null) _replace(_members, members);
    if (categories != null) _replace(_categories, categories);
    if (paymentMethods != null) _replace(_paymentMethods, paymentMethods);
    _changes.add(null);
  }

  static void _replace<T>(List<T> target, List<T> values) => target
    ..clear()
    ..addAll(values);

  // 구독을 시작하자마자 바뀜을 듣는다(FakeTemplatesRepository.watchTemplates와 같다).
  Stream<T> _watch<T>(String ledgerId, T Function() current) {
    watched.add(ledgerId);
    return Stream.multi((controller) {
      controller.add(current());
      final changes = _changes.stream.listen((_) => controller.add(current()));
      controller.onCancel = changes.cancel;
    });
  }

  @override
  Stream<List<Member>> watchMembers(String ledgerId) =>
      _watch(ledgerId, () => membersOf(ledgerId));

  /// [ledgerId] 가계부의 이름표. 그 가계부에서 바꾼 사진을 붙인다.
  List<Member> membersOf(String ledgerId) => [
    for (final member in _members)
      if (_photos.containsKey((ledgerId, member.slot)))
        Member(
          slot: member.slot,
          name: member.name,
          photo: _photos[(ledgerId, member.slot)],
        )
      else
        member,
  ];

  /// [ledgerId] 가계부의 [slot] 이름표가 가리키는 사진.
  MemberPhoto? photoOf(String ledgerId, MemberSlot slot) =>
      membersOf(ledgerId).where((m) => m.slot == slot).firstOrNull?.photo;

  /// [ledgerId] 가계부의 [slot] 이름표가 [photo]를 가리키게 한다(null이면 사진 없음). 상대가 바꾼 것처럼 쓸 수도 있다.
  /// 이름표가 없으면 실제처럼 역할 이름으로 만든다. 구독 중인 곳에 다시 알린다.
  void setPhoto(String ledgerId, MemberSlot slot, MemberPhoto? photo) {
    if (!_members.any((m) => m.slot == slot)) {
      _members
        ..add(Member(slot: slot, name: memberIn(const [], slot).name))
        ..sort((a, b) => a.slot.index.compareTo(b.slot.index));
    }
    _photos[(ledgerId, slot)] = photo;
    _changes.add(null);
  }

  @override
  Stream<List<Category>> watchCategories(String ledgerId) =>
      _watch(ledgerId, () => categories);

  @override
  Stream<List<PaymentMethod>> watchPaymentMethods(String ledgerId) =>
      _watch(ledgerId, () => paymentMethods);

  // 이름표를 마지막으로 고친 사람. 실제 문서의 updatedBy다.
  final _memberEditors = <MemberSlot, String>{};

  /// 실제처럼 이름표를 마지막으로 고친 사람이 이미 [uid]면 바꾸지 않고 false. 바꾸면 [renameMember]처럼 [renamedMembers]에 남긴다.
  @override
  Future<bool> nameJoinedSlot({
    required String ledgerId,
    required MemberSlot slot,
    required String name,
    required String uid,
  }) async {
    _checkOnline();
    if (_memberEditors[slot] == uid) return false;
    await renameMember(ledgerId: ledgerId, slot: slot, name: name, uid: uid);
    return true;
  }

  @override
  Future<void> renameMember({
    required String ledgerId,
    required MemberSlot slot,
    required String name,
    required String uid,
  }) async {
    _checkOnline();
    renamedMembers.add((ledgerId: ledgerId, slot: slot, name: name, uid: uid));
    _memberEditors[slot] = uid;
    final renamed = Member(slot: slot, name: name.trim());
    put(
      members: [
        for (final s in MemberSlot.values)
          if (s == slot)
            renamed
          else if (_members.where((m) => m.slot == s).firstOrNull
              case final member?)
            member,
      ],
    );
  }

  @override
  Future<String> addCategory({
    required String ledgerId,
    required CategoryDraft draft,
    required int order,
    required String uid,
  }) async {
    _checkOnline();
    addedCategories.add((
      ledgerId: ledgerId,
      draft: draft,
      order: order,
      uid: uid,
    ));
    final id = 'category-new-${addedCategories.length}';
    logActivity(
      categoryActivity(ActivityAction.categoryCreate, draft.name),
      uid,
    );
    put(
      categories: [
        ..._categories,
        Category(
          id: id,
          name: draft.name.trim(),
          countsAsSaving: draft.countsAsSaving,
        ),
      ],
    );
    return id;
  }

  @override
  Future<void> updateCategory({
    required String ledgerId,
    required String id,
    required CategoryDraft draft,
    required String uid,
  }) async {
    _checkOnline();
    final old = _existing(_categories, (c) => c.id == id);
    updatedCategories.add((ledgerId: ledgerId, id: id, draft: draft, uid: uid));
    logActivity(
      categoryUpdateActivity(
        fromName: old.name,
        fromSaving: old.countsAsSaving,
        name: draft.name,
        countsAsSaving: draft.countsAsSaving,
      ),
      uid,
    );
    put(
      categories: [
        for (final category in _categories)
          category.id == id
              ? Category(
                  id: id,
                  name: draft.name.trim(),
                  countsAsSaving: draft.countsAsSaving,
                  hidden: old.hidden,
                )
              : category,
      ],
    );
  }

  @override
  Future<void> setCategoryHidden({
    required String ledgerId,
    required String id,
    required bool hidden,
    required String uid,
  }) async {
    _checkOnline();
    final old = _existing(_categories, (c) => c.id == id);
    hiddenChanges.add((
      collection: 'categories',
      id: id,
      hidden: hidden,
      uid: uid,
    ));
    logActivity(
      categoryActivity(
        hidden ? ActivityAction.categoryHide : ActivityAction.categoryShow,
        old.name,
      ),
      uid,
    );
    put(
      categories: [
        for (final category in _categories)
          category.id == id
              ? Category(
                  id: id,
                  name: old.name,
                  countsAsSaving: old.countsAsSaving,
                  hidden: hidden,
                )
              : category,
      ],
    );
  }

  @override
  Future<String> addPaymentMethod({
    required String ledgerId,
    required PaymentMethodDraft draft,
    required int order,
    required String uid,
  }) async {
    _checkOnline();
    addedPaymentMethods.add((
      ledgerId: ledgerId,
      draft: draft,
      order: order,
      uid: uid,
    ));
    final id = 'method-new-${addedPaymentMethods.length}';
    logActivity(
      paymentMethodActivity(
        ActivityAction.paymentMethodCreate,
        draft.name,
        draft.kind,
      ),
      uid,
    );
    put(
      paymentMethods: [
        ..._paymentMethods,
        PaymentMethod(id: id, name: draft.name.trim(), kind: draft.kind),
      ],
    );
    return id;
  }

  @override
  Future<void> renamePaymentMethod({
    required String ledgerId,
    required String id,
    required String name,
    required String uid,
  }) async {
    _checkOnline();
    final old = _existing(_paymentMethods, (m) => m.id == id);
    renamedPaymentMethods.add((
      ledgerId: ledgerId,
      id: id,
      name: name,
      uid: uid,
    ));
    logActivity(
      paymentMethodRenameActivity(from: old.name, to: name, kind: old.kind),
      uid,
    );
    _putMethod(
      PaymentMethod(
        id: id,
        name: name.trim(),
        kind: old.kind,
        hidden: old.hidden,
      ),
    );
  }

  @override
  Future<void> setPaymentMethodHidden({
    required String ledgerId,
    required String id,
    required bool hidden,
    required String uid,
  }) async {
    _checkOnline();
    final old = _existing(_paymentMethods, (m) => m.id == id);
    hiddenChanges.add((
      collection: 'paymentMethods',
      id: id,
      hidden: hidden,
      uid: uid,
    ));
    logActivity(
      paymentMethodActivity(
        hidden
            ? ActivityAction.paymentMethodHide
            : ActivityAction.paymentMethodShow,
        old.name,
        old.kind,
      ),
      uid,
    );
    _putMethod(
      PaymentMethod(id: id, name: old.name, kind: old.kind, hidden: hidden),
    );
  }

  /// 실제처럼 없는 결제수단이면 notFound로 실패한다. 쓴 적이 있는지는 보지 않는다(UseCase가 먼저 본다).
  @override
  Future<void> deletePaymentMethod({
    required String ledgerId,
    required String id,
    required String uid,
  }) async {
    _checkOnline();
    final old = _existing(_paymentMethods, (m) => m.id == id);
    deletedPaymentMethods.add((ledgerId: ledgerId, id: id, uid: uid));
    logActivity(
      paymentMethodActivity(
        ActivityAction.paymentMethodDelete,
        old.name,
        old.kind,
      ),
      uid,
    );
    put(paymentMethods: [..._paymentMethods.where((m) => m.id != id)]);
  }

  void _putMethod(PaymentMethod changed) => put(
    paymentMethods: [
      for (final method in _paymentMethods)
        method.id == changed.id ? changed : method,
    ],
  );

  void _checkOnline() {
    if (failNextWrite) {
      failNextWrite = false;
      throw FakeFailure('write failed');
    }
    if (offline) {
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
  }

  static T _existing<T>(List<T> items, bool Function(T) test) =>
      items.where(test).firstOrNull ??
      (throw const SettingsWriteException(SettingsWriteFailure.notFound));
}

/// 화면 테스트용 가짜 프로필 사진 저장소. 사진 포인터는 [settings]의 이름표에 두고(구독 중인 곳에 바로 보인다),
/// 사진 파일(바이트)은 가계부·자리·올린 사람·revision마다 따로 둔다.
///
/// 실제 약속을 지킨다: 쓰기는 [offline]이면 [MemberPhotoWriteFailure.offline]으로 실패하고 아무것도 바꾸지 않는다.
/// 사진을 바꾸면 바꾸기 전 내 파일을 지우고, 지우기는 이름표에서 먼저 지운 뒤 내 파일을 지운다. 이미 사진이 없으면
/// 지우기가 아무것도 쓰지 않는다. 변경 기록은 남기지 않는다. 파일이 없으면 받기는 null이다.
/// 기록은 `saved`·`removed`·`downloads`, 지금 파일은 [fileOf]. 진행을 붙잡으려면 [holdWrite]·[holdDownload].
class FakeMemberPhotoRepository implements MemberPhotoRepository {
  FakeMemberPhotoRepository({this.settings});

  /// 사진 포인터를 두는 이름표. `linkActivity`가 같은 가짜 설정 저장소로 잇는다.
  FakeSettingsRepository? settings;

  final _files = <(String, MemberSlot, String, String), Uint8List>{};
  var _revisions = 0;

  /// true면 연결이 없는 것처럼 쓰기가 모두 실패한다.
  bool offline = false;

  /// 값을 넣으면 다음 쓰기 하나가 이 실패로 끝난다(권한이 바뀐 것 등).
  MemberPhotoWriteFailure? nextFailure;

  /// 값을 넣으면 다음 사진 바꾸기 하나가 이름표를 새 사진으로 바꾼 뒤 이 실패로 끝난다(응답을 잃은 커밋이 확정된 경우).
  MemberPhotoWriteFailure? nextFailureAfterSave;

  /// true면 다음 쓰기가 [MemberPhotoWriteException]이 아닌 오류로 실패한다.
  bool failNextWrite = false;

  /// true면 다음 받기가 연결 문제처럼 실패한다.
  bool failNextDownload = false;

  /// 값을 넣으면 쓰기·받기가 이것이 끝나기를 기다린다.
  Future<void>? holdWrite;
  Future<void>? holdDownload;

  final saved = <({String ledgerId, MemberSlot slot, String uid, int bytes})>[];
  final removed = <({String ledgerId, MemberSlot slot, String uid})>[];

  /// 받기를 부른 사진(다운로드 수를 셀 때).
  final downloads = <MemberPhoto>[];

  FakeSettingsRepository get _settings =>
      settings ?? (throw StateError('settings를 잇지 않았다(linkActivity)'));

  static (String, MemberSlot, String, String) _key(
    MemberSlot slot,
    MemberPhoto photo,
  ) => (photo.ledgerId, slot, photo.uid, photo.revision);

  /// [slot] 자리의 [photo] 파일. 없으면(지웠거나 처음부터 없음) null.
  Uint8List? fileOf(MemberSlot slot, MemberPhoto photo) =>
      _files[_key(slot, photo)];

  /// 남아 있는 파일 수.
  int get fileCount => _files.length;

  /// 상대가 사진을 올린 것처럼 [ledgerId] 가계부의 [slot] 자리에 [uid]의 사진 [bytes]를 넣고 이름표가 가리키게 한다.
  MemberPhoto putPhoto(
    String ledgerId,
    MemberSlot slot,
    String uid,
    Uint8List bytes,
  ) {
    final photo = MemberPhoto(
      ledgerId: ledgerId,
      uid: uid,
      revision: _newRevision(),
    );
    _files[_key(slot, photo)] = bytes;
    _settings.setPhoto(ledgerId, slot, photo);
    return photo;
  }

  /// 포인터는 남기고 파일만 없앤다(지워졌거나 올리다 만 경우).
  void dropFile(MemberSlot slot, MemberPhoto photo) =>
      _files.remove(_key(slot, photo));

  String _newRevision() => (_revisions++).toRadixString(16).padLeft(32, '0');

  @override
  Future<Uint8List?> download({
    required MemberSlot slot,
    required MemberPhoto photo,
  }) async {
    downloads.add(photo);
    await holdDownload;
    if (failNextDownload) {
      failNextDownload = false;
      throw FakeFailure('download failed');
    }
    return _files[_key(slot, photo)];
  }

  @override
  Future<void> save({
    required String ledgerId,
    required MemberSlot slot,
    required Uint8List png,
    required String uid,
  }) async {
    await holdWrite;
    _checkWrite();
    saved.add((ledgerId: ledgerId, slot: slot, uid: uid, bytes: png.length));
    final before = _settings.photoOf(ledgerId, slot);
    final photo = MemberPhoto(
      ledgerId: ledgerId,
      uid: uid,
      revision: _newRevision(),
    );
    _files[_key(slot, photo)] = png;
    _settings.setPhoto(ledgerId, slot, photo);
    if (nextFailureAfterSave case final failure?) {
      // 실패를 알렸으니 실제 저장소처럼 바꾸기 전 파일은 지우지 않는다.
      nextFailureAfterSave = null;
      throw MemberPhotoWriteException(failure);
    }
    if (before != null && before.uid == uid) _files.remove(_key(slot, before));
  }

  @override
  Future<void> remove({
    required String ledgerId,
    required MemberSlot slot,
    required String uid,
  }) async {
    await holdWrite;
    _checkWrite();
    final before = _settings.photoOf(ledgerId, slot);
    if (before == null) return;
    removed.add((ledgerId: ledgerId, slot: slot, uid: uid));
    _settings.setPhoto(ledgerId, slot, null);
    if (before.uid == uid) _files.remove(_key(slot, before));
  }

  void _checkWrite() {
    if (failNextWrite) {
      failNextWrite = false;
      throw FakeFailure('photo write failed');
    }
    if (nextFailure case final failure?) {
      nextFailure = null;
      throw MemberPhotoWriteException(failure);
    }
    if (offline) {
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.offline);
    }
  }
}

/// 화면 테스트용 가짜 항목 저장소. 넣어 둔 달의 항목을 돌려주고, 없는 달은 빈 달이다.
///
/// 실제 저장소처럼 휴지통 항목은 목록에서 빼고 [MonthLedger.trashed]에 둔 [MonthLedger]를 넣는다.
/// [put]으로 바꾸면 구독 중인 곳에 다시 알린다. [MonthLedger.plannedIds]·[MonthLedger.fixedIncomeIds]에는 휴지통에 든
/// 고정 지출·고정 수입의 id까지 들어간다.
/// 쓰기도 실제 약속을 지킨다: 추가는 [offline]이어도 되고, 고치기·휴지통·꺼내기·완전 삭제·반복 설정으로 채우기는 [offline]이면
/// [EntryWriteFailure.offline]으로, 없는 항목(휴지통에 든 항목을 고치거나 휴지통 밖의 항목을 꺼내거나 지울 때 포함)이면
/// [EntryWriteFailure.notFound]로 실패한다. 반복 설정으로 채울 때는 그 종류에 그 id의 항목이 있으면(휴지통 포함) 건너뛴다.
/// 휴지통에 넣으면 [now]로 넣은 때와 자동으로 지울 때를 적는다([staysInTrash]면 자동으로 지우지 않는다).
/// 예정일 자동 완료([autoSettle])는 실제처럼 지금 항목으로 다시 확인해 휴지통·이미 완료·이미 자동 완료한 것을 건너뛰고,
/// 변경 기록을 남기지 않는다. 고치기([update])와 반복 설정 쪽 고치기([putFixed])는 실제 `update`처럼 `autoSettled`를 남긴다.
class FakeEntriesRepository with LogsActivity implements EntriesRepository {
  FakeEntriesRepository([Map<YearMonth, MonthLedger> months = const {}])
    : _months = {...months};

  final Map<YearMonth, MonthLedger> _months;
  final _changes = StreamController<void>.broadcast();

  /// 지금 시각. 휴지통에 넣은 때와 자동으로 지울 때를 정한다.
  DateTime Function() now = () => testNow;

  /// 구독한 가계부와 달. 읽기 비용(그달만 구독하는지)을 확인할 때 쓴다.
  final watched = <({String ledgerId, YearMonth month})>[];

  /// 쓴 기록. 어느 가계부·달에 누가 무엇을 했는지 본다.
  final added =
      <({String ledgerId, YearMonth month, EntryDraft draft, String uid})>[];
  final updated =
      <
        ({
          String ledgerId,
          YearMonth month,
          String id,
          EntryDraft draft,
          String uid,
        })
      >[];
  final trashed =
      <({String ledgerId, YearMonth month, EntryKind kind, String id})>[];
  final restored =
      <({String ledgerId, YearMonth month, EntryKind kind, String id})>[];
  final purged =
      <({String ledgerId, YearMonth month, EntryKind kind, String id})>[];

  /// 반복 설정으로 채운 기록. 넘겨받은 반복 설정 id와 공휴일, 실제로 만든 개수를 남긴다.
  final filled =
      <
        ({
          String ledgerId,
          YearMonth month,
          List<String> templateIds,
          Holidays holidays,
          int created,
          String uid,
        })
      >[];

  /// 채울 때 넘겨받은 한 달의 시작일. [filled]와 같은 순서다.
  final filledStartDays = <int>[];

  /// 채우기 트랜잭션이 읽을 서버의 지금 시작일. null이면 확인하지 않는다. 넘겨받은 시작일과 다르면 실제처럼
  /// 아무것도 쓰지 않고 [MonthStartDayChangedException]으로 알린다(채우는 사이 관리자가 시작일을 바꾼 경우).
  int? currentStartDay;

  /// 값을 넣으면 채우기마다 앞에서 하나씩 꺼내 [currentStartDay]로 삼는다. 다시 채우는 사이 시작일이 또 바뀐 경우를 흉내 낸다.
  final nextStartDays = <int>[];

  /// 시작일이 달라 쓰지 않은 채우기가 넘겨받은 시작일. [filled]에는 남지 않는다.
  final staleFillStartDays = <int>[];

  /// 예정일 자동 완료를 부른 횟수. 오프라인으로 실패한 것도 센다.
  int autoSettleCalls = 0;

  /// 값을 넣으면 자동 완료가 이것이 끝나기를 기다린다. 완료하는 중에 달을 옮기는 테스트가 쓴다.
  Future<void>? holdAutoSettle;

  /// 예정일 자동 완료 기록. 넘겨받은 대상과 실제로 완료한 개수를 남긴다.
  final autoSettled =
      <
        ({
          String ledgerId,
          YearMonth month,
          List<AutoSettleTarget> targets,
          DateTime today,
          int settled,
          String uid,
        })
      >[];

  /// true면 다음 구독이 권한 오류처럼 실패한다.
  bool failNextWatch = false;

  /// true면 연결이 없는 것처럼 고치기·휴지통·꺼내기·완전 삭제가 실패한다. 추가는 되고, 실제처럼 더한 항목은
  /// [reconnect] 전까지 서버에 올라가지 않은 것으로 [MonthLedger.unsentIds]에 든다.
  bool offline = false;

  /// 연결이 없을 때 더해 아직 서버에 올라가지 않은 항목 id. 달마다 둔다.
  final _unsent = <YearMonth, Set<String>>{};

  /// 연결이 돌아온 것처럼 한다. 기다리던 항목이 서버에 올라가 [MonthLedger.unsentIds]에서 빠진다.
  void reconnect() {
    offline = false;
    final months = [..._unsent.keys];
    _unsent.clear();
    for (final month in months) {
      _edit(month, EntryKind.income, (entries) => entries);
    }
  }

  /// true면 다음 쓰기가 [EntryWriteException]이 아닌 오류(권한 등)로 실패한다.
  bool failNextWrite = false;

  /// true면 다음 추가를 서버가 거부한 것처럼 한다. 실제 저장소처럼 [add]는 성공하고 목록에 들어갔다가,
  /// 서버 응답이 온 뒤처럼 조금 뒤에 빠지며 [rejectedAdds]로 알린다. 같은 일괄 쓰기의 변경 기록도 빠진다.
  bool rejectNextAdd = false;
  final _rejected = StreamController<RejectedEntry>.broadcast();

  @override
  Stream<RejectedEntry> get rejectedAdds => _rejected.stream;

  /// [month]의 항목을 바꾼다. 어느 가계부를 물어도 같은 달이면 같은 항목이다.
  void put(YearMonth month, MonthLedger ledger) {
    _months[month] = ledger;
    _changes.add(null);
  }

  /// [month]의 지금 항목. 휴지통 항목은 [MonthLedger.trashed]에 있다.
  MonthLedger monthOf(YearMonth month) => _months[month] ?? const MonthLedger();

  /// 실제 구독처럼 첫 값을 보내기 전에 변경을 듣기 시작한다. 첫 값을 받자마자 쓴 것(고정 지출 채우기)도 놓치지 않는다.
  @override
  Stream<MonthLedger> watchMonth(String ledgerId, YearMonth month) {
    StreamSubscription<void>? changes;
    late final StreamController<MonthLedger> controller;
    controller = StreamController<MonthLedger>(
      onListen: () {
        watched.add((ledgerId: ledgerId, month: month));
        if (failNextWatch) {
          failNextWatch = false;
          controller.addError(FakeFailure('watchMonth failed'));
          return;
        }
        changes = _changes.stream.listen((_) => controller.add(monthOf(month)));
        controller.add(monthOf(month));
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  /// 항목을 더하면서 달 목록에 더하라고 한 달(`recordMonth`). 잇는 가짜 가계부 저장소([ledgers])에도 더한다.
  final recordedMonths = <YearMonth>[];

  /// 항목 있는 달을 찾아본 달([monthsWithEntries]). 읽기 횟수를 확인할 때 쓴다.
  final scannedMonths = <YearMonth>[];

  /// 달 목록을 같이 고칠 가짜 가계부 저장소. [linkActivity]가 잇는다. 이으면 그 가계부 저장소에도 이 저장소를
  /// 거꾸로 잇는다(`FakeLedgerRepository.entries`, 시작일을 바꿀 때 예정일을 같이 다시 정한다).
  FakeLedgerRepository? get ledgers => _linkedLedgers;
  set ledgers(FakeLedgerRepository? value) {
    _linkedLedgers = value;
    value?.entries ??= this;
  }

  FakeLedgerRepository? _linkedLedgers;

  /// 자동 채우기가 지금 값을 다시 읽을 가짜 반복 설정 저장소. [linkActivity]가 잇는다.
  /// 결제수단을 쓴 적이 있는지([paymentMethodInUse])도 여기서 본다.
  FakeTemplatesRepository? templateSource;

  /// 결제수단을 쓴 적이 있는지([paymentMethodInUse]) 볼 가짜 할부 저장소. 할부 저장소의 `entries`를 이으면 거꾸로 이어진다.
  FakeInstallmentsRepository? installmentSource;

  /// 결제수단을 쓴 적이 있는지 물어 달마다 본 기록. 가계부 저장소에서 읽어 실제로 본 달도 남긴다.
  final inUseChecks =
      <({String ledgerId, String paymentMethodId, List<YearMonth> months})>[];

  void _recordMonth(String ledgerId, YearMonth month) {
    recordedMonths.add(month);
    ledgers?.addMonth(ledgerId, month);
  }

  @override
  Future<String> add({
    required String ledgerId,
    required YearMonth month,
    required EntryDraft draft,
    required String uid,
    bool recordMonth = false,
  }) async {
    _failIfAsked();
    added.add((ledgerId: ledgerId, month: month, draft: draft, uid: uid));
    if (recordMonth) _recordMonth(ledgerId, month);
    final id = 'entry-${added.length}';
    if (offline) _unsent.putIfAbsent(month, () => {}).add(id);
    _edit(month, draft.kind, (entries) => [...entries, _entryOf(id, draft)]);
    final activityId = logActivity(
      entryActivity(
        ActivityAction.entryCreate,
        month: month,
        kind: draft.kind,
        entry: draft,
      ),
      uid,
    );
    if (rejectNextAdd) {
      rejectNextAdd = false;
      scheduleMicrotask(() {
        _unsent[month]?.remove(id);
        _edit(
          month,
          draft.kind,
          (entries) => [...entries.where((e) => e.id != id)],
        );
        if (activityId != null) activity?.drop(activityId);
        _rejected.add((
          id: id,
          month: month,
          kind: draft.kind,
          title: draft.title.trim(),
          amount: draft.amount,
        ));
      });
    }
    return id;
  }

  @override
  Future<void> update({
    required String ledgerId,
    required YearMonth month,
    required String id,
    required EntryDraft base,
    required EntryDraft draft,
    required String uid,
    EditConflictChoice? choice,
  }) async {
    _checkOnline();
    final before = _live(month, draft.kind, id);
    // 실제처럼 지금 값과 칸마다 견주어 내가 바꾼 칸만 쓰고, 같은 칸이 겹치면 쓰지 않는다.
    final theirs = EntryDraft.of(before);
    final (:merged, :conflicts) = mergeEntryEdit(
      base: base,
      mine: draft,
      theirs: theirs,
      choice: choice,
    );
    if (conflicts.isNotEmpty) {
      throw EntryEditConflict(fields: conflicts, theirs: theirs, mine: draft);
    }
    updated.add((
      ledgerId: ledgerId,
      month: month,
      id: id,
      draft: merged,
      uid: uid,
    ));
    // 실제 update처럼 고치는 칸에 없는 autoSettled는 그대로 남는다.
    _edit(
      month,
      draft.kind,
      (entries) => [
        for (final entry in entries)
          entry.id == id
              ? _entryOf(id, merged, autoSettled: _autoSettledOf(before))
              : entry,
      ],
    );
    logActivity(
      entryActivity(
        ActivityAction.entryUpdate,
        month: month,
        kind: draft.kind,
        entry: merged,
        before: theirs,
      ),
      uid,
    );
  }

  @override
  Future<void> trash({
    required String ledgerId,
    required YearMonth month,
    required EntryKind kind,
    required String id,
    required String uid,
    bool keep = false,
  }) async {
    _checkOnline();
    final entry = _live(month, kind, id);
    trashed.add((ledgerId: ledgerId, month: month, kind: kind, id: id));
    _moveToTrash(month, entry, keep: keep);
    _logEntry(ActivityAction.entryTrash, month, entry, uid);
  }

  void _moveToTrash(YearMonth month, LedgerEntry entry, {required bool keep}) {
    final at = now();
    _edit(
      month,
      entry.kind,
      (entries) => [...entries.where((e) => e.id != entry.id)],
      trash: (items) => [
        ...items,
        TrashedEntry(
          entry: entry,
          deletedAt: at,
          purgeAt: keep ? null : at.add(trashRetention),
        ),
      ],
    );
  }

  // 아래는 가짜 반복 설정 저장소가 고정 지출·고정 수입을 더하거나 고치거나 그만할 때 쓴다. 실제는 같은 트랜잭션이라
  // 변경 기록은 반복 설정 저장소가 남기고, 여기서는 남기지 않는다.

  /// 휴지통 밖에 있는 [month]의 [kind] 항목 [id]. 없으면 null.
  LedgerEntry? liveFixed(YearMonth month, EntryKind kind, String id) =>
      _entriesOf(monthOf(month), kind).where((e) => e.id == id).firstOrNull;

  /// [month]의 [id] 항목을 [draft]로 만들거나 바꾼다. 종류는 [draft]의 종류다.
  /// 바꿀 때는 실제 `update`처럼 `autoSettled`를 남긴다.
  void putFixed(YearMonth month, String id, EntryDraft draft) => _edit(
    month,
    draft.kind,
    (entries) => [
      ...entries.where((e) => e.id != id),
      _entryOf(
        id,
        draft,
        autoSettled: entries.any((e) => e.id == id && _autoSettledOf(e)),
      ),
    ],
  );

  /// [month]의 [kind] 항목 [id]를 휴지통에 넣는다. 자동으로 지워지게 한다.
  void trashFixed(YearMonth month, EntryKind kind, String id) {
    final entry = liveFixed(month, kind, id);
    if (entry != null) _moveToTrash(month, entry, keep: false);
  }

  /// [month]의 [kind] 항목 [id]가 휴지통에 있으면 꺼낸다.
  void restoreFixed(YearMonth month, EntryKind kind, String id) {
    final item = monthOf(month).trashed
        .where((i) => i.entry.kind == kind && i.entry.id == id)
        .firstOrNull;
    if (item == null) return;
    _edit(
      month,
      kind,
      (entries) => [...entries, item.entry],
      trash: (items) => [...items.where((i) => i != item)],
    );
  }

  /// [month]를 항목 있는 달 목록에 더한다(고정 지출·고정 수입을 더할 때 같은 트랜잭션).
  void recordMonth(String ledgerId, YearMonth month) =>
      _recordMonth(ledgerId, month);

  @override
  Future<void> restore({
    required String ledgerId,
    required YearMonth month,
    required EntryKind kind,
    required String id,
    required String uid,
  }) async {
    _checkOnline();
    final item = _inTrash(month, kind, id);
    restored.add((ledgerId: ledgerId, month: month, kind: kind, id: id));
    _edit(
      month,
      kind,
      (entries) => [...entries, item.entry],
      trash: (items) => [...items.where((i) => i != item)],
    );
    _logEntry(ActivityAction.entryRestore, month, item.entry, uid);
  }

  @override
  Future<void> purge({
    required String ledgerId,
    required YearMonth month,
    required EntryKind kind,
    required String id,
    required String uid,
  }) async {
    _checkOnline();
    final item = _inTrash(month, kind, id);
    purged.add((ledgerId: ledgerId, month: month, kind: kind, id: id));
    _edit(
      month,
      kind,
      (entries) => entries,
      trash: (items) => [...items.where((i) => i != item)],
      forget: id,
    );
    _logEntry(ActivityAction.entryPurge, month, item.entry, uid);
  }

  @override
  Future<int> fillPlanned({
    required String ledgerId,
    required YearMonth month,
    required List<ExpenseTemplate> templates,
    required Holidays holidays,
    required String uid,
    bool recordMonth = false,
    int startDay = ledgerCalendarStartDay,
  }) async {
    _checkOnline();
    if (nextStartDays.isNotEmpty) currentStartDay = nextStartDays.removeAt(0);
    final server = currentStartDay;
    if (server != null && server != startDay) {
      staleFillStartDays.add(startDay);
      throw MonthStartDayChangedException(server);
    }
    filledStartDays.add(startDay);
    // 실제처럼 넘겨받은 목록 대신 잇는 가짜 반복 설정 저장소([templateSource])의 지금 값으로 채운다.
    // 그사이 그만한(지운) 반복 설정은 건너뛴다.
    final source = templateSource;
    final current = source == null
        ? templates
        : [
            for (final template in templates)
              ?source.templates
                  .where((saved) => saved.id == template.id)
                  .firstOrNull,
          ];
    final missing = templatesMissingIn(monthOf(month), current);
    filled.add((
      ledgerId: ledgerId,
      month: month,
      templateIds: [for (final template in templates) template.id],
      holidays: holidays,
      created: missing.length,
      uid: uid,
    ));
    for (final template in missing) {
      putFixed(
        month,
        template.id,
        template.draftFor(month, holidays: holidays, startDay: startDay),
      );
    }
    // 실제처럼 반복 설정이 없거나 다 있어도 그달을 달 목록에 더한다.
    if (recordMonth) _recordMonth(ledgerId, month);
    return missing.length;
  }

  @override
  Future<int> autoSettle({
    required String ledgerId,
    required YearMonth month,
    required List<AutoSettleTarget> targets,
    required DateTime today,
    required String uid,
  }) async {
    autoSettleCalls++;
    // 붙잡지 않을 때는 기다리지 않는다. 실제처럼 연결 확인은 부른 그 자리에서 한다.
    final hold = holdAutoSettle;
    if (hold != null) await hold;
    _checkOnline();
    var settled = 0;
    for (final target in targets) {
      // 실제처럼 넘겨받은 목록 대신 지금 항목으로 다시 본다. 휴지통에 있거나 그사이 완료했거나 이미 자동 완료했으면 건너뛴다.
      final entry = liveFixed(month, target.kind, target.id);
      if (entry == null || !autoSettlesOn(entry, today)) continue;
      final current = EntryDraft.of(entry);
      final paid = EntryDraft(
        kind: current.kind,
        memberId: current.memberId,
        amount: current.amount,
        title: current.title,
        categoryId: current.categoryId,
        paymentMethodId: current.paymentMethodId,
        cardId: current.cardId,
        date: current.dueOn,
        dueOn: current.dueOn,
        memo: current.memo,
      );
      _edit(
        month,
        target.kind,
        (entries) => [
          for (final e in entries)
            e.id == target.id
                ? _entryOf(target.id, paid, autoSettled: true)
                : e,
        ],
      );
      settled++;
    }
    // 실제처럼 변경 기록은 남기지 않는다.
    autoSettled.add((
      ledgerId: ledgerId,
      month: month,
      targets: targets,
      today: today,
      settled: settled,
      uid: uid,
    ));
    return settled;
  }

  @override
  Future<Set<YearMonth>> monthsWithEntries(
    String ledgerId,
    Iterable<YearMonth> months,
  ) async {
    _checkOnline();
    scannedMonths.addAll(months);
    return {
      for (final month in months)
        if (monthOf(month) case final ledger
            when ledger.incomes.isNotEmpty ||
                ledger.fixedIncomes.isNotEmpty ||
                ledger.plannedExpenses.isNotEmpty ||
                ledger.extraExpenses.isNotEmpty ||
                ledger.cardBills.isNotEmpty ||
                ledger.trashed.isNotEmpty)
          month,
    };
  }

  /// 실제처럼 온라인에서만 답하고([offline]이면 [EntryWriteFailure.offline]), 볼 달은 잇는 가짜 가계부 저장소([ledgers])에
  /// 지금 있는 그 가계부의 달 목록에서 읽는다(실제의 '서버에서 다시 읽은 값'). 이은 가계부 저장소가 없거나 그 가계부가 없으면
  /// 실제처럼 [EntryWriteFailure.notFound]로, 달 목록이 없으면 더 보지 않고 [PaymentMethodDeleteProblem.monthsUnknown]이다.
  /// 반복 설정([templateSource])·할부([installmentSource])와 그 달들 각각의 고정 지출·추가 지출·신용카드 지출(휴지통 포함)을 본다.
  /// [inUseChecks]에는 달 목록을 읽어 실제로 본 달을 남긴다(달 목록이 없어 보지 않았으면 남기지 않는다).
  @override
  Future<PaymentMethodDeleteProblem?> paymentMethodInUse(
    String ledgerId,
    String paymentMethodId,
  ) async {
    _checkOnline();
    final ledger = ledgers?._ledgers.where((l) => l.id == ledgerId).firstOrNull;
    if (ledger == null) {
      throw const EntryWriteException(EntryWriteFailure.notFound);
    }
    final months = ledger.months;
    if (months == null) return PaymentMethodDeleteProblem.monthsUnknown;
    inUseChecks.add((
      ledgerId: ledgerId,
      paymentMethodId: paymentMethodId,
      months: [...months],
    ));
    bool uses(LedgerEntry entry) => switch (entry) {
      PlannedExpense(paymentMethodId: final id) ||
      ExtraExpense(paymentMethodId: final id) => id == paymentMethodId,
      CardBill(:final cardId) => cardId == paymentMethodId,
      Income() || FixedIncome() => false,
    };
    final templates = templateSource?.templates ?? const <ExpenseTemplate>[];
    final installments =
        installmentSource?.installments ?? const <Installment>[];
    final inUse =
        templates.any((t) => t.paymentMethodId == paymentMethodId) ||
        installments.any((i) => i.paymentMethodId == paymentMethodId) ||
        months.any((month) {
          final entries = monthOf(month);
          return [
            ...entries.plannedExpenses,
            ...entries.extraExpenses,
            ...entries.cardBills,
            for (final item in entries.trashed) item.entry,
          ].any(uses);
        });
    return inUse ? PaymentMethodDeleteProblem.inUse : null;
  }

  void _failIfAsked() {
    if (failNextWrite) {
      failNextWrite = false;
      throw FakeFailure('write failed');
    }
  }

  void _checkOnline() {
    _failIfAsked();
    if (offline) throw const EntryWriteException(EntryWriteFailure.offline);
  }

  void _logEntry(
    ActivityAction action,
    YearMonth month,
    LedgerEntry entry,
    String uid,
  ) => logActivity(
    entryActivity(
      action,
      month: month,
      kind: entry.kind,
      entry: EntryDraft.of(entry),
    ),
    uid,
  );

  // 휴지통 밖에 있는 [id] 항목. 없으면 실제 저장소처럼 notFound로 실패한다.
  LedgerEntry _live(YearMonth month, EntryKind kind, String id) =>
      _entriesOf(monthOf(month), kind).where((e) => e.id == id).firstOrNull ??
      (throw const EntryWriteException(EntryWriteFailure.notFound));

  // 휴지통에 있는 [id] 항목. 없으면 실제 저장소처럼 notFound로 실패한다.
  TrashedEntry _inTrash(YearMonth month, EntryKind kind, String id) =>
      monthOf(month).trashed
          .where((i) => i.entry.kind == kind && i.entry.id == id)
          .firstOrNull ??
      (throw const EntryWriteException(EntryWriteFailure.notFound));

  // [kind] 목록과 휴지통을 바꾼다. 완전히 지운 문서([forget])는 실제처럼 고정 지출·고정 수입 id에서도 빠진다.
  void _edit(
    YearMonth month,
    EntryKind kind,
    List<LedgerEntry> Function(List<LedgerEntry> entries) change, {
    List<TrashedEntry> Function(List<TrashedEntry> items)? trash,
    String? forget,
  }) {
    final ledger = monthOf(month);
    final entries = change(_entriesOf(ledger, kind));
    final trashed = trash == null ? ledger.trashed : trash(ledger.trashed);
    put(
      month,
      MonthLedger(
        incomes: kind == EntryKind.income
            ? entries.whereType<Income>().toList()
            : ledger.incomes,
        fixedIncomes: kind == EntryKind.fixedIncome
            ? entries.whereType<FixedIncome>().toList()
            : ledger.fixedIncomes,
        plannedExpenses: kind == EntryKind.planned
            ? entries.whereType<PlannedExpense>().toList()
            : ledger.plannedExpenses,
        extraExpenses: kind == EntryKind.extra
            ? entries.whereType<ExtraExpense>().toList()
            : ledger.extraExpenses,
        cardBills: kind == EntryKind.cardBill
            ? entries.whereType<CardBill>().toList()
            : ledger.cardBills,
        trashed: trashed,
        plannedIds: {...ledger.plannedIds}..remove(forget),
        fixedIncomeIds: {...ledger.fixedIncomeIds}..remove(forget),
        unsentIds: {...?_unsent[month]},
      ),
    );
  }

  static List<LedgerEntry> _entriesOf(MonthLedger ledger, EntryKind kind) =>
      switch (kind) {
        EntryKind.income => ledger.incomes,
        EntryKind.fixedIncome => ledger.fixedIncomes,
        EntryKind.planned => ledger.plannedExpenses,
        EntryKind.extra => ledger.extraExpenses,
        EntryKind.cardBill => ledger.cardBills,
      };

  // 자동 완료한 적이 있는 항목인지. 고정 지출·고정 수입 말고는 false.
  static bool _autoSettledOf(LedgerEntry entry) => switch (entry) {
    PlannedExpense(:final autoSettled) ||
    FixedIncome(:final autoSettled) => autoSettled,
    Income() || ExtraExpense() || CardBill() => false,
  };

  // 저장한 문서를 다시 읽은 것과 같은 항목. 실제 저장소는 메모 앞뒤 공백을 빼고 빈 메모는 저장하지 않는다.
  // [autoSettled]는 고정 지출·고정 수입만 쓴다.
  static LedgerEntry _entryOf(
    String id,
    EntryDraft draft, {
    bool autoSettled = false,
  }) {
    final memo = draft.memo?.trim();
    final note = memo == null || memo.isEmpty ? null : memo;
    final title = draft.title.trim();
    return switch (draft.kind) {
      EntryKind.income => Income(
        id: id,
        memberId: draft.memberId,
        title: title,
        amount: draft.amount ?? 0,
        receivedOn: draft.date,
        memo: note,
      ),
      EntryKind.fixedIncome => FixedIncome(
        id: id,
        memberId: draft.memberId,
        title: title,
        amount: draft.amount ?? 0,
        receivedOn: draft.date,
        dueOn: draft.dueOn,
        memo: note,
        autoSettled: autoSettled,
      ),
      EntryKind.planned => PlannedExpense(
        id: id,
        categoryId: draft.categoryId ?? '',
        memberId: draft.memberId,
        title: title,
        paymentMethodId: draft.paymentMethodId ?? '',
        amount: draft.amount,
        paidOn: draft.date,
        dueOn: draft.dueOn,
        memo: note,
        autoSettled: autoSettled,
      ),
      EntryKind.extra => ExtraExpense(
        id: id,
        memberId: draft.memberId,
        title: title,
        paymentMethodId: draft.paymentMethodId ?? '',
        amount: draft.amount ?? 0,
        spentOn: draft.date,
        memo: note,
      ),
      EntryKind.cardBill => CardBill(
        id: id,
        memberId: draft.memberId,
        cardId: draft.cardId ?? '',
        amount: draft.amount ?? 0,
        paidOn: draft.date,
        memo: note,
      ),
    };
  }
}

/// 화면 테스트용 가짜 반복 설정 저장소. 어느 가계부를 물어도 같은 반복 설정 목록을 돌려준다.
///
/// 고정 지출·고정 수입을 더하거나 고치거나 그만하면 잇는 가짜 항목 저장소([entries], [linkActivity]가 잇는다)의 그달 항목도 같이 바꾼다.
/// 실제 저장소처럼 쓰기는 모두 [offline]이면 [TemplateWriteFailure.offline]으로 실패하고,
/// 없는 반복 설정이나 휴지통 밖에 없는 그달 항목을 고치거나 그만하면 [TemplateWriteFailure.notFound]로 실패한다.
class FakeTemplatesRepository with LogsActivity implements TemplatesRepository {
  FakeTemplatesRepository([List<ExpenseTemplate> initial = const []])
    : _templates = [...initial];

  final List<ExpenseTemplate> _templates;
  final _changes = StreamController<void>.broadcast();

  /// 그달 항목을 같이 바꿀 가짜 항목 저장소. [linkActivity]가 잇는다.
  FakeEntriesRepository? entries;

  /// 쓴 기록. 뒤 달의 예정일을 정하라고 받은 공휴일([Holidays])도 남긴다.
  final added =
      <
        ({
          String ledgerId,
          YearMonth month,
          TemplateDraft draft,
          EntryDraft entry,
          List<YearMonth> laterMonths,
          Holidays holidays,
          String uid,
        })
      >[];
  final updated =
      <
        ({
          String ledgerId,
          String id,
          YearMonth month,
          TemplateDraft draft,
          EntryDraft entry,
          List<YearMonth> laterMonths,
          Holidays holidays,
          String uid,
        })
      >[];
  final stopped =
      <
        ({
          String ledgerId,
          String id,
          YearMonth month,
          List<YearMonth> laterMonths,
          String uid,
        })
      >[];
  final resumed =
      <({String ledgerId, String id, List<YearMonth> months, String uid})>[];

  /// 더하기·고치기에서 넘겨받은 한 달의 시작일. [added]·[updated]와 같은 순서다.
  final addedStartDays = <int>[];
  final updatedStartDays = <int>[];

  /// 구독한 가계부 id.
  final watched = <String>[];

  /// true면 연결이 없는 것처럼 모든 쓰기가 실패한다.
  bool offline = false;

  /// true면 다음 쓰기가 [TemplateWriteException]이 아닌 오류(권한 등)로 실패한다.
  bool failNextWrite = false;

  /// 지금 반복 설정 목록.
  List<ExpenseTemplate> get templates => List.unmodifiable(_templates);

  /// 그사이 상대가 고친 것처럼 목록을 바꾼다. 구독 중인 곳에 다시 알린다.
  void put(List<ExpenseTemplate> templates) {
    _templates
      ..clear()
      ..addAll(templates);
    _changes.add(null);
  }

  // 구독을 시작하자마자 바뀜을 듣는다. 실제 구독처럼 첫 값을 낸 직후에 바뀐 목록도 놓치지 않는다.
  @override
  Stream<List<ExpenseTemplate>> watchTemplates(String ledgerId) {
    watched.add(ledgerId);
    return Stream.multi((controller) {
      controller.add(templates);
      final changes = _changes.stream.listen((_) => controller.add(templates));
      controller.onCancel = changes.cancel;
    });
  }

  @override
  Future<String> add({
    required String ledgerId,
    required YearMonth month,
    required TemplateDraft draft,
    required EntryDraft entry,
    required List<YearMonth> laterMonths,
    required Holidays holidays,
    required String uid,
    bool recordMonth = false,
    int startDay = ledgerCalendarStartDay,
  }) async {
    _checkOnline();
    addedStartDays.add(startDay);
    added.add((
      ledgerId: ledgerId,
      month: month,
      draft: draft,
      entry: entry,
      laterMonths: laterMonths,
      holidays: holidays,
      uid: uid,
    ));
    final id = 'template-new-${added.length}';
    put([..._templates, _templateOf(id, draft)]);
    entries?.putFixed(month, id, entry);
    for (final later in laterMonths) {
      entries?.putFixed(
        later,
        id,
        laterEntryOf(draft, later, holidays: holidays, startDay: startDay),
      );
    }
    if (recordMonth) entries?.recordMonth(ledgerId, month);
    logActivity(templateActivity(ActivityAction.templateCreate, draft), uid);
    return id;
  }

  @override
  Future<void> update({
    required String ledgerId,
    required String id,
    required YearMonth month,
    required TemplateDraft template,
    required EntryDraft base,
    required EntryDraft entry,
    required List<YearMonth> laterMonths,
    required Holidays holidays,
    required String uid,
    int? dueDay,
    int? startDueDay,
    DueDayOffShift? dayOff,
    DueDayOffShift? startDayOff,
    bool amountForLater = false,
    EditConflictChoice? choice,
    int startDay = ledgerCalendarStartDay,
  }) async {
    _checkOnline();
    final before = _existing(id);
    final kind = template.kind;
    final entryBefore = _liveEntry(month, kind, id);
    // 실제처럼 그달 항목은 지금 값과 칸마다 견주어 합치고, 반복 설정에는 내가 바꾼 칸만 얹는다.
    final theirs = entryBefore == null ? base : EntryDraft.of(entryBefore);
    final (
      merged: mergedEntry,
      dueDay: nextDueDay,
      :conflict,
    ) = mergeFixedEntryEdit(
      base: base,
      mine: entry,
      theirs: theirs,
      dueDay: dueDay,
      startDueDay: startDueDay ?? template.dueDay,
      currentDueDay: before.dueDay,
      dayOff: dayOff,
      startDayOff: startDayOff ?? template.dayOff,
      currentDayOff: before.dayOff,
      choice: choice,
    );
    if (conflict != null) throw conflict;
    final beforeDraft = TemplateDraft.of(before);
    final draft = templateAfterEdit(
      beforeDraft,
      base: base,
      mine: entry,
      merged: mergedEntry,
      dueDay: nextDueDay,
      dayOff: dayOff,
      amountForLater: amountForLater,
    );
    entry = mergedEntry;
    updatedStartDays.add(startDay);
    updated.add((
      ledgerId: ledgerId,
      id: id,
      month: month,
      draft: draft,
      entry: entry,
      laterMonths: laterMonths,
      holidays: holidays,
      uid: uid,
    ));
    if (beforeDraft != draft) {
      put([
        for (final template in _templates)
          template.id == id ? _templateOf(id, draft) : template,
      ]);
    }
    entries?.putFixed(month, id, entry);
    // 실제처럼 뒤 달의 지급 전·받기 전 항목은 반복 설정에서 바뀐 칸만 맞춘다.
    bool changed(Object? Function(TemplateDraft d) of) =>
        of(beforeDraft) != of(draft);
    for (final later in laterMonths) {
      final current = entries?.liveFixed(later, kind, id);
      if (current == null || fixedEntrySettled(current)) continue;
      final now = EntryDraft.of(current);
      final next = laterEntryOf(
        draft,
        later,
        holidays: holidays,
        startDay: startDay,
      );
      T follow<T>(
        Object? Function(TemplateDraft d) field,
        T Function(EntryDraft d) of,
      ) => changed(field) ? of(next) : of(now);
      entries?.putFixed(
        later,
        id,
        EntryDraft(
          kind: kind,
          memberId: follow((d) => d.memberId, (d) => d.memberId),
          amount: follow((d) => d.amount, (d) => d.amount),
          title: follow((d) => d.title, (d) => d.title),
          categoryId: follow((d) => d.categoryId, (d) => d.categoryId),
          paymentMethodId: follow(
            (d) => d.paymentMethodId,
            (d) => d.paymentMethodId,
          ),
          // 매달 예정일과 쉬는 날 처리는 한 묶음이다. 둘 중 하나만 바뀌어도 예정일을 다시 정한다.
          dueOn: follow((d) => (d.dueDay, d.dayOff), (d) => d.dueOn),
          memo: now.memo,
        ),
      );
    }
    if (beforeDraft != draft) {
      logActivity(
        templateActivity(
          ActivityAction.templateUpdate,
          draft,
          before: beforeDraft,
        ),
        uid,
      );
    }
    if (entryBefore == null || EntryDraft.of(entryBefore) != entry) {
      logActivity(
        entryActivity(
          ActivityAction.entryUpdate,
          month: month,
          kind: kind,
          entry: entry,
          before: entryBefore == null ? null : EntryDraft.of(entryBefore),
        ),
        uid,
      );
    }
  }

  @override
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required YearMonth month,
    required List<YearMonth> laterMonths,
    required String uid,
  }) async {
    _checkOnline();
    final template = _existing(id);
    final kind = template.kind;
    final entry = _liveEntry(month, kind, id);
    stopped.add((
      ledgerId: ledgerId,
      id: id,
      month: month,
      laterMonths: laterMonths,
      uid: uid,
    ));
    final trashed = [
      if (entry == null || !fixedEntrySettled(entry)) month,
      for (final later in laterMonths)
        if (entries?.liveFixed(later, kind, id) case final current?
            when !fixedEntrySettled(current))
          later,
    ];
    put([..._templates.where((t) => t.id != id)]);
    for (final trashedMonth in trashed) {
      entries?.trashFixed(trashedMonth, kind, id);
    }
    logActivity(
      templateActivity(
        ActivityAction.templateDelete,
        TemplateDraft.of(template),
      ),
      uid,
    );
    return trashed;
  }

  @override
  Future<void> resume({
    required String ledgerId,
    required ExpenseTemplate template,
    required List<YearMonth> months,
    required String uid,
  }) async {
    _checkOnline();
    resumed.add((
      ledgerId: ledgerId,
      id: template.id,
      months: months,
      uid: uid,
    ));
    for (final month in months) {
      entries?.restoreFixed(month, template.kind, template.id);
    }
    if (_templates.any((t) => t.id == template.id)) return;
    put([..._templates, template]);
    logActivity(
      templateActivity(
        ActivityAction.templateRestore,
        TemplateDraft.of(template),
      ),
      uid,
    );
  }

  void _checkOnline() {
    if (failNextWrite) {
      failNextWrite = false;
      throw FakeFailure('write failed');
    }
    if (offline) {
      throw const TemplateWriteException(TemplateWriteFailure.offline);
    }
  }

  ExpenseTemplate _existing(String id) =>
      _templates.where((t) => t.id == id).firstOrNull ??
      (throw const TemplateWriteException(TemplateWriteFailure.notFound));

  // 휴지통 밖의 그달 항목. 잇는 항목 저장소가 있는데 항목이 없으면 실제처럼 notFound로 실패한다.
  LedgerEntry? _liveEntry(YearMonth month, EntryKind kind, String id) {
    final entries = this.entries;
    if (entries == null) return null;
    return entries.liveFixed(month, kind, id) ??
        (throw const TemplateWriteException(TemplateWriteFailure.notFound));
  }

  // 저장한 문서를 다시 읽은 것과 같은 반복 설정. 실제 저장소는 제목 앞뒤 공백을 빼고, 고정 수입은 분류·결제수단이 없다.
  static ExpenseTemplate _templateOf(String id, TemplateDraft draft) {
    final income = draft.kind == EntryKind.fixedIncome;
    return ExpenseTemplate(
      id: id,
      kind: draft.kind,
      title: draft.title.trim(),
      amount: draft.amount,
      categoryId: income ? null : draft.categoryId ?? '',
      paymentMethodId: income ? null : draft.paymentMethodId ?? '',
      memberId: draft.memberId,
      dueDay: draft.dueDay ?? lastDueDay,
      dayOff: draft.dayOff,
    );
  }

  /// 뒤 달에 넣는 항목. 실제 저장소의 `laterEntryDraft`와 같다(예정일은 [holidays]와 한 달의 시작일 [startDay]로 정한
  /// 기간 안에서 정하고, 쉬는 날이면 반복 설정대로 옮긴다).
  static EntryDraft laterEntryOf(
    TemplateDraft draft,
    YearMonth month, {
    required Holidays holidays,
    int startDay = ledgerCalendarStartDay,
  }) => _templateOf(
    '',
    draft,
  ).draftFor(month, holidays: holidays, startDay: startDay);
}

/// 화면 테스트용 가짜 할부 저장소.
///
/// 할부를 더하거나 그만하면 잇는 가짜 항목 저장소([entries], `linkActivity`가 잇는다)의 그달 추가 지출도 같이 바꾼다.
/// 실제 저장소의 약속을 지킨다: 쓰기는 [offline]이면 모두 실패하고, 없는 할부를 그만하면 notFound로 실패하며,
/// 그달에 이미 있는 회차 항목(휴지통 포함)은 다시 만들지 않는다.
class FakeInstallmentsRepository
    with LogsActivity
    implements InstallmentsRepository {
  FakeInstallmentsRepository([List<Installment> initial = const []])
    : _installments = [...initial];

  final List<Installment> _installments;
  final _changes = StreamController<void>.broadcast();

  /// 그달 항목을 같이 바꿀 가짜 항목 저장소. `linkActivity`가 잇는다. 이으면 그 항목 저장소에도 이 저장소를
  /// 거꾸로 잇는다(`FakeEntriesRepository.installmentSource`, 결제수단을 쓴 적이 있는지 볼 때 할부를 본다).
  FakeEntriesRepository? get entries => _linkedEntries;
  set entries(FakeEntriesRepository? value) {
    _linkedEntries = value;
    value?.installmentSource ??= this;
  }

  FakeEntriesRepository? _linkedEntries;

  /// 쓴 기록.
  final added =
      <
        ({
          String ledgerId,
          InstallmentDraft draft,
          List<YearMonth> months,
          String uid,
        })
      >[];
  final filled =
      <({String ledgerId, YearMonth month, int count, String uid})>[];
  final stopped =
      <({String ledgerId, String id, List<YearMonth> months, String uid})>[];
  final resumed =
      <({String ledgerId, String id, List<YearMonth> months, String uid})>[];

  /// 구독한 가계부 id.
  final watched = <String>[];

  /// true면 연결이 없는 것처럼 모든 쓰기가 실패한다.
  bool offline = false;

  /// true면 다음 쓰기가 [InstallmentWriteException]이 아닌 오류(권한 등)로 실패한다.
  bool failNextWrite = false;

  /// 지금 할부 목록.
  List<Installment> get installments => List.unmodifiable(_installments);

  /// 그사이 상대가 바꾼 것처럼 목록을 바꾼다. 구독 중인 곳에 다시 알린다.
  void put(List<Installment> installments) {
    _installments
      ..clear()
      ..addAll(installments);
    _changes.add(null);
  }

  // 구독을 시작하자마자 바뀜을 듣는다.
  @override
  Stream<List<Installment>> watchInstallments(String ledgerId) {
    watched.add(ledgerId);
    return Stream.multi((controller) {
      controller.add(installments);
      final changes = _changes.stream.listen(
        (_) => controller.add(installments),
      );
      controller.onCancel = changes.cancel;
    });
  }

  @override
  Future<String> add({
    required String ledgerId,
    required InstallmentDraft draft,
    required List<YearMonth> months,
    required String uid,
    bool recordMonth = false,
  }) async {
    _checkOnline();
    added.add((ledgerId: ledgerId, draft: draft, months: months, uid: uid));
    final id = 'installment-new-${added.length}';
    final installment = _installmentOf(id, draft);
    put([..._installments, installment]);
    for (final month in months) {
      _putRound(installment, month);
    }
    if (recordMonth) entries?.recordMonth(ledgerId, draft.startMonth);
    logActivity(
      installmentActivity(ActivityAction.installmentCreate, draft),
      uid,
    );
    return id;
  }

  @override
  Future<int> fill({
    required String ledgerId,
    required YearMonth month,
    required List<Installment> installments,
    required String uid,
    bool recordMonth = false,
  }) async {
    _checkOnline();
    var count = 0;
    for (final given in installments) {
      // 실제처럼 서버의 지금 값을 다시 읽는다. 그사이 그만한 할부는 건너뛴다.
      final current = _installments.where((i) => i.id == given.id).firstOrNull;
      final round = current?.roundOf(month);
      if (current == null || round == null) continue;
      // 휴지통에 넣은 회차도 있는 것으로 보고 다시 만들지 않는다.
      if (entries
              ?.monthOf(month)
              .extraIds
              .contains(current.entryIdOfRound(round)) ??
          false) {
        continue;
      }
      _putRound(current, month);
      count++;
    }
    if (recordMonth) entries?.recordMonth(ledgerId, month);
    filled.add((ledgerId: ledgerId, month: month, count: count, uid: uid));
    return count;
  }

  @override
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required List<YearMonth> months,
    required String uid,
  }) async {
    _checkOnline();
    final installment = _existing(id);
    stopped.add((ledgerId: ledgerId, id: id, months: months, uid: uid));
    final trashed = [
      for (final month in months)
        if (installment.roundOf(month) case final round?)
          if (entries?.liveFixed(
                month,
                EntryKind.extra,
                installment.entryIdOfRound(round),
              ) !=
              null)
            month,
    ];
    put([..._installments.where((i) => i.id != id)]);
    for (final month in trashed) {
      entries?.trashFixed(
        month,
        EntryKind.extra,
        installment.entryIdOfRound(installment.roundOf(month)!),
      );
    }
    logActivity(
      installmentActivity(
        ActivityAction.installmentDelete,
        _draftOf(installment),
      ),
      uid,
    );
    return trashed;
  }

  @override
  Future<void> resume({
    required String ledgerId,
    required Installment installment,
    required List<YearMonth> months,
    required String uid,
  }) async {
    _checkOnline();
    resumed.add((
      ledgerId: ledgerId,
      id: installment.id,
      months: months,
      uid: uid,
    ));
    for (final month in months) {
      if (installment.roundOf(month) case final round?) {
        entries?.restoreFixed(
          month,
          EntryKind.extra,
          installment.entryIdOfRound(round),
        );
      }
    }
    if (_installments.any((i) => i.id == installment.id)) return;
    put([..._installments, installment]);
    logActivity(
      installmentActivity(
        ActivityAction.installmentRestore,
        _draftOf(installment),
      ),
      uid,
    );
  }

  void _putRound(Installment installment, YearMonth month) {
    final round = installment.roundOf(month);
    final draft = installment.draftFor(month);
    if (round == null || draft == null) return;
    entries?.putFixed(month, installment.entryIdOfRound(round), draft);
  }

  void _checkOnline() {
    if (failNextWrite) {
      failNextWrite = false;
      throw FakeFailure('write failed');
    }
    if (offline) {
      throw const InstallmentWriteException(InstallmentWriteFailure.offline);
    }
  }

  Installment _existing(String id) =>
      _installments.where((i) => i.id == id).firstOrNull ??
      (throw const InstallmentWriteException(InstallmentWriteFailure.notFound));

  static InstallmentDraft _draftOf(Installment installment) => InstallmentDraft(
    title: installment.title,
    amount: installment.amount,
    months: installment.months,
    startMonth: installment.startMonth,
    paymentMethodId: installment.paymentMethodId,
    memberId: installment.memberId,
    fee: installment.fee,
    freeMonths: installment.freeMonths,
  );

  // 저장한 문서를 다시 읽은 것과 같은 할부. 실제 저장소는 제목 앞뒤 공백을 뺀다.
  static Installment _installmentOf(String id, InstallmentDraft draft) =>
      Installment(
        id: id,
        title: draft.title.trim(),
        amount: draft.amount,
        months: draft.months,
        startMonth: draft.startMonth,
        paymentMethodId: draft.paymentMethodId,
        memberId: draft.memberId,
        fee: draft.fee,
        freeMonths: draft.freeMonths,
      );
}

/// 화면 테스트용 가짜 변경 기록 저장소. 다른 가짜 저장소가 쓸 때 [log]로 기록을 더한다([LogsActivity]).
///
/// 실제 저장소처럼 새것부터 [ActivityRepository.watchRecent]의 개수만 구독으로 알리고, 더 오래된 것은 [loadOlder]로 읽는다.
/// 남기는 기록의 시간은 [now]에서 기록마다 1분씩 늦춘다(시간이 같은 기록이 없게).
class FakeActivityRepository implements ActivityRepository {
  FakeActivityRepository([List<Activity> initial = const []])
    : _items = [...initial];

  final List<Activity> _items;
  final _changes = StreamController<void>.broadcast();

  /// 처음 기록의 시간.
  DateTime Function() now = () => testNow;

  /// 구독한 가계부 id.
  final watched = <String>[];

  /// '더 보기'로 읽은 기록.
  final loads = <({String ledgerId, DateTime before, int limit})>[];

  /// true면 다음 구독이 권한 오류처럼 실패한다.
  bool failNextWatch = false;

  /// true면 다음 '더 보기'가 실패한다.
  bool failNextLoad = false;

  /// 남긴 기록. 남긴 순서(오래된 것부터)다.
  List<Activity> get activities => List.unmodifiable(_items);

  /// 남긴 기록의 동작과 요약. 남긴 순서다.
  List<ActivityDraft> get logged => [
    for (final item in _items)
      if (item.action case final action?) ActivityDraft(action, item.summary),
  ];

  /// [uid]가 [draft]를 남긴 것처럼 기록을 더하고 id를 돌려준다. 실제 저장소처럼 요약을 규칙의 길이로 자른다.
  String log(ActivityDraft draft, {required String uid}) {
    final id = 'activity-${_items.length + 1}';
    _items.add(
      Activity(
        id: id,
        actorUid: uid,
        action: draft.action,
        summary: clampActivitySummary(draft.summary),
        at: now().add(Duration(minutes: _items.length)),
      ),
    );
    _changes.add(null);
    return id;
  }

  /// 서버가 거부한 일괄 쓰기처럼 [id] 기록을 뺀다.
  void drop(String id) {
    _items.removeWhere((item) => item.id == id);
    _changes.add(null);
  }

  /// 상대가 남긴 것처럼 기록을 바꾼다. 구독 중인 곳에 다시 알린다.
  void put(List<Activity> items) {
    _items
      ..clear()
      ..addAll(items);
    _changes.add(null);
  }

  // 새것부터. 아직 서버에 닿지 않은 기록(시간 없음)이 맨 앞이다.
  List<Activity> get _newestFirst => [..._items]
    ..sort((a, b) {
      final (aAt, bAt) = (a.at, b.at);
      if (aAt == null || bAt == null) {
        return (aAt == null ? 0 : 1) - (bAt == null ? 0 : 1);
      }
      return bAt.compareTo(aAt);
    });

  @override
  Stream<List<Activity>> watchRecent(
    String ledgerId, {
    int limit = activityPageSize,
  }) {
    watched.add(ledgerId);
    if (failNextWatch) {
      failNextWatch = false;
      return Stream.error(FakeFailure('watchRecent failed'));
    }
    return Stream.multi((controller) {
      controller.add([..._newestFirst.take(limit)]);
      final changes = _changes.stream.listen(
        (_) => controller.add([..._newestFirst.take(limit)]),
      );
      controller.onCancel = changes.cancel;
    });
  }

  @override
  Future<List<Activity>> loadOlder(
    String ledgerId, {
    required DateTime before,
    int limit = activityPageSize,
  }) async {
    loads.add((ledgerId: ledgerId, before: before, limit: limit));
    if (failNextLoad) {
      failNextLoad = false;
      throw FakeFailure('loadOlder failed');
    }
    return [
      ..._newestFirst
          .where((item) => item.at?.isBefore(before) ?? false)
          .take(limit),
    ];
  }
}

/// 공휴일 가짜. 해마다 정해 둔 공휴일을 내보내고, 구독한 해([watched])와 서버에서 읽은 해([loaded])를 남긴다(읽기 횟수 확인용).
///
/// [server]를 주면 서버 읽기([loadYear])는 그 값을 돌려준다. 기기에 받아 둔 값(구독)과 서버 값이 다른 경우를 흉내 낸다.
class FakeHolidaysRepository implements HolidaysRepository {
  FakeHolidaysRepository([
    Map<int, Holidays> years = const {},
    Map<int, Holidays>? server,
  ]) : _years = {...years},
       _server = {...(server ?? years)};

  final Map<int, Holidays> _years;
  final Map<int, Holidays> _server;
  final watched = <int>[];
  final loaded = <int>[];

  /// true면 구독과 서버 읽기가 권한 오류처럼(연결 문제가 아닌 예상 밖 실패로) 실패한다.
  bool failing = false;

  /// true면 연결이 없는 것처럼 서버 읽기가 [HolidaysReadFailure.offline]으로 실패한다. 구독은 기기에 받아 둔 값을 낸다.
  bool offline = false;

  /// 값을 넣으면 구독이 이것이 끝난 뒤에 공휴일을 낸다. 공휴일을 늦게 받는 경우를 흉내 낸다.
  Future<void>? holdWatch;

  @override
  Stream<Holidays> watchYear(int year) {
    watched.add(year);
    if (failing) return Stream.error(const FakeFailure('holidays failed'));
    final holidays = _years[year] ?? const Holidays();
    final hold = holdWatch;
    if (hold != null) return Stream.fromFuture(hold.then((_) => holidays));
    return Stream.value(holidays);
  }

  @override
  Future<Holidays> loadYear(int year) async {
    loaded.add(year);
    if (failing) throw const FakeFailure('holidays failed');
    if (offline) {
      throw const HolidaysReadException(HolidaysReadFailure.offline);
    }
    return _server[year] ?? const Holidays();
  }
}

/// 기기 저장소의 앱 테마 가짜. 저장한 값([stored])을 메모리에 두고, 저장한 적이 없으면 실제처럼 시스템이다.
///
/// 저장에 성공해야 [stored]가 바뀐다. 같은 가짜를 새 앱에 넘기면 다시 켠 것처럼 저장한 값을 읽는다.
class FakeThemeModeRepository implements ThemeModeRepository {
  FakeThemeModeRepository([this.stored = AppThemeMode.system]);

  /// 기기에 저장돼 있는 값.
  AppThemeMode stored;

  /// 읽은 횟수.
  int loads = 0;

  /// 저장하라고 받은 값(실패한 것 포함).
  final saves = <AppThemeMode>[];

  /// true면 다음 읽기가 기기 저장소 오류로 실패한다.
  bool failNextLoad = false;

  /// true면 다음 저장이 기기 저장소 오류로 실패한다.
  bool failNextSave = false;

  /// 값을 넣으면 저장을 끝내기 전에 이것이 끝나기를 기다린다. 저장하는 동안의 화면·상태를 보는 테스트가 쓴다.
  Future<void>? holdSave;

  @override
  Future<AppThemeMode> load() async {
    loads++;
    if (failNextLoad) {
      failNextLoad = false;
      throw const FakeFailure('load failed');
    }
    return stored;
  }

  @override
  Future<void> save(AppThemeMode mode) async {
    saves.add(mode);
    final hold = holdSave;
    if (hold != null) await hold;
    if (failNextSave) {
      failNextSave = false;
      throw const FakeFailure('save failed');
    }
    stored = mode;
  }
}

/// 푸시 알림 가짜. 서버의 토큰 목록([tokensOf])과 기기의 알림 권한·토큰을 메모리에 둔다.
///
/// 실제처럼 권한은 한 번만 묻고([asks]) 그 뒤로는 같은 답을 돌려준다. 토큰 목록은 [pushTokensMax]개까지이고
/// 넘치면 오래된 것부터 버린다. 연결이 없으면([online]이 false) 목록 쓰기는 실패하고 기기 토큰 없애기는 false다.
class FakePushRepository implements PushRepository {
  FakePushRepository({this.grants = true, this.deviceGivesToken = true});

  /// 권한을 물으면 사람이 허락할지.
  bool grants;

  /// 기기가 FCM 토큰을 주는지. false면 iOS에서 APNs가 준비되지 않은 것과 같다.
  bool deviceGivesToken;

  /// false면 연결이 없다.
  bool online = true;

  /// 이 기기의 지금 토큰. 없애면([forgetDevice]) 다음 토큰으로 바뀐다.
  String deviceToken = 'device-token-1';

  /// 권한을 물은 답. null이면 아직 묻지 않았다.
  bool? answered;

  /// true면 다음 권한 읽기가 실패한다.
  bool failNextPermission = false;

  /// true면 다음 권한 묻기가 답을 받지 못하고 실패한다.
  bool failNextRequest = false;

  /// OS 권한 창을 띄운 횟수.
  int asks = 0;

  /// 기기 토큰을 없앤 횟수(성공한 것만).
  int forgets = 0;

  /// 값을 넣으면 다음 토큰 없애기가 끝난 바로 뒤에 한 번 부른다. 탈퇴하는 사이 다른 기기에서 생긴 일을 흉내 낸다.
  void Function()? afterNextForget;

  /// 기기 등록을 부른 횟수(실패한 것 포함).
  int registrations = 0;

  /// 값을 넣으면 그 뒤에 부른 기기 등록이 이것이 끝나기를 기다린다. 성공할지는 끝난 뒤의 상태로 정한다.
  /// 등록하는 동안 다른 일이 생기는 경우를 흉내 낸다.
  Future<void>? holdRegister;

  final _tokens = <String, List<String>>{};

  /// 서버에 있는 [uid]의 토큰 목록. 없으면 빈 목록.
  List<String> tokensOf(String uid) => List.unmodifiable(_tokens[uid] ?? []);

  /// 서버에 [uid]의 토큰 목록 문서가 있는지.
  bool hasTokenDoc(String uid) => _tokens.containsKey(uid);

  /// 서버에 토큰 목록을 미리 넣는다.
  void seedTokens(String uid, List<String> tokens) =>
      _tokens[uid] = [...tokens];

  @override
  Future<PushPermission> permission() async {
    if (failNextPermission) {
      failNextPermission = false;
      throw const FakeFailure('permission failed');
    }
    return switch (answered) {
      null => PushPermission.notAsked,
      true => PushPermission.granted,
      false => PushPermission.denied,
    };
  }

  @override
  Future<bool> requestPermission() async {
    if (failNextRequest) {
      failNextRequest = false;
      throw const FakeFailure('request failed');
    }
    final previous = answered;
    if (previous != null) return previous;
    asks++;
    return answered = grants;
  }

  @override
  Future<bool> registerDevice(String uid) async {
    registrations++;
    final hold = holdRegister;
    if (hold != null) await hold;
    if (!deviceGivesToken) return false;
    if (!online) throw const FakeFailure('offline');
    final next = [
      for (final token in _tokens[uid] ?? const <String>[])
        if (token != deviceToken) token,
      deviceToken,
    ];
    _tokens[uid] = next.length <= pushTokensMax
        ? next
        : next.sublist(next.length - pushTokensMax);
    return true;
  }

  @override
  Future<bool> forgetDevice() async {
    if (!online) return false;
    forgets++;
    deviceToken = 'device-token-${forgets + 1}';
    final after = afterNextForget;
    afterNextForget = null;
    after?.call();
    return true;
  }

  @override
  Future<void> deleteTokens(String uid) async {
    if (!online) throw const FakeFailure('offline');
    _tokens.remove(uid);
  }
}

/// 탈퇴 사유 가짜. 남긴 사유를 [saved]에 순서대로 둔다.
///
/// 실제처럼 남기지 못하면 [DeletionFeedbackWriteException]이다([failNextSave], 한 번만 실패하고 스스로 꺼진다).
class FakeDeletionFeedbackRepository implements DeletionFeedbackRepository {
  /// 남긴 사유.
  final saved = <DeletionFeedback>[];

  /// true면 다음 남기기가 실패한다.
  bool failNextSave = false;

  @override
  Future<void> save(DeletionFeedback feedback) async {
    if (failNextSave) {
      failNextSave = false;
      throw const DeletionFeedbackWriteException();
    }
    saved.add(feedback);
  }
}

/// 사용 기록 가짜. 남긴 이벤트를 [logged]에 순서대로 둔다.
class FakeProductEventsRepository implements ProductEventsRepository {
  final logged = <ProductEvent>[];

  /// 화면 조회를 뺀 이벤트.
  List<ProductEvent> get actions =>
      logged.where((event) => event is! ScreenViewed).toList();

  /// 연 화면의 경로 틀.
  List<String> get screens => [
    for (final event in logged)
      if (event case ScreenViewed(:final screen)) screen,
  ];

  @override
  void log(ProductEvent event) => logged.add(event);
}

/// 사용자와 가계부가 같은 경우에만 마지막 결제수단을 돌려준다.
class FakeEntryPreferencesRepository implements EntryPreferencesRepository {
  final methods = <(String, String), String>{};
  bool fail = false;

  @override
  Future<String?> load({required String uid, required String ledgerId}) async {
    if (fail) throw const FakeFailure('load');
    return methods[(uid, ledgerId)];
  }

  @override
  Future<void> save({
    required String uid,
    required String ledgerId,
    required String methodId,
  }) async {
    if (fail) throw const FakeFailure('save');
    methods[(uid, ledgerId)] = methodId;
  }
}

/// 알림 내역 가짜. 사람마다 서버가 남긴 알림을 메모리에 둔다([put]).
///
/// 실제처럼 새것부터 정한 개수만 구독으로 알리고, 여러 가계부의 알림이 섞여 있어도 거르지 않는다.
/// 연결이 없으면([online]이 false) 지우기는 실패하고 아무것도 지우지 않는다.
class FakeNotificationsRepository implements NotificationsRepository {
  FakeNotificationsRepository([
    Map<String, List<AppNotification>> initial = const {},
  ]) : _items = {
         for (final MapEntry(key: uid, value: items) in initial.entries)
           uid: [...items],
       };

  final Map<String, List<AppNotification>> _items;
  final _changes = StreamController<void>.broadcast();

  /// false면 연결이 없다.
  bool online = true;

  /// true면 다음 구독이 권한 오류처럼 실패한다.
  bool failNextWatch = false;

  /// 모두 지우기를 부른 횟수(실패한 것 포함).
  int deletes = 0;

  /// 구독한 사람과 개수.
  final watched = <({String uid, int limit})>[];

  /// 지금 듣고 있는 구독 수.
  int listening = 0;

  /// 서버에 있는 [uid]의 알림 내역.
  List<AppNotification> notificationsOf(String uid) =>
      List.unmodifiable(_items[uid] ?? const []);

  /// 서버가 남긴 것처럼 [uid]의 알림 내역을 바꾼다. 구독 중인 곳에 다시 알린다.
  void put(String uid, List<AppNotification> items) {
    _items[uid] = [...items];
    _changes.add(null);
  }

  @override
  Stream<List<AppNotification>> watchRecent(
    String uid, {
    int limit = notificationPageSize,
  }) {
    watched.add((uid: uid, limit: limit));
    if (failNextWatch) {
      failNextWatch = false;
      return Stream.error(const FakeFailure('watchRecent failed'));
    }
    List<AppNotification> newest() => [
      ...([...?_items[uid]]..sort((a, b) => b.at.compareTo(a.at))).take(limit),
    ];
    return Stream.multi((controller) {
      listening++;
      controller.add(newest());
      final changes = _changes.stream.listen((_) => controller.add(newest()));
      controller.onCancel = () {
        listening--;
        return changes.cancel();
      };
    });
  }

  @override
  Future<void> deleteAll(String uid) async {
    deletes++;
    if (!online) throw const FakeFailure('offline');
    _items.remove(uid);
    _changes.add(null);
  }
}
