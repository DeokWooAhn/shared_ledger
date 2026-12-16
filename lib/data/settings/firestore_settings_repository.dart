import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/model/activity.dart';
import '../../domain/model/category.dart';
import '../../domain/model/member.dart';
import '../../domain/model/payment_method.dart';
import '../activity/firestore_activity_repository.dart';
import '../ledger/firestore_ledger_repository.dart';
import '../../domain/activity/activity_summary.dart';
import '../../domain/repository/settings_repository.dart';

class FirestoreSettingsRepository implements SettingsRepository {
  FirestoreSettingsRepository(this._firestore, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final DateTime Function() _now;

  CollectionReference<Map<String, dynamic>> _settings(
    String ledgerId,
    String name,
  ) => _firestore.collection('ledgers').doc(ledgerId).collection(name);

  DocumentReference<Map<String, dynamic>> _ledger(String ledgerId) =>
      _firestore.collection('ledgers').doc(ledgerId);

  @override
  Stream<List<Member>> watchMembers(String ledgerId) =>
      _settings(ledgerId, 'members').snapshots().map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ?memberFromFirestore(ledgerId, doc.id, doc.data()),
        ]..sort((a, b) => a.slot.index.compareTo(b.slot.index)),
      );

  @override
  Stream<List<Category>> watchCategories(String ledgerId) =>
      _settings(ledgerId, 'categories').snapshots().map(
        (snapshot) => [
          for (final doc in _inOrder(snapshot.docs))
            ?categoryFromFirestore(doc.id, doc.data()),
        ],
      );

  @override
  Stream<List<PaymentMethod>> watchPaymentMethods(String ledgerId) =>
      _settings(ledgerId, 'paymentMethods').snapshots().map(
        (snapshot) => [
          for (final doc in _inOrder(snapshot.docs))
            ?paymentMethodFromFirestore(doc.id, doc.data()),
        ],
      );

  @override
  Future<void> renameMember({
    required String ledgerId,
    required MemberSlot slot,
    required String name,
    required String uid,
  }) => _renameMember(ledgerId: ledgerId, slot: slot, name: name, uid: uid);

  @override
  Future<bool> nameJoinedSlot({
    required String ledgerId,
    required MemberSlot slot,
    required String name,
    required String uid,
  }) async {
    var renamed = false;
    await _renameMember(
      ledgerId: ledgerId,
      slot: slot,
      name: name,
      uid: uid,
      // 트랜잭션은 다시 시도될 수 있어서 시도마다 결과를 다시 적는다.
      skipIf: (current) {
        final skip = memberLastEditedBy(current, uid);
        renamed = !skip;
        return skip;
      },
    );
    return renamed;
  }

  // 이름표 이름 바꾸기. [skipIf]가 지금 문서를 보고 true면 아무것도 쓰지 않는다.
  Future<void> _renameMember({
    required String ledgerId,
    required MemberSlot slot,
    required String name,
    required String uid,
    bool Function(Map<String, dynamic>? current)? skipIf,
  }) {
    final doc = _settings(ledgerId, 'members').doc(slot.name);
    return _writeOnline(ledgerId, uid, (transaction) async {
      // 보기 전용도 자기 이름은 바꾸지만 변경 기록은 쓸 수 없다. 같은 트랜잭션이라 남기려 하면
      // 이름 바꾸기까지 막혀서, 기록을 남길 수 있는지 가계부를 읽어 먼저 본다([canLogActivityIn]).
      final ledger = ledgerFromFirestore(
        ledgerId,
        (await transaction.get(_ledger(ledgerId))).data() ?? const {},
      );
      final current = (await transaction.get(doc)).data();
      if (skipIf?.call(current) ?? false) return null;
      if (current != null) {
        transaction.update(doc, memberRenameUpdate(name, uid: uid));
      } else {
        transaction.set(doc, newMemberData(name, uid: uid));
      }
      return canLogActivityIn(ledger, uid)
          ? memberRenameActivity(from: _name(current), to: name)
          : null;
    });
  }

  @override
  Future<String> addCategory({
    required String ledgerId,
    required CategoryDraft draft,
    required int order,
    required String uid,
  }) async {
    final doc = _settings(ledgerId, 'categories').doc();
    await _writeOnline(ledgerId, uid, (transaction) async {
      transaction.set(doc, newCategoryData(draft, order: order, uid: uid));
      return categoryActivity(ActivityAction.categoryCreate, draft.name);
    });
    return doc.id;
  }

  @override
  Future<void> updateCategory({
    required String ledgerId,
    required String id,
    required CategoryDraft draft,
    required String uid,
  }) => _updateExisting(
    ledgerId,
    uid,
    _settings(ledgerId, 'categories').doc(id),
    categoryUpdateData(draft, uid: uid),
    (current) => categoryUpdateActivity(
      fromName: _name(current),
      fromSaving: switch (current['countsAsSaving']) {
        final bool saving => saving,
        _ => null,
      },
      name: draft.name,
      countsAsSaving: draft.countsAsSaving,
    ),
  );

  @override
  Future<void> setCategoryHidden({
    required String ledgerId,
    required String id,
    required bool hidden,
    required String uid,
  }) => _updateExisting(
    ledgerId,
    uid,
    _settings(ledgerId, 'categories').doc(id),
    settingHiddenUpdate(hidden: hidden, uid: uid),
    (current) => categoryActivity(
      hidden ? ActivityAction.categoryHide : ActivityAction.categoryShow,
      _name(current) ?? '',
    ),
  );

  @override
  Future<String> addPaymentMethod({
    required String ledgerId,
    required PaymentMethodDraft draft,
    required int order,
    required String uid,
  }) async {
    final doc = _settings(ledgerId, 'paymentMethods').doc();
    await _writeOnline(ledgerId, uid, (transaction) async {
      transaction.set(doc, newPaymentMethodData(draft, order: order, uid: uid));
      return paymentMethodActivity(
        ActivityAction.paymentMethodCreate,
        draft.name,
        draft.kind,
      );
    });
    return doc.id;
  }

  @override
  Future<void> renamePaymentMethod({
    required String ledgerId,
    required String id,
    required String name,
    required String uid,
  }) => _updateExisting(
    ledgerId,
    uid,
    _settings(ledgerId, 'paymentMethods').doc(id),
    paymentMethodRenameUpdate(name, uid: uid),
    (current) => paymentMethodRenameActivity(
      from: _name(current),
      to: name,
      kind: _kind(current),
    ),
  );

  @override
  Future<void> setPaymentMethodHidden({
    required String ledgerId,
    required String id,
    required bool hidden,
    required String uid,
  }) => _updateExisting(
    ledgerId,
    uid,
    _settings(ledgerId, 'paymentMethods').doc(id),
    settingHiddenUpdate(hidden: hidden, uid: uid),
    (current) => paymentMethodActivity(
      hidden
          ? ActivityAction.paymentMethodHide
          : ActivityAction.paymentMethodShow,
      _name(current) ?? '',
      _kind(current),
    ),
  );

  @override
  Future<void> deletePaymentMethod({
    required String ledgerId,
    required String id,
    required String uid,
  }) {
    final doc = _settings(ledgerId, 'paymentMethods').doc(id);
    return _writeOnline(ledgerId, uid, (transaction) async {
      final current = (await transaction.get(doc)).data();
      if (current == null) {
        throw const SettingsWriteException(SettingsWriteFailure.notFound);
      }
      transaction.delete(doc);
      return paymentMethodActivity(
        ActivityAction.paymentMethodDelete,
        _name(current) ?? '',
        _kind(current),
      );
    });
  }

  // 고칠 문서를 읽어 없으면 notFound로 실패한다. 읽은 값(고치기 전)으로 변경 기록을 만든다.
  Future<void> _updateExisting(
    String ledgerId,
    String uid,
    DocumentReference<Map<String, dynamic>> doc,
    Map<String, Object> update,
    ActivityDraft Function(Map<String, dynamic> current) activity,
  ) => _writeOnline(ledgerId, uid, (transaction) async {
    final current = (await transaction.get(doc)).data();
    if (current == null) {
      throw const SettingsWriteException(SettingsWriteFailure.notFound);
    }
    transaction.update(doc, update);
    return activity(current);
  });

  Future<void> _writeOnline(
    String ledgerId,
    String uid,
    Future<ActivityDraft?> Function(Transaction transaction) write,
  ) => runSettingsWrite(
    _firestore,
    ledgerId: ledgerId,
    uid: uid,
    now: _now(),
    write: write,
  );

  static String? _name(Map<String, dynamic>? data) => switch (data?['name']) {
    final String name => name,
    _ => null,
  };

  static PaymentKind? _kind(Map<String, dynamic> data) =>
      PaymentKind.values.asNameMap()[data['kind']];

  // 설정은 몇 개뿐이라 orderBy 대신 앱에서 정렬한다. orderBy는 order가 빠진 문서를 결과에서 빼 버린다.
  static List<QueryDocumentSnapshot<Map<String, dynamic>>> _inOrder(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) => [...docs]
    ..sort((a, b) {
      final byOrder = settingOrder(a.data()).compareTo(settingOrder(b.data()));
      return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
    });
}

