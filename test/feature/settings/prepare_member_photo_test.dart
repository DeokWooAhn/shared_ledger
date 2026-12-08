import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/feature/settings/prepare_member_photo.dart';

/// [width]×[height] 단색 PNG. 테스트에서 고른 사진 대신 쓴다.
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

/// [png]의 IHDR 뒤에 글 조각(tEXt) 하나를 끼운다. 사진에 붙어 오는 메타데이터 대신 쓴다.
Uint8List withTextChunk(Uint8List png, String keyword, String text) {
  const ihdrEnd = 8 + 4 + 4 + 13 + 4;
  final type = ascii.encode('tEXt');
  final data = [...latin1.encode(keyword), 0, ...latin1.encode(text)];
  final crc = _crc32([...type, ...data]);
  final chunk = BytesBuilder()
    ..add(_uint32(data.length))
    ..add(type)
    ..add(data)
    ..add(_uint32(crc));
  return (BytesBuilder()
        ..add(png.sublist(0, ihdrEnd))
        ..add(chunk.toBytes())
        ..add(png.sublist(ihdrEnd)))
      .toBytes();
}

List<int> _uint32(int value) => [
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}

bool isPng(Uint8List bytes) =>
    bytes.length > 8 &&
    const [
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
    ].indexed.every((e) => bytes[e.$1] == e.$2);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('크기', () {
    test('긴 변을 320px로 줄이고 비율을 지킨다', () {
      expect(memberPhotoSize(800, 400), (width: 320, height: 160));
      expect(memberPhotoSize(300, 900), (width: 107, height: 320));
      expect(memberPhotoSize(4000, 4000), (width: 320, height: 320));
    });

    test('작은 사진은 키우지 않는다', () {
      expect(memberPhotoSize(100, 50), (width: 100, height: 50));
      expect(memberPhotoSize(320, 10), (width: 320, height: 10));
    });

    test('아주 가는 사진도 한 변이 0px이 되지 않는다', () {
      expect(memberPhotoSize(10000, 1), (width: 320, height: 1));
    });
  });

  group('다시 만들기', () {
    test('큰 사진은 긴 변 320px의 PNG로 다시 만든다', () async {
      final result = await prepareMemberPhoto(await pngOf(800, 400));

      final ready = result as PhotoReady;
      expect((ready.width, ready.height), (320, 160));
      expect(isPng(ready.png), isTrue);
      expect(ready.png.length, lessThanOrEqualTo(memberPhotoMaxBytes));
    });

    test('작은 사진은 그 크기 그대로 PNG로 다시 만든다', () async {
      final result = await prepareMemberPhoto(await pngOf(40, 60));

      final ready = result as PhotoReady;
      expect((ready.width, ready.height), (40, 60));
      expect(isPng(ready.png), isTrue);
    });

    test('원본에 붙어 온 글 조각(메타데이터)은 옮기지 않는다', () async {
      final picked = withTextChunk(
        await pngOf(40, 40),
        'Comment',
        'secret-note',
      );
      expect(latin1.decode(picked).contains('secret-note'), isTrue);

      final ready = await prepareMemberPhoto(picked) as PhotoReady;

      expect(latin1.decode(ready.png).contains('secret-note'), isFalse);
    });

    test('빈 파일은 empty, 8 MiB보다 큰 파일은 풀어 보지 않고 tooLarge다', () async {
      expect(
        await prepareMemberPhoto(Uint8List(0)),
        const PhotoRejected(PreparePhotoProblem.empty),
      );
      expect(
        await prepareMemberPhoto(Uint8List(pickedPhotoMaxBytes + 1)),
        const PhotoRejected(PreparePhotoProblem.tooLarge),
      );
    });

    test('사진이 아니거나 손상된 파일은 unreadable이다', () async {
      expect(
        await prepareMemberPhoto(
          Uint8List.fromList(utf8.encode('<html></html>')),
        ),
        const PhotoRejected(PreparePhotoProblem.unreadable),
      );
      final broken = await pngOf(40, 40);
      expect(
        await prepareMemberPhoto(Uint8List.sublistView(broken, 0, 40)),
        const PhotoRejected(PreparePhotoProblem.unreadable),
      );
    });
  });
}
