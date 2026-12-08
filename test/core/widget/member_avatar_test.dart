import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/member_photo_provider.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/core/theme/app_theme.dart';
import 'package:shared_ledger/core/widget/member_avatar.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const shared = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: {'you': MemberRole.editor},
);
final bytes = Uint8List.fromList([1, 2, 3]);

/// 로그인하고 가계부를 받은 컨테이너와 그 가짜들.
Future<
  ({
    ProviderContainer container,
    FakeLedgerRepository ledgers,
    FakeMemberPhotoRepository photos,
    FakeAuthRepository auth,
  })
>
ready() async {
  final ledgers = FakeLedgerRepository([shared]);
  final photos = FakeMemberPhotoRepository();
  final auth = FakeAuthRepository(signedIn: me);
  final container = createContainer(
    auth: auth,
    ledgers: ledgers,
    memberPhotos: photos,
  );
  await loadSignedInUser(container);
  container.listen(myLedgersProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  return (container: container, ledgers: ledgers, photos: photos, auth: auth);
}

Future<void> pumpAvatars(
  WidgetTester tester,
  ProviderContainer container,
  List<Member> members,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Column(
            children: [
              for (final (index, member) in members.indexed)
                MemberAvatar(
                  key: ValueKey('avatar-$index'),
                  member: member,
                  size: 40,
                ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Finder photoOf(int index) => find.descendant(
  of: find.byKey(ValueKey('avatar-$index')),
  matching: find.byKey(const Key('member-avatar-photo')),
);

void main() {
  testWidgets('사진이 없으면 이름 첫 글자를 그리고 받지 않는다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    await pumpAvatars(tester, fakes.container, const [
      Member(slot: MemberSlot.owner, name: '하늘'),
    ]);

    expect(find.text('하'), findsOneWidget);
    expect(photoOf(0), findsNothing);
    expect(fakes.photos.downloads, isEmpty);
  });

  testWidgets('사진이 있으면 원 안에 채워 그리고, 화면 읽기 도구에는 이름을 읽어 준다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final png = (await tester.runAsync(() => pngOf(8, 8)))!;
    final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', png);
    final handle = tester.ensureSemantics();
    await pumpAvatars(tester, fakes.container, [
      Member(slot: MemberSlot.owner, name: '하늘', photo: photo),
    ]);

    expect(photoOf(0), findsOneWidget);
    final image = tester.widget<Image>(photoOf(0));
    expect(image.fit, BoxFit.cover);
    expect((image.width, image.height), (40.0, 40.0));
    expect(find.byType(ClipOval), findsOneWidget);
    expect(find.text('하'), findsNothing);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('avatar-0'))).label,
      '하늘',
    );
    handle.dispose();
  });

  testWidgets('같은 사진을 그리는 아바타가 여럿이어도 한 번만 받는다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    final member = Member(slot: MemberSlot.owner, name: '하늘', photo: photo);
    await pumpAvatars(tester, fakes.container, [member, member, member]);

    expect(photoOf(0), findsOneWidget);
    expect(photoOf(2), findsOneWidget);
    expect(fakes.photos.downloads, [photo]);

    // 화면에서 사라졌다 다시 그려도 다시 받지 않는다(스크롤로 줄이 버려졌다 돌아올 때).
    await pumpAvatars(tester, fakes.container, const []);
    await pumpAvatars(tester, fakes.container, [member]);
    expect(fakes.photos.downloads, [photo]);
  });

  testWidgets('사진을 바꾸면 지난 사진은 내보내고, 자리마다 지금 사진 하나만 남긴다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    Member memberWith(MemberPhoto photo) =>
        Member(slot: MemberSlot.owner, name: '하늘', photo: photo);
    // 풀 수 있는 서로 다른 PNG. 풀지 못하면 첫 글자가 그려져 아래 단언이 실패한다.
    final beforePng = (await tester.runAsync(() => pngOf(8, 8)))!;
    final afterPng = (await tester.runAsync(() => pngOf(12, 12)))!;
    expect(beforePng, isNot(afterPng));
    final before = fakes.photos.putPhoto(
      'l1',
      MemberSlot.owner,
      'me',
      beforePng,
    );
    final beforeKey = (slot: MemberSlot.owner, photo: before);
    await pumpAvatars(tester, fakes.container, [memberWith(before)]);
    await decodeImages(tester);
    expect(fakes.photos.downloads, [before]);
    expect(drawnImageOf(tester, 0), isNotNull);
    expect(find.text('하'), findsNothing);
    final beforeImage = tester.widget<Image>(photoOf(0)).image;
    expect(
      (await imageCacheStatusOf(tester, beforeImage)).keepAlive,
      isTrue,
      reason: '그린 사진은 Flutter의 ImageCache에 들어간다',
    );

    // 보는 아바타가 없어도 지금 사진은 남긴다(스크롤로 줄이 버려졌다 돌아올 때 다시 받지 않는다).
    await pumpAvatars(tester, fakes.container, const []);
    expect(fakes.container.exists(memberPhotoProvider(beforeKey)), isTrue);

    final after = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', afterPng);
    final afterKey = (slot: MemberSlot.owner, photo: after);
    await tester.runAsync(pumpEventQueue);
    await pumpAvatars(tester, fakes.container, [
      memberWith(after),
      memberWith(after),
    ]);
    await decodeImages(tester);

    expect(fakes.container.exists(memberPhotoProvider(beforeKey)), isFalse);
    expect(fakes.container.exists(memberPhotoProvider(afterKey)), isTrue);
    // 새 사진을 실제로 풀어 그렸다.
    expect(drawnImageOf(tester, 0), isNotNull);
    expect(drawnImageOf(tester, 1), isNotNull);
    expect(find.text('하'), findsNothing);
    final afterImage = tester.widget<Image>(photoOf(0)).image;
    expect(afterImage, isNot(beforeImage));
    // 공급자는 지난 바이트를 내보냈지만, 풀어 둔 지난 사진은 ImageCache에 남는다.
    // ImageCache는 Flutter가 스스로 한도(개수·크기)를 두고 밀어내므로 앱이 비우지 않는다.
    final beforeStatus = await imageCacheStatusOf(tester, beforeImage);
    expect(beforeStatus.keepAlive, isTrue);
    expect(beforeStatus.live, isFalse);
    // 지금 사진은 여러 아바타가 한 번 받은 것을 같이 쓴다.
    expect(fakes.photos.downloads, [before, after]);

    // 지금 사진은 보는 아바타가 없어져도 남는다.
    await pumpAvatars(tester, fakes.container, const []);
    expect(fakes.container.exists(memberPhotoProvider(afterKey)), isTrue);
    await pumpAvatars(tester, fakes.container, [memberWith(after)]);
    expect(fakes.photos.downloads, [before, after]);
  });

  testWidgets('보는 동안에 사진이 바뀌면 지난 사진은 아바타가 새 사진으로 바뀐 뒤 내보낸다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    Member memberWith(MemberPhoto photo) =>
        Member(slot: MemberSlot.owner, name: '하늘', photo: photo);
    final before = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    final beforeKey = (slot: MemberSlot.owner, photo: before);
    await pumpAvatars(tester, fakes.container, [memberWith(before)]);

    // 이름표가 바뀌었지만 아직 지난 사진을 그리는 아바타가 있으면 그동안은 남는다.
    final after = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(fakes.container.exists(memberPhotoProvider(beforeKey)), isTrue);

    await pumpAvatars(tester, fakes.container, [memberWith(after)]);
    expect(fakes.container.exists(memberPhotoProvider(beforeKey)), isFalse);
  });

  testWidgets('파일이 없으면 첫 글자를 그린다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final gone = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    fakes.photos.dropFile(MemberSlot.owner, gone);
    await pumpAvatars(tester, fakes.container, [
      Member(slot: MemberSlot.owner, name: '하늘', photo: gone),
    ]);

    expect(fakes.photos.downloads, [gone]);
    expect(photoOf(0), findsNothing);
    expect(find.text('하'), findsOneWidget);
  });

  testWidgets('연결 문제로 받지 못하면 첫 글자를 그린다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final failing = fakes.photos.putPhoto(
      'l1',
      MemberSlot.partner,
      'you',
      bytes,
    );
    fakes.photos.failNextDownload = true;
    await pumpAvatars(tester, fakes.container, [
      Member(slot: MemberSlot.partner, name: '바다', photo: failing),
    ]);

    expect(fakes.photos.downloads, [failing]);
    expect(photoOf(0), findsNothing);
    expect(find.text('바'), findsOneWidget);
  });

  testWidgets('받은 파일이 사진이 아니면 첫 글자를 그린다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final broken = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    await pumpAvatars(tester, fakes.container, [
      Member(slot: MemberSlot.owner, name: '하늘', photo: broken),
    ]);
    // 받은 바이트로 사진을 그리기 시작했다. 이미지 코덱은 실제 시간으로 돌므로 풀기가 실패할 때까지 그린다.
    expect(photoOf(0), findsOneWidget);
    await pumpUntil(
      tester,
      () => find.text('하').evaluate().isNotEmpty,
      reason: '풀지 못한 사진이 첫 글자로 바뀌지 않았다',
    );

    expect(find.text('하'), findsOneWidget);
  });

  testWidgets('사진을 올린 사람이 그 자리에서 나갔으면 그리지 않는다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final photo = fakes.photos.putPhoto('l1', MemberSlot.partner, 'you', bytes);
    final member = Member(slot: MemberSlot.partner, name: '바다', photo: photo);
    await pumpAvatars(tester, fakes.container, [member]);
    expect(photoOf(0), findsOneWidget);

    fakes.ledgers.replaceAll([
      const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
    ]);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();

    expect(photoOf(0), findsNothing);
    expect(find.text('바'), findsOneWidget);
  });

  testWidgets('다른 가계부로 옮기거나 로그아웃하면 이전 가계부의 사진을 그리지 않는다', (tester) async {
    final fakes = (await tester.runAsync(ready))!;
    final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', bytes);
    final member = Member(slot: MemberSlot.owner, name: '하늘', photo: photo);
    await pumpAvatars(tester, fakes.container, [member]);
    expect(photoOf(0), findsOneWidget);

    fakes.ledgers.replaceAll([
      const Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me'),
    ]);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(photoOf(0), findsNothing);

    fakes.ledgers.replaceAll([shared]);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    await tester.pump();
    expect(photoOf(0), findsOneWidget);

    await tester.runAsync(fakes.auth.signOut);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(photoOf(0), findsNothing);
  });
}