/// 설정 쓰기를 트랜잭션으로 한다. 연결이 없거나 10초 안에 서버가 답하지 않으면
/// [SettingsWriteException]([SettingsWriteFailure.offline])으로 실패한다. 가계부 이름 바꾸기와 가계부 나가기도 쓴다.
///
/// [write]가 돌려준 변경 기록을 [uid]의 이름으로 같은 트랜잭션에 남긴다. null이면 남기지 않는다(가계부 나가기에서
/// 보기 전용이나 혼자 쓰던 관리자가 나갈 때).
Future<void> runSettingsWrite(
  FirebaseFirestore firestore, {
  required String ledgerId,
  required String uid,
  required DateTime now,
  required Future<ActivityDraft?> Function(Transaction transaction) write,
}) async {
  try {
    await firestore.runTransaction((transaction) async {
      final activity = await write(transaction);
      if (activity == null) return;
      addActivity(
        transaction,
        firestore,
        ledgerId: ledgerId,
        draft: activity,
        uid: uid,
        now: now,
      );
    }, timeout: const Duration(seconds: 10));
  } on FirebaseException catch (e) {
    if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
      throw const SettingsWriteException(SettingsWriteFailure.offline);
    }
    rethrow;
  }
}

/// 가계부를 만들 때 같은 일괄 쓰기로 넣는 설정 문서 하나. [id]가 null이면 저장소가 새 id를 만든다.
typedef NewSettingDoc = ({
  String collection,
  String? id,
  Map<String, Object> data,
});

