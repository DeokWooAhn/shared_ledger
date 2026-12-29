import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/notifications/firestore_notifications_repository.dart';
import 'package:shared_ledger/domain/model/app_notification.dart';

void main() {
  group('알림 문서 읽기', () {
    final at = DateTime(2026, 10, 15, 9);

    // 서버 함수가 쓰는 모양(functions/src/push.ts의 notificationData).
    Map<String, dynamic> data(Object? type, [Map<String, dynamic>? extra]) => {
      'type': type,
      'ledgerId': 'ledger-1',
      'at': Timestamp.fromDate(at),
      'expireAt': Timestamp.fromDate(at.add(const Duration(days: 90))),
      ...?extra,
    };

    test('건수가 없는 종류는 건수 없이 읽는다', () {
      for (final (code, type) in [
        ('memberJoined', NotificationType.memberJoined),
        ('memberLeft', NotificationType.memberLeft),
        ('becameOwner', NotificationType.becameOwner),
      ]) {
        expect(
          notificationFromFirestore('n1', data(code)),
          AppNotification(id: 'n1', type: type, ledgerId: 'ledger-1', at: at),
        );
      }
    });

    test('건수가 필요한 종류는 건수까지 읽는다', () {
      for (final (code, type) in [
        ('plannedDue', NotificationType.plannedDue),
        ('partnerEntries', NotificationType.partnerEntries),
      ]) {
        expect(
          notificationFromFirestore('n1', data(code, {'count': 3})),
          AppNotification(
            id: 'n1',
            type: type,
            ledgerId: 'ledger-1',
            at: at,
            count: 3,
          ),
        );
      }
    });

    test('보낼 때의 상대 닉네임을 읽고, 없거나 잘못됐으면 이름만 비운다', () {
      String? nameOf(Map<String, dynamic>? extra) => notificationFromFirestore(
        'n1',
        data('memberLeft', extra),
      )!.memberName;

      expect(nameOf({'memberName': '하늘'}), '하늘');
      expect(nameOf(null), isNull);
      expect(nameOf({'memberName': ' '}), isNull);
      expect(nameOf({'memberName': 3}), isNull);
    });

    test('모르는 종류와, 건수가 필요한데 없거나 잘못된 문서는 건너뛴다', () {
      expect(notificationFromFirestore('n1', data('budgetOver')), isNull);
      expect(notificationFromFirestore('n1', data(null)), isNull);
      expect(notificationFromFirestore('n1', data('plannedDue')), isNull);
      for (final count in ['3', 0, -1, 1.5]) {
        expect(
          notificationFromFirestore(
            'n1',
            data('partnerEntries', {'count': count}),
          ),
          isNull,
        );
      }
    });

    test('가계부나 시간이 없으면 건너뛴다', () {
      expect(
        notificationFromFirestore('n1', data('memberLeft')..remove('ledgerId')),
        isNull,
      );
      expect(
        notificationFromFirestore('n1', data('memberLeft')..remove('at')),
        isNull,
      );
    });
  });

  group('나눠 지우기', () {
    /// [count]개를 50개씩 지우고, 지운 묶음의 크기를 돌려준다.
    Future<({List<int> pages, int left, int reads})> deleteAll(
      int count,
    ) async {
      final left = [for (var i = 0; i < count; i++) i];
      final pages = <int>[];
      var reads = 0;
      await deleteInPages<int>(
        pageSize: notificationPageSize,
        readPage: () async {
          reads++;
          return left.take(notificationPageSize).toList();
        },
        deletePage: (page) async {
          pages.add(page.length);
          left.removeWhere(page.contains);
        },
      );
      return (pages: pages, left: left.length, reads: reads);
    }

    test('500건이 넘어도 규칙이 읽게 하는 50건씩 모두 지운다', () async {
      final result = await deleteAll(520);

      expect(result.left, 0);
      expect(result.pages, [...List.filled(10, 50), 20]);
    });

    test('묶음이 꽉 찼으면 남은 것이 없는지 한 번 더 읽는다', () async {
      final result = await deleteAll(100);

      expect(result.pages, [50, 50]);
      expect((result.left, result.reads), (0, 3));
    });

    test('내역이 없으면 지우지 않는다', () async {
      final result = await deleteAll(0);

      expect(result.pages, isEmpty);
      expect(result.reads, 1);
    });

    test('도중에 읽거나 지우지 못하면 되풀이하지 않고 그대로 던진다', () async {
      final failure = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      var reads = 0;

      await expectLater(
        deleteInPages<int>(
          pageSize: 1,
          readPage: () async {
            reads++;
            return [1];
          },
          deletePage: (_) async => throw failure,
        ),
        throwsA(failure),
      );
      expect(reads, 1);
    });
  });
}
