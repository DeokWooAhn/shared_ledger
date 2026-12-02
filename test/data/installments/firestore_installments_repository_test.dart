import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/installments/firestore_installments_repository.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

const october = YearMonth(2026, 10);

const draft = InstallmentDraft(
  title: '  냉장고 ',
  amount: 1200000,
  months: 6,
  startMonth: october,
  paymentMethodId: 'p-card',
  memberId: 'partner',
);

Map<String, dynamic> docOf([Map<String, dynamic> fields = const {}]) => {
  'title': '냉장고',
  'amount': 1200000,
  'months': 6,
  'startMonth': '2026-10',
  'paymentMethodId': 'p-card',
  'memberId': 'owner',
  ...fields,
};

void main() {
  final serverTime = FieldValue.serverTimestamp();

  group('할부 쓰기 데이터', () {
    test('새 문서는 보안 규칙(validInstallment·createdNow)이 받는 필드만 담는다', () {
      final data = newInstallmentData(draft, uid: 'me');

      expect(data.keys.toSet(), {
        'title',
        'amount',
        'months',
        'startMonth',
        'paymentMethodId',
        'memberId',
        'createdBy',
        'updatedBy',
        'createdAt',
        'updatedAt',
      });
      expect(data['title'], '냉장고');
      expect(data['amount'], 1200000);
      expect(data['months'], 6);
      expect(data['startMonth'], '2026-10');
      expect(data['paymentMethodId'], 'p-card');
      expect(data['memberId'], 'partner');
      expect(data['createdBy'], 'me');
      expect(data['updatedBy'], 'me');
      expect(data['createdAt'], serverTime);
      expect(data['updatedAt'], serverTime);
    });

    test('수수료와 무이자 회차 수는 0이면 넣지 않는다', () {
      final free = newInstallmentData(draft, uid: 'me');
      final charged = newInstallmentData(
        const InstallmentDraft(
          title: '냉장고',
          amount: 1200000,
          months: 6,
          startMonth: october,
          paymentMethodId: 'p-card',
          memberId: 'owner',
          fee: 30000,
          freeMonths: 2,
        ),
        uid: 'me',
      );

      expect(free.containsKey('fee'), isFalse);
      expect(free.containsKey('freeMonths'), isFalse);
      expect(charged['fee'], 30000);
      expect(charged['freeMonths'], 2);
    });
  });

  group('할부 읽기 변환', () {
    test('문서를 할부로 바꾼다', () {
      final installment = installmentFromFirestore(
        'i1',
        docOf({'fee': 30000, 'freeMonths': 2}),
      );

      expect(installment, isNotNull);
      expect(installment!.id, 'i1');
      expect(installment.title, '냉장고');
      expect(installment.amount, 1200000);
      expect(installment.months, 6);
      expect(installment.startMonth, october);
      expect(installment.paymentMethodId, 'p-card');
      expect(installment.memberId, 'owner');
      expect(installment.fee, 30000);
      expect(installment.freeMonths, 2);
    });

    test('수수료와 무이자 회차 수가 없으면 0(무이자)이다', () {
      final installment = installmentFromFirestore('i1', docOf());

      expect(installment!.fee, 0);
      expect(installment.freeMonths, 0);
    });

    test('계산에 쓰는 값이 없거나 잘못됐으면 건너뛴다', () {
      for (final broken in [
        docOf({'amount': null}),
        docOf({'amount': -1}),
        docOf({'amount': '1200000'}),
        docOf({'months': 1}),
        docOf({'months': 37}),
        docOf({'months': null}),
        docOf({'startMonth': '2026-13'}),
        docOf({'startMonth': 202610}),
        docOf({'paymentMethodId': ''}),
        docOf({'memberId': 7}),
      ]) {
        expect(
          installmentFromFirestore('i1', broken),
          isNull,
          reason: '$broken',
        );
      }
    });

    test('제목이 없거나 수수료가 잘못돼도 항목을 살린다', () {
      final noTitle = installmentFromFirestore('i1', docOf({'title': null}));
      final badFee = installmentFromFirestore(
        'i1',
        docOf({'fee': -1, 'freeMonths': 'two'}),
      );

      expect(noTitle!.title, '');
      expect(badFee!.fee, 0);
      expect(badFee.freeMonths, 0);
    });

    test('무이자 회차가 개월 수 이상이면 무이자로 본다', () {
      final installment = installmentFromFirestore(
        'i1',
        docOf({'fee': 30000, 'freeMonths': 6}),
      );

      // 규칙이 막지만 옛 문서나 다른 앱이 쓴 값에도 계산이 흔들리지 않게 한다.
      expect(installment!.freeMonths, 0);
      expect(installment.fee, 30000);
      expect(installment.roundAmounts.reduce((a, b) => a + b), 1230000);
    });

    test('할부를 저장할 값으로 되돌린다(되돌리기와 변경 기록)', () {
      final installment = installmentFromFirestore(
        'i1',
        docOf({'fee': 30000, 'freeMonths': 2}),
      )!;

      final draft = installmentDraftOf(installment);

      expect(draft.title, '냉장고');
      expect(draft.amount, 1200000);
      expect(draft.months, 6);
      expect(draft.startMonth, october);
      expect(draft.paymentMethodId, 'p-card');
      expect(draft.memberId, 'owner');
      expect(draft.fee, 30000);
      expect(draft.freeMonths, 2);
    });
  });
}