/// 새 가계부의 기본 설정: 이름표 두 장, 기본 분류, 기본 결제수단.
/// `firestore.rules`의 설정 create 규칙(공통 기록 필드, 이름표 id·이름 길이, 분류·결제수단 필드)을 통과해야 한다.
List<NewSettingDoc> defaultSettingDocs({
  required String uid,
  required String ownerName,
}) => [
  (
    collection: 'members',
    id: MemberSlot.owner.name,
    data: newMemberData(ownerName, uid: uid),
  ),
  (
    collection: 'members',
    id: MemberSlot.partner.name,
    data: newMemberData(defaultPartnerName, uid: uid),
  ),
  for (final (order, category) in defaultCategories.indexed)
    (
      collection: 'categories',
      id: null,
      data: newCategoryData(category, order: order, uid: uid),
    ),
  for (final (order, method) in defaultPaymentMethods.indexed)
    (
      collection: 'paymentMethods',
      id: null,
      data: newPaymentMethodData(method, order: order, uid: uid),
    ),
];

/// 새 이름표 문서. 이름표가 생기기 전에 만든 가계부에서 이름을 처음 바꿀 때도 쓴다.
Map<String, Object> newMemberData(String name, {required String uid}) => {
  'name': name.trim(),
  ..._createdBy(uid),
};

/// 이름표 문서([data])를 마지막으로 고친 사람이 [uid]인지. 이름표가 없거나 기록이 없으면 false.
bool memberLastEditedBy(Map<String, dynamic>? data, String uid) =>
    data?['updatedBy'] == uid;

/// 이름표 이름을 바꿀 때 쓰는 값. 규칙의 validMember·updatedNow와 같다. 사진(photo)은 건드리지 않는다.
Map<String, Object> memberRenameUpdate(String name, {required String uid}) => {
  'name': name.trim(),
  ..._updatedBy(uid),
};

// 이름표의 사진 포인터. 규칙의 validMemberPhoto와 같은 두 키만 쓴다. 올린 사람은 늘 쓰는 사람([uid])이다.
Map<String, Object> _photoPointer(String revision, String uid) => {
  'uid': uid,
  'revision': revision,
};

/// 이름표가 없던 옛 가계부에서 자기 자리 이름표를 사진과 함께 처음 만들 때 쓰는 값. 규칙의 createsMemberPhoto와 같다.
Map<String, Object> newMemberPhotoData(
  String name,
  String revision, {
  required String uid,
}) => {...newMemberData(name, uid: uid), 'photo': _photoPointer(revision, uid)};

/// 자기 이름표의 사진을 [revision]으로 바꿀 때 쓰는 값. 규칙의 updatesMemberPhoto는 사진과 수정 기록만 바꾸게 한다.
Map<String, Object> memberPhotoSetUpdate(
  String revision, {
  required String uid,
}) => {'photo': _photoPointer(revision, uid), ..._updatedBy(uid)};

/// 자기 이름표의 사진을 지울 때 쓰는 값. null을 넣지 않고 필드를 지운다(규칙은 null 사진을 받지 않는다).
Map<String, Object> memberPhotoRemoveUpdate({required String uid}) => {
  'photo': FieldValue.delete(),
  ..._updatedBy(uid),
};

