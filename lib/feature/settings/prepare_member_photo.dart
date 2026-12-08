import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../domain/model/member.dart';

/// 고른 사진 파일의 최대 크기. 넘으면 풀어 보기 전에 다른 사진을 고르게 한다(메모리를 지킨다).
const pickedPhotoMaxBytes = 8 * 1024 * 1024;

/// 올릴 사진의 긴 변(px). 이보다 작은 사진은 키우지 않는다.
const memberPhotoMaxSide = 320;

/// 고른 사진을 올릴 수 없는 이유.
enum PreparePhotoProblem {
  /// 빈 파일.
  empty,

  /// 고른 파일이 [pickedPhotoMaxBytes]보다 크거나, 다시 만든 PNG가 [memberPhotoMaxBytes]보다 크다.
  tooLarge,

  /// 손상됐거나 이 기기에서 열 수 없는 사진.
  unreadable,
}

/// [prepareMemberPhoto]의 결과.
@immutable
sealed class PreparedPhoto {
  const PreparedPhoto();
}

/// 올릴 준비가 된 PNG와 그 크기.
final class PhotoReady extends PreparedPhoto {
  const PhotoReady(this.png, {required this.width, required this.height});

  final Uint8List png;
  final int width;
  final int height;
}

/// 올릴 수 없는 사진.
final class PhotoRejected extends PreparedPhoto {
  const PhotoRejected(this.problem);

  final PreparePhotoProblem problem;

  @override
  bool operator ==(Object other) =>
      other is PhotoRejected && other.problem == problem;

  @override
  int get hashCode => problem.hashCode;
}

/// 원본 [width]×[height]를 긴 변 [memberPhotoMaxSide] 안으로 비율을 지켜 줄인 크기. 작으면 그대로다.
({int width, int height}) memberPhotoSize(int width, int height) {
  final longest = width > height ? width : height;
  if (longest <= memberPhotoMaxSide) return (width: width, height: height);
  final scale = memberPhotoMaxSide / longest;
  int fit(int side) {
    final scaled = (side * scale).round();
    return scaled < 1 ? 1 : scaled;
  }

  return (width: fit(width), height: fit(height));
}

/// 사진 보관함에서 고른 [picked]를 올릴 PNG로 다시 만든다.
///
/// Flutter 이미지 코덱으로 풀어 첫 프레임을 [memberPhotoSize]로 줄이고 PNG로 다시 만든다. 원본의 위치·촬영 정보 같은
/// 메타데이터는 옮기지 않는다. 고른 형식을 그대로 PNG라고 적어 올리지 않으려고 늘 다시 만든다.
/// 빈 파일, 너무 큰 파일, 열 수 없는 사진은 [PhotoRejected]다.
Future<PreparedPhoto> prepareMemberPhoto(Uint8List picked) async {
  if (picked.isEmpty) return const PhotoRejected(PreparePhotoProblem.empty);
  if (picked.length > pickedPhotoMaxBytes) {
    return const PhotoRejected(PreparePhotoProblem.tooLarge);
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(picked);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = memberPhotoSize(descriptor.width, descriptor.height);
    codec = await descriptor.instantiateCodec(
      targetWidth: size.width,
      targetHeight: size.height,
    );
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) {
      return const PhotoRejected(PreparePhotoProblem.unreadable);
    }
    final png = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (png.length > memberPhotoMaxBytes) {
      return const PhotoRejected(PreparePhotoProblem.tooLarge);
    }
    return PhotoReady(png, width: image.width, height: image.height);
  } on Exception {
    // 코덱이 풀지 못한 사진. 사진 내용과 파일 이름은 남기지 않는다.
    debugPrint('고른 사진을 열지 못했다');
    return const PhotoRejected(PreparePhotoProblem.unreadable);
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
