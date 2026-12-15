import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/model/entry_edit.dart';
import '../../domain/model/activity.dart';
import '../../domain/model/expense_template.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/trashed_entry.dart';
import '../../domain/model/year_month.dart';
import '../activity/firestore_activity_repository.dart';
import '../../domain/activity/activity_summary.dart';
import '../entries/firestore_entries_repository.dart';
import '../ledger/firestore_ledger_repository.dart';
import '../../domain/repository/templates_repository.dart';

class FirestoreTemplatesRepository implements TemplatesRepository {
  FirestoreTemplatesRepository(this._firestore, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final DateTime Function() _now;

  CollectionReference<Map<String, dynamic>> _templates(String ledgerId) =>
      _firestore.collection('ledgers').doc(ledgerId).collection('templates');

  @override
  Stream<List<ExpenseTemplate>> watchTemplates(String ledgerId) =>
      _templates(ledgerId).snapshots().map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ?templateFromFirestore(doc.id, doc.data()),
        ],
      );

  // 반복 설정 [id]로 만든 [month]의 [kind](고정 지출·고정 수입) 항목 문서. 문서 id가 반복 설정 id와 같다.
  DocumentReference<Map<String, dynamic>> _entry(
    String ledgerId,
    YearMonth month,
    EntryKind kind,
    String id,
  ) => _firestore
      .collection('ledgers')
      .doc(ledgerId)
      .collection('months')
      .doc(month.id)
      .collection(entryCollection(kind))
      .doc(id);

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
    // 새 id라 뒤 달에 같은 id의 항목이 있을 수 없어서 읽지 않고 만든다.
    final doc = _templates(ledgerId).doc();
    await _writeOnline(ledgerId, uid, (transaction) async {
      transaction.set(doc, newTemplateData(draft, uid: uid));
      transaction.set(
        _entry(ledgerId, month, draft.kind, doc.id),
        newEntryData(entry, uid: uid),
      );
      for (final later in laterMonths) {
        transaction.set(
          _entry(ledgerId, later, draft.kind, doc.id),
          newEntryData(
            laterEntryDraft(
              draft,
              later,
              holidays: holidays,
              startDay: startDay,
            ),
            uid: uid,
          ),
        );
      }
      if (recordMonth) {
        transaction.update(
          _firestore.collection('ledgers').doc(ledgerId),
          recordMonthUpdate(month),
        );
      }
      return [templateActivity(ActivityAction.templateCreate, draft)];
    });
    return doc.id;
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
  }) {
    final doc = _templates(ledgerId).doc(id);
    // 반복 설정의 종류는 바꿀 수 없어서(규칙의 keepsKind) 화면이 알던 종류로 항목 문서를 찾는다.
    final kind = template.kind;
    final current = _entry(ledgerId, month, kind, id);
    return _writeOnline(ledgerId, uid, (transaction) async {
      // 트랜잭션은 읽기를 모두 마친 뒤에 써야 한다.
      final (_, before) = await _existing(transaction, doc);
      final entryBefore = await _liveEntry(transaction, current, kind);
      final later = await _unsettledLater(
        transaction,
        ledgerId,
        kind,
        id,
        laterMonths,
      );
      final beforeDraft = before == null ? null : TemplateDraft.of(before);
      final entryBeforeDraft = entryBefore == null
          ? null
          : EntryDraft.of(entryBefore);
      // 그달 항목은 화면을 연 뒤 상대가 바꾼 칸을 지키고 내가 바꾼 칸만 쓴다. 같은 칸이 겹치면 쓰지 않고 묻는다.
      // 매달 예정일을 새로 골랐으면 그달 예정일이 같아도 내가 바꾼 칸이고, 상대가 바꾼 매달 예정일과도 견준다.
      final theirs = entryBeforeDraft ?? base;
      final (:merged, dueDay: nextDueDay, :conflict) = mergeFixedEntryEdit(
        base: base,
        mine: entry,
        theirs: theirs,
        dueDay: dueDay,
        startDueDay: startDueDay ?? template.dueDay,
        currentDueDay: beforeDraft?.dueDay,
        dayOff: dayOff,
        startDayOff: startDayOff ?? template.dayOff,
        currentDayOff: beforeDraft?.dayOff,
        choice: choice,
      );
      if (conflict != null) throw conflict;
      // 반복 설정은 서버의 지금 값에 내가 바꾼 칸만 얹는다. 지난달을 고쳐도 그 뒤의 반복 설정이 옛 값으로 돌아가지 않고,
      // 겹침에서 상대 값을 고른 칸은 반복 설정에도 상대 값이 남는다. 모양이 잘못돼 읽지 못하면 화면이 알던 값에 얹는다.
      final next = templateAfterEdit(
        beforeDraft ?? template,
        base: base,
        mine: entry,
        merged: merged,
        dueDay: nextDueDay,
        dayOff: dayOff,
        amountForLater: amountForLater,
      );
      if (beforeDraft != next) {
        transaction.update(doc, templateUpdateData(next, uid: uid));
      }
      transaction.update(current, entryUpdateData(merged, uid: uid));
      for (final (month, laterDoc) in later) {
        final update = laterEntryUpdate(
          next,
          month,
          before: beforeDraft,
          dueDay: nextDueDay,
          holidays: holidays,
          uid: uid,
          startDay: startDay,
        );
        if (update != null) transaction.update(laterDoc, update);
      }
      return [
        if (beforeDraft != next)
          templateActivity(
            ActivityAction.templateUpdate,
            next,
            before: beforeDraft,
          ),
        if (entryBeforeDraft != merged)
          entryActivity(
            ActivityAction.entryUpdate,
            month: month,
            kind: kind,
            entry: merged,
            before: entryBeforeDraft,
          ),
      ];
    });
  }

  @override
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required YearMonth month,
    required List<YearMonth> laterMonths,
    required String uid,
  }) async {
    final doc = _templates(ledgerId).doc(id);
    var trashed = <YearMonth>[];
    await _writeOnline(ledgerId, uid, (transaction) async {
      // 종류는 반복 설정 문서를 읽어야 알아서 항목 문서는 그 뒤에 찾는다.
      final (kind, template) = await _existing(transaction, doc);
      final current = _entry(ledgerId, month, kind, id);
      final entry = await _liveEntry(transaction, current, kind);
      final later = await _unsettledLater(
        transaction,
        ledgerId,
        kind,
        id,
        laterMonths,
      );
      // 그달 항목은 이미 지급했거나 받았으면 실제로 오간 돈이라 남기고, 그 전이면 뒤 달과 같이 휴지통에 넣는다.
      // 반복 설정을 지워 다시 만들어지지 않으니 휴지통 항목은 보통처럼 자동으로 지워지게 한다.
      final settled = entry != null && fixedEntrySettled(entry);
      final targets = [if (!settled) (month, current), ...later];
      final purgeAt = _now().add(trashRetention);
      transaction.delete(doc);
      for (final (_, entryDoc) in targets) {
        transaction.update(
          entryDoc,
          trashEntryUpdate(uid: uid, purgeAt: purgeAt),
        );
      }
      trashed = [for (final (month, _) in targets) month];
      return [
        templateActivity(
          ActivityAction.templateDelete,
          template == null ? null : TemplateDraft.of(template),
          kind: kind,
        ),
      ];
    });
    return trashed;
  }

  @override
  Future<void> resume({
    required String ledgerId,
    required ExpenseTemplate template,
    required List<YearMonth> months,
    required String uid,
  }) {
    final doc = _templates(ledgerId).doc(template.id);
    return _writeOnline(ledgerId, uid, (transaction) async {
      final exists = (await transaction.get(doc)).exists;
      final inTrash = <DocumentReference<Map<String, dynamic>>>[];
      for (final month in months) {
        final entryDoc = _entry(ledgerId, month, template.kind, template.id);
        final data = (await transaction.get(entryDoc)).data();
        if (data != null && entryIsTrashed(data, hasPendingWrites: false)) {
          inTrash.add(entryDoc);
        }
      }
      final draft = TemplateDraft.of(template);
      if (!exists) transaction.set(doc, newTemplateData(draft, uid: uid));
      for (final entryDoc in inTrash) {
        transaction.update(entryDoc, restoreEntryUpdate(uid: uid));
      }
      return [
        if (!exists) templateActivity(ActivityAction.templateRestore, draft),
      ];
    });
  }

  // 반복 설정의 종류와 값. 그사이 지워졌으면 notFound로 실패한다.
  // 문서는 있는데 모양이 잘못됐으면 값은 null(기록에는 빈 값으로 남긴다)이고 종류만 읽는다.
  static Future<(EntryKind, ExpenseTemplate?)> _existing(
    Transaction transaction,
    DocumentReference<Map<String, dynamic>> doc,
  ) async {
    final data = (await transaction.get(doc)).data();
    if (data == null) {
      throw const TemplateWriteException(TemplateWriteFailure.notFound);
    }
    return (
      templateKindFromFirestore(data),
      templateFromFirestore(doc.id, data),
    );
  }

  // 휴지통 밖에 있는 그달 [kind] 항목. 없거나 휴지통에 있으면(그사이 상대가 바꿈) notFound로 실패한다. 모양이 잘못됐으면 null.
  static Future<LedgerEntry?> _liveEntry(
    Transaction transaction,
    DocumentReference<Map<String, dynamic>> doc,
    EntryKind kind,
  ) async {
    final data = (await transaction.get(doc)).data();
    if (data == null || entryIsTrashed(data, hasPendingWrites: false)) {
      throw const TemplateWriteException(TemplateWriteFailure.notFound);
    }
    return entryFromFirestore(kind, doc.id, data);
  }

  // [laterMonths]에서 휴지통 밖에 있는 지급 전(받기 전) [id] 항목. 지급했거나 받은 것은 실제로 오간 돈이라 건드리지 않는다.
  Future<List<(YearMonth, DocumentReference<Map<String, dynamic>>)>>
  _unsettledLater(
    Transaction transaction,
    String ledgerId,
    EntryKind kind,
    String id,
    List<YearMonth> laterMonths,
  ) async {
    final unsettled = <(YearMonth, DocumentReference<Map<String, dynamic>>)>[];
    for (final month in laterMonths) {
      final doc = _entry(ledgerId, month, kind, id);
      final data = (await transaction.get(doc)).data();
      if (data == null || entryIsTrashed(data, hasPendingWrites: false)) {
        continue;
      }
      if (entryFromFirestore(kind, id, data) case final entry?
          when !fixedEntrySettled(entry)) {
        unsettled.add((month, doc));
      }
    }
    return unsettled;
  }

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
      }, timeout: const Duration(seconds: 10));
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw const TemplateWriteException(TemplateWriteFailure.offline);
      }
      rethrow;
    }
  }
}