/// 이미지 코덱은 실제 시간으로 돈다. 화면의 사진이 모두 첫 프레임을 받을 때까지 그린다.
Future<void> decodeImages(WidgetTester tester) => pumpUntil(tester, () {
  final images = tester.widgetList<RawImage>(find.byType(RawImage));
  return images.isNotEmpty && images.every((image) => image.image != null);
}, reason: '사진의 첫 프레임이 오지 않았다');

/// [done]이 참이 될 때까지 실제 시간을 조금씩 흘리고 다시 그린다. 고정 시간을 기다리지 않아 빠르면 바로 끝나고,
/// 느린 CI에서도 넉넉한 상한([maxTries]번, 약 10초)까지 기다린다. 상한을 넘으면 실패한다.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  required String reason,
  int maxTries = 1000,
}) async {
  for (var i = 0; i < maxTries; i++) {
    if (done()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  if (!done()) fail(reason);
}

/// [index]번째 아바타가 실제로 풀어 그린 이미지. 아직 풀지 못했거나 사진이 없으면 null.
ui.Image? drawnImageOf(WidgetTester tester, int index) => tester
    .widget<RawImage>(
      find.descendant(of: photoOf(index), matching: find.byType(RawImage)),
    )
    .image;

/// Flutter의 ImageCache가 [image]를 어떻게 들고 있는지.
Future<ImageCacheStatus> imageCacheStatusOf(
  WidgetTester tester,
  ImageProvider<Object> image,
) async {
  final key = (await tester.runAsync(
    () => image.obtainKey(ImageConfiguration.empty),
  ))!;
  return PaintingBinding.instance.imageCache.statusForKey(key);
}

/// [width]×[height] 단색 PNG. 실제 시간에서 불러야 한다(runAsync).
Future<Uint8List> pngOf(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
