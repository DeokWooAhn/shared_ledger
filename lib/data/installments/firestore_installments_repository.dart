import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/activity/activity_summary.dart';
import '../../domain/model/activity.dart';
import '../../domain/model/installment.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/trashed_entry.dart';
import '../../domain/model/year_month.dart';
import '../../domain/repository/installments_repository.dart';
import '../activity/firestore_activity_repository.dart';
import '../entries/firestore_entries_repository.dart';
import '../ledger/firestore_ledger_repository.dart';

class FirestoreInstallmentsRepository implements InstallmentsRepository {
  FirestoreInstallmentsRepository(this._firestore, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final DateTime Function() _now;

  DocumentReference<Map<String, dynamic>> _ledger(String ledgerId) =>
      _firestore.collection('ledgers').doc(ledgerId);

  CollectionReference<Map<String, dynamic>> _installments(String ledgerId) =>
      _ledger(ledgerId).collection('installments');

  // 할부 [id]의 [round]회차 항목 문서. 추가 지출이고 문서 id가 `{할부 id}_{회차}`로 정해져 있다.
  DocumentReference<Map<String, dynamic>> _entry(
    String ledgerId,
    YearMonth month,
    String id,
    int round,
  ) => _ledger(ledgerId)
      .collection('months')
      .doc(month.id)
      .collection(entryCollection(EntryKind.extra))
      .doc('${id}_$round');

  @override
  Stream<List<Installment>> watchInstallments(String ledgerId) =>
      _installments(ledgerId).snapshots().map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ?installmentFromFirestore(doc.id, doc.data()),
        ],
      );

  @override
  Future<String> add({
    required String ledgerId,
    required InstallmentDraft draft,
    required List<YearMonth> months,
    required String uid,
    bool recordMonth = false,
  }) async {
    // 새 id라 그 달들에 같은 id의 항목이 있을 수 없어서 읽지 않고 만든다.
    final doc = _installments(ledgerId).doc();
    final saved = _installmentOf(doc.id, draft);
    await _writeOnline(ledgerId, uid, (transaction) async {
      transaction.set(doc, newInstallmentData(draft, uid: uid));
      for (final month in months) {
        if (saved.roundOf(month) case final round?) {
          transaction.set(
            _entry(ledgerId, month, doc.id, round),
            newEntryData(saved.draftFor(month)!, uid: uid),
          );
        }
      }
      if (recordMonth) {
        transaction.update(
          _ledger(ledgerId),
          recordMonthUpdate(draft.startMonth),
        );
      }
      return [installmentActivity(ActivityAction.installmentCreate, draft)];
    });
    return doc.id;
  }

  @override
  Future<int> fill({
    required String ledgerId,
    required YearMonth month,
    required List<Installment> installments,
    required String uid,
    bool recordMonth = false,
  }) async {
    if (installments.isEmpty && !recordMonth) return 0;
    try {
      return await _firestore.runTransaction(timeout: _onlineTimeout, (
        transaction,
      ) async {
        // 트랜잭션은 읽기를 모두 마친 뒤에 써야 한다.
        final missing =
            <(Installment, int, DocumentReference<Map<String, dynamic>>)>[];
        for (final installment in installments) {
          // 넘겨받은 목록은 기기에 남은 캐시일 수 있다. 그사이 상대가 그만한 할부로 다시 만들지 않게,
          // 서버의 할부 문서를 같은 트랜잭션에서 읽어 없으면 건너뛰고 있으면 그 최신 값으로 채운다.
          final doc = await transaction.get(
            _installments(ledgerId).doc(installment.id),
          );
          final current = switch (doc.data()) {
            final data? => installmentFromFirestore(doc.id, data),
            null => null,
          };
          final round = current?.roundOf(month);
          if (current == null || round == null) continue;
          final entryDoc = _entry(ledgerId, month, current.id, round);
          if (!(await transaction.get(entryDoc)).exists) {
            missing.add((current, round, entryDoc));
          }
        }
        for (final (installment, _, doc) in missing) {
          transaction.set(
            doc,
            newEntryData(installment.draftFor(month)!, uid: uid),
          );
        }
        if (recordMonth) {
          transaction.update(_ledger(ledgerId), recordMonthUpdate(month));
        }
        return missing.length;
      });
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw const InstallmentWriteException(InstallmentWriteFailure.offline);
      }
      rethrow;
    }
  }

  @override
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required List<YearMonth> months,
    required String uid,
  }) async {
    final doc = _installments(ledgerId).doc(id);
    var trashed = <YearMonth>[];
    await _writeOnline(ledgerId, uid, (transaction) async {
      final data = (await transaction.get(doc)).data();
      if (data == null) {
        throw const InstallmentWriteException(InstallmentWriteFailure.notFound);
      }
      final installment = installmentFromFirestore(id, data);
      final targets = <DocumentReference<Map<String, dynamic>>>[];
      final targetMonths = <YearMonth>[];
      for (final month in months) {
        final round = installment?.roundOf(month);
        if (round == null) continue;
        final entryDoc = _entry(ledgerId, month, id, round);
        final entry = (await transaction.get(entryDoc)).data();
        // 없거나 이미 휴지통에 있으면 건드리지 않는다(그사이 상대가 바꿨다).
        if (entry == null || entryIsTrashed(entry, hasPendingWrites: false)) {
          continue;
        }
        targets.add(entryDoc);
        targetMonths.add(month);
      }
      // 할부를 지워 다시 만들어지지 않으니 휴지통 항목은 보통처럼 자동으로 지워지게 한다.
      final purgeAt = _now().add(trashRetention);
      transaction.delete(doc);
      for (final entryDoc in targets) {
        transaction.update(
          entryDoc,
          trashEntryUpdate(uid: uid, purgeAt: purgeAt),
        );
      }
      trashed = targetMonths;
      return [
        installmentActivity(
          ActivityAction.installmentDelete,
          installment == null ? null : installmentDraftOf(installment),
        ),
      ];
    });
    return trashed;
  }

  @override
  Future<void> resume({
    required String ledgerId,
    required Installment installment,
    required List<YearMonth> months,
    required String uid,
  }) {
    final doc = _installments(ledgerId).doc(installment.id);
    return _writeOnline(ledgerId, uid, (transaction) async {
      final exists = (await transaction.get(doc)).exists;
      final inTrash = <DocumentReference<Map<String, dynamic>>>[];
      for (final month in months) {
        if (installment.roundOf(month) case final round?) {
          final entryDoc = _entry(ledgerId, month, installment.id, round);
          final data = (await transaction.get(entryDoc)).data();
          if (data != null && entryIsTrashed(data, hasPendingWrites: false)) {
            inTrash.add(entryDoc);
          }
        }
      }
      final draft = installmentDraftOf(installment);
      if (!exists) transaction.set(doc, newInstallmentData(draft, uid: uid));
      for (final entryDoc in inTrash) {
        transaction.update(entryDoc, restoreEntryUpdate(uid: uid));
      }
      return [
        if (!exists)
          installmentActivity(ActivityAction.installmentRestore, draft),
      ];
    });
  }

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

  // 트랜잭션은 서버에 닿아야 끝나서 오프라인이면 실패한다. 연결이 끊긴 채로 오래 기다리지 않게 10초만 기다린다.
  // [write]가 돌려준 변경 기록을 같은 트랜잭션에 남긴다. 빈 목록이면 남기지 않는다.
  Future<void> _writeOnline(
    String ledgerId,
    String uid,
    Future<List<ActivityDraft>> Function(Transaction transaction) write,
  ) async {
    try {
      await _firestore.runTransaction((transaction) async {
        for (final activity in await write(transaction)) {
          addActivity(
            transaction,
            _firestore,
            ledgerId: ledgerId,
            draft: activity,
            uid: uid,
            now: _now(),
          );
        }
      }, timeout: _onlineTimeout);
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw const InstallmentWriteException(InstallmentWriteFailure.offline);
      }
      rethrow;
    }
  }

  static const _onlineTimeout = Duration(seconds: 10);
}