/// 새 분류 문서. `firestore.rules`의 validCategory·createdNow와 필드가 같아야 한다.
/// 숨김(hidden)은 숨길 때 처음 생긴다.
Map<String, Object> newCategoryData(
  CategoryDraft draft, {
  required int order,
  required String uid,
}) => {
  'name': draft.name.trim(),
  'countsAsSaving': draft.countsAsSaving,
  'order': order,
  ..._createdBy(uid),
};

/// 분류를 고칠 때 쓰는 값. 순서와 숨김은 그대로 둔다.
Map<String, Object> categoryUpdateData(
  CategoryDraft draft, {
  required String uid,
}) => {
  'name': draft.name.trim(),
  'countsAsSaving': draft.countsAsSaving,
  ..._updatedBy(uid),
};

/// 새 결제수단 문서. `firestore.rules`의 validPaymentMethod·createdNow와 필드가 같아야 한다.
Map<String, Object> newPaymentMethodData(
  PaymentMethodDraft draft, {
  required int order,
  required String uid,
}) => {
  'name': draft.name.trim(),
  'kind': draft.kind.name,
  'order': order,
  ..._createdBy(uid),
};

/// 결제수단 이름을 바꿀 때 쓰는 값. 종류는 바꿀 수 없다(규칙의 keepsKind).
Map<String, Object> paymentMethodRenameUpdate(
  String name, {
  required String uid,
}) => {'name': name.trim(), ..._updatedBy(uid)};

/// 분류·결제수단을 숨기거나 다시 보이게 할 때 쓰는 값.
Map<String, Object> settingHiddenUpdate({
  required bool hidden,
  required String uid,
}) => {'hidden': hidden, ..._updatedBy(uid)};

// 설정·항목의 공통 기록 필드(만들 때). 규칙의 createdNow와 같다.
Map<String, Object> _createdBy(String uid) => {
  'createdBy': uid,
  'updatedBy': uid,
  'createdAt': FieldValue.serverTimestamp(),
  'updatedAt': FieldValue.serverTimestamp(),
};

// 고칠 때의 기록 필드. 만든 사람·시간은 그대로 두고 고친 사람·시간만 바꾼다(규칙의 updatedNow).
Map<String, Object> _updatedBy(String uid) => {
  'updatedBy': uid,
  'updatedAt': FieldValue.serverTimestamp(),
};

/// 설정 문서의 정렬 순서. 없거나 숫자가 아니면 맨 뒤.
int settingOrder(Map<String, dynamic> data) => switch (data['order']) {
  final int order => order,
  _ => 1 << 30,
};

/// [ledgerId] 가계부의 Firestore 이름표 문서를 [Member]로 바꾼다. 모르는 id거나 이름이 없으면 null.
///
/// 사진 포인터가 없거나 모양이 다르면(옛 문서, 손상된 값) 사진 없이 이름만 읽는다.
Member? memberFromFirestore(
  String ledgerId,
  String id,
  Map<String, dynamic> data,
) {
  final slot = MemberSlot.values.asNameMap()[id];
  final name = data['name'];
  if (slot == null || name is! String) return null;
  return Member(
    slot: slot,
    name: name,
    photo: memberPhotoFromFirestore(ledgerId, data['photo']),
  );
}

/// 이름표의 사진 포인터(`photo: {uid, revision}`)를 [MemberPhoto]로 바꾼다. 없거나 규칙이 받는 모양이 아니면 null.
MemberPhoto? memberPhotoFromFirestore(String ledgerId, Object? value) {
  if (value is! Map || value.length != 2) return null;
  final uid = value['uid'];
  final revision = value['revision'];
  if (uid is! String ||
      revision is! String ||
      !memberPhotoUidPattern.hasMatch(uid) ||
      !memberPhotoRevisionPattern.hasMatch(revision)) {
    return null;
  }
  return MemberPhoto(ledgerId: ledgerId, uid: uid, revision: revision);
}

/// Firestore 분류 문서를 [Category]로 바꾼다. 이름이 없으면 null.
Category? categoryFromFirestore(String id, Map<String, dynamic> data) {
  final name = data['name'];
  if (name is! String) return null;
  return Category(
    id: id,
    name: name,
    countsAsSaving: data['countsAsSaving'] == true,
    hidden: data['hidden'] == true,
  );
}

/// Firestore 결제수단 문서를 [PaymentMethod]로 바꾼다. 이름이 없거나 모르는 종류면 null.
PaymentMethod? paymentMethodFromFirestore(
  String id,
  Map<String, dynamic> data,
) {
  final name = data['name'];
  final kind = PaymentKind.values.asNameMap()[data['kind']];
  if (name is! String || kind == null) return null;
  return PaymentMethod(
    id: id,
    name: name,
    kind: kind,
    hidden: data['hidden'] == true,
  );
}