/// 새 반복 설정 문서. `firestore.rules`의 validTemplate·createdNow와 필드가 같아야 한다.
///
/// 금액이 비어 있으면(금액 미정) 넣지 않는다. 고정 수입만 `kind: 'income'`을 넣고 고정 지출은 넣지 않는다.
/// 고정 수입이 생기기 전(2026-10-29) 문서가 모두 고정 지출이라 그 모양을 그대로 둔다.
/// 쉬는 날 처리(`dueDayOff`)도 기본값(그 전 영업일)이면 넣지 않는다(2026-12-15).
Map<String, Object> newTemplateData(
  TemplateDraft draft, {
  required String uid,
}) => {
  if (draft.kind == EntryKind.fixedIncome) 'kind': 'income',
  for (final MapEntry(:key, :value) in _templateFields(draft).entries)
    if (value != null) key: value,
  'createdBy': uid,
  'updatedBy': uid,
  'createdAt': FieldValue.serverTimestamp(),
  'updatedAt': FieldValue.serverTimestamp(),
};

/// 반복 설정을 고칠 때 쓰는 값. 모든 칸을 다시 쓰고, 비운 금액과 기본값으로 돌린 쉬는 날 처리는 필드를 지운다. 종류는 바꿀 수 없어서(규칙의 keepsKind)
/// 쓰지 않는다. 만든 사람·시간은 그대로 두고 고친 사람·시간만 바꾼다(규칙의 updatedNow).
Map<Object, Object> templateUpdateData(
  TemplateDraft draft, {
  required String uid,
}) => {
  for (final MapEntry(:key, :value) in _templateFields(draft).entries)
    key: value ?? FieldValue.delete(),
  'updatedBy': uid,
  'updatedAt': FieldValue.serverTimestamp(),
};