/// 새 할부 문서. `firestore.rules`의 validInstallment·createdNow와 필드가 같아야 한다.
///
/// 수수료와 무이자 회차 수는 0이면 넣지 않는다(무이자 할부 문서를 단순하게 둔다).
Map<String, Object> newInstallmentData(
  InstallmentDraft draft, {
  required String uid,
}) => {
  'title': draft.title.trim(),
  'amount': draft.amount,
  'months': draft.months,
  'startMonth': draft.startMonth.id,
  'paymentMethodId': draft.paymentMethodId,
  'memberId': draft.memberId,
  if (draft.fee > 0) 'fee': draft.fee,
  if (draft.freeMonths > 0) 'freeMonths': draft.freeMonths,
  'createdBy': uid,
  'updatedBy': uid,
  'createdAt': FieldValue.serverTimestamp(),
  'updatedAt': FieldValue.serverTimestamp(),
};

/// [installment]를 저장할 값으로 바꾼다. 되돌리기와 변경 기록이 쓴다.
InstallmentDraft installmentDraftOf(Installment installment) =>
    InstallmentDraft(
      title: installment.title,
      amount: installment.amount,
      months: installment.months,
      startMonth: installment.startMonth,
      paymentMethodId: installment.paymentMethodId,
      memberId: installment.memberId,
      fee: installment.fee,
      freeMonths: installment.freeMonths,
    );

/// Firestore 할부 문서를 [Installment]로 바꾼다.
///
/// 회차 항목을 만드는 데 쓰는 값(금액·개월 수·시작 달·결제수단·누가)이 없거나 잘못됐으면 null.
/// 제목은 없어도 빈 제목으로 살리고, 수수료·무이자 회차 수가 잘못됐으면 0으로 본다.
Installment? installmentFromFirestore(String id, Map<String, dynamic> data) {
  final amount = switch (data['amount']) {
    final int won when won >= 0 => won,
    _ => null,
  };
  final months = switch (data['months']) {
    final int count
        when count >= installmentMinMonths && count <= installmentMaxMonths =>
      count,
    _ => null,
  };
  final startMonth = switch (data['startMonth']) {
    final String month => YearMonth.tryParse(month),
    _ => null,
  };
  final paymentMethodId = switch (data['paymentMethodId']) {
    final String value when value.isNotEmpty => value,
    _ => null,
  };
  final memberId = data['memberId'];
  if (amount == null ||
      months == null ||
      startMonth == null ||
      paymentMethodId == null ||
      memberId is! String) {
    return null;
  }
  final fee = switch (data['fee']) {
    final int won when won >= 0 => won,
    _ => 0,
  };
  final freeMonths = switch (data['freeMonths']) {
    final int count when count >= 0 && count < months => count,
    _ => 0,
  };
  return Installment(
    id: id,
    title: switch (data['title']) {
      final String title => title,
      _ => '',
    },
    amount: amount,
    months: months,
    startMonth: startMonth,
    paymentMethodId: paymentMethodId,
    memberId: memberId,
    // 수수료를 붙일 회차가 없으면 무이자로 본다(모델의 계산과 같다).
    fee: freeMonths >= months ? 0 : fee,
    freeMonths: freeMonths,
  );
}