/// 이미 만들어진 뒤 달에 넣을 고정 지출·고정 수입 항목(지급 전·받기 전). 반복 설정 [draft]로 [month]의 예정일을 정한다.
/// 예정일은 [holidays]와 가계부의 한 달의 시작일 [startDay]로 정한 기간 안에서 정하고, 쉬는 날이면 반복 설정의
/// 쉬는 날 처리대로 옮긴다([dueDateIn]).
EntryDraft laterEntryDraft(
  TemplateDraft draft,
  YearMonth month, {
  required Holidays holidays,
  int startDay = ledgerCalendarStartDay,
}) => EntryDraft(
  kind: draft.kind,
  memberId: draft.memberId,
  amount: draft.amount,
  title: draft.title.trim(),
  categoryId: draft.categoryId,
  paymentMethodId: draft.paymentMethodId,
  dueOn: switch (draft.dueDay) {
    final day? => dueDateIn(
      month,
      day,
      holidays: holidays,
      startDay: startDay,
      dayOff: draft.dayOff,
    ),
    null => null,
  },
);

/// 뒤 달의 지급 전 고정 지출(받기 전 고정 수입)을 반복 설정 [next]에 맞출 때 쓰는 값.
///
/// 반복 설정이 [before]에서 바뀐 칸만 바꾸고(뒤 달에서 따로 바뀐 다른 칸은 덮지 않는다) 지급·받음·메모는 그대로 둔다.
/// 바뀐 칸이 없으면 null이다. [before]가 없으면(문서 모양이 잘못됐었다) 반복 설정이 정하는 칸을 모두 맞춘다.
/// 다만 예정일은 이번 고치기에서 매달 예정일을 새로 골랐고([dueDay], 고르지 않았으면 null) 그 날이 반복 설정 [next]에 들어가
/// [before]와 달라졌을 때만 [holidays]와 가계부의 한 달의 시작일 [startDay]로 다시 정한다([dueDateIn]).
/// 매달 예정일은 쉬는 날 처리와 한 묶음이라 쉬는 날 처리만 달라져도 다시 정한다.
/// [before]가 없어도 고르지 않았으면 이미 저장된 예정일을 덮지 않는다.
/// 비운 금액은 필드를 지운다. 고친 사람·시간도 바꾼다(규칙의 updatedNow).
Map<Object, Object>? laterEntryUpdate(
  TemplateDraft next,
  YearMonth month, {
  required TemplateDraft? before,
  required int? dueDay,
  required Holidays holidays,
  required String uid,
  int startDay = ledgerCalendarStartDay,
}) {
  bool changed(Object? Function(TemplateDraft draft) of) =>
      before == null || of(before) != of(next);
  final nextRule = (next.dueDay, next.dayOff);
  final redates =
      dueDay != null &&
      next.dueDay == dueDay &&
      (before?.dueDay, before?.dayOff) != nextRule;
  final fields = <Object, Object>{
    if (changed((d) => d.title.trim())) 'title': next.title.trim(),
    if (changed((d) => d.memberId)) 'memberId': next.memberId,
    if (changed((d) => d.categoryId)) 'categoryId': ?next.categoryId,
    if (changed((d) => d.paymentMethodId))
      'paymentMethodId': ?next.paymentMethodId,
    if (redates)
      'dueOn': entryDateToFirestore(
        dueDateIn(
          month,
          dueDay,
          holidays: holidays,
          startDay: startDay,
          dayOff: next.dayOff,
        ),
      ),
    if (changed((d) => d.amount)) 'amount': next.amount ?? FieldValue.delete(),
  };
  if (fields.isEmpty) return null;
  return {
    ...fields,
    'updatedBy': uid,
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

// 반복 설정이 쓰는 칸(docs/firestore.md의 templates 표). 값이 null이면 비어 있는 칸이다.
Map<String, Object?> _templateFields(TemplateDraft draft) => {
  'title': draft.title.trim(),
  'amount': draft.amount,
  'categoryId': draft.categoryId,
  'paymentMethodId': draft.paymentMethodId,
  'memberId': draft.memberId,
  'dueDay': draft.dueDay,
  'dueDayOff': dueDayOffToFirestore(draft.dayOff),
};

/// 쉬는 날 처리를 반복 설정 문서의 `dueDayOff` 값으로 바꾼다. 기본값(그 전 영업일)은 쓰지 않아서 null이다.
/// `firestore.rules`의 validTemplate이 받는 값(`'after'`·`'none'`)과 같다.
String? dueDayOffToFirestore(DueDayOffShift dayOff) => switch (dayOff) {
  DueDayOffShift.before => null,
  DueDayOffShift.after => 'after',
  DueDayOffShift.none => 'none',
};

/// 반복 설정 문서의 `dueDayOff` 값을 쉬는 날 처리로 읽는다. 없거나 모르는 값은 기본값(그 전 영업일)이다.
DueDayOffShift dueDayOffFromFirestore(Object? value) => switch (value) {
  'after' => DueDayOffShift.after,
  'none' => DueDayOffShift.none,
  _ => DueDayOffShift.before,
};

/// 반복 설정 문서가 만드는 항목 종류. `kind`가 'income'이면 고정 수입, 없으면 고정 지출이다.
EntryKind templateKindFromFirestore(Map<String, dynamic> data) =>
    data['kind'] == 'income' ? EntryKind.fixedIncome : EntryKind.planned;

/// Firestore 반복 설정 문서를 [ExpenseTemplate]로 바꾼다.
///
/// 그달 항목을 만드는 데 쓰는 값(누가·예정일, 고정 지출은 분류·결제수단, 고정 수입은 금액)이 없거나 잘못됐거나,
/// 금액이 잘못됐으면 null. 고정 지출은 금액이 비어 있으면 금액 미정이다. 제목은 없어도 빈 제목으로 살린다.
ExpenseTemplate? templateFromFirestore(String id, Map<String, dynamic> data) {
  final kind = templateKindFromFirestore(data);
  final memberId = data['memberId'];
  final categoryId = switch (data['categoryId']) {
    final String id => id,
    _ => null,
  };
  final paymentMethodId = switch (data['paymentMethodId']) {
    final String id => id,
    _ => null,
  };
  final rawAmount = data['amount'];
  final amount = switch (rawAmount) {
    final int won when won >= 0 => won,
    _ => null,
  };
  final dueDay = switch (data['dueDay']) {
    final int day when day >= 1 && day <= lastDueDay => day,
    _ => null,
  };
  final income = kind == EntryKind.fixedIncome;
  if (memberId is! String ||
      dueDay == null ||
      (rawAmount != null && amount == null) ||
      (income
          ? amount == null
          : categoryId == null || paymentMethodId == null)) {
    return null;
  }
  return ExpenseTemplate(
    id: id,
    kind: kind,
    title: switch (data['title']) {
      final String title => title,
      _ => '',
    },
    amount: amount,
    categoryId: income ? null : categoryId,
    paymentMethodId: income ? null : paymentMethodId,
    memberId: memberId,
    dueDay: dueDay,
    dayOff: dueDayOffFromFirestore(data['dueDayOff']),
  );
}
