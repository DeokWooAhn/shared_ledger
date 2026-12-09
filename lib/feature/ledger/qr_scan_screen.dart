import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/widget/back_circle_button.dart';
import '../../core/widget/keep_all.dart';
import '../../domain/model/invite.dart';

/// 카메라를 열지 못했을 때 보여 줄 문구.
String scanErrorMessage(MobileScannerErrorCode code) => switch (code) {
  MobileScannerErrorCode.permissionDenied =>
    '카메라를 쓸 수 없어요.\n설정에서 카메라 권한을 켜 주세요.',
  MobileScannerErrorCode.unsupported =>
    '이 기기에서는 QR을 읽을 수 없어요.\n초대 코드를 손으로 적어 주세요.',
  MobileScannerErrorCode.controllerNotAttached ||
  MobileScannerErrorCode.controllerAlreadyInitialized ||
  MobileScannerErrorCode.controllerDisposed ||
  MobileScannerErrorCode.controllerUninitialized ||
  MobileScannerErrorCode.controllerInitializing ||
  MobileScannerErrorCode.genericError => '카메라를 열지 못했어요.\n잠시 후 다시 시도해 주세요.',
};

/// 감지한 QR을 어떻게 할지.
enum ScanOutcome {
  /// 초대 코드를 읽었다. 돌려주고 닫는다.
  invite,

  /// 초대 코드가 아닌 QR이다. 계속 비추게 두고 안내만 바꾼다.
  other,

  /// 화면이 닫히는 중이다. 아무것도 하지 않는다.
  closing,
}

/// 카메라가 읽은 것을 보고 무엇을 할지 정한다. 코드는 [ScanOutcome.invite]일 때만 있다.
///
/// 뒤로 간 직후에도 화면이 닫히는 동안 감지가 들어온다. 그때 코드를 돌려주면 부른 쪽이 `pop`을 불러
/// 이미 닫히는 이 화면 대신 아래 입장 화면이 닫힌다. 그래서 닫히는 중이면 [ScanOutcome.closing]이다.
(ScanOutcome, String?) readScannedQr(
  BuildContext context,
  BarcodeCapture capture,
) {
  if (ModalRoute.of(context)?.isCurrent != true) {
    return (ScanOutcome.closing, null);
  }
  for (final barcode in capture.barcodes) {
    final raw = barcode.rawValue;
    final code = raw == null ? null : inviteCodeFromScan(raw);
    if (code != null) return (ScanOutcome.invite, code);
  }
  return (ScanOutcome.other, null);
}

/// 카메라를 꺼야 하는지.
///
/// 앱이 물러난 사이에 카메라 켜기가 끝나면 켜진 채로 남는다. 물러날 때 부른 끄기는 아직 안 켜진 카메라를
/// 보고 아무것도 하지 않기 때문이다(mobile_scanner 7.5.0의 `_stop`). 그래서 켜지는 순간을 따로 본다.
bool shouldStopCamera({
  required AppLifecycleState lifecycle,
  required bool isRunning,
}) => isRunning && lifecycle != AppLifecycleState.resumed;

/// 초대 코드 QR을 카메라로 읽는 화면. 읽으면 그 코드를 돌려주고 닫힌다.
///
/// 들어가기는 부른 쪽(초대 코드로 입장 화면)이 한다. 이 화면은 저장소를 부르지 않아 Notifier가 없다.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen>
    with WidgetsBindingObserver {
  final _scanner = MobileScannerController(
    // 초대 코드는 QR 하나뿐이다. 다른 바코드까지 보면 느려지고 엉뚱한 것을 읽는다.
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  // 읽은 뒤 두 번 돌려주지 않게 막는다. 화면에만 필요한 상태라 위젯이 갖는다.
  bool _handled = false;

  // 초대 코드가 아닌 QR을 읽었는지. 계속 비추게 두고 안내만 바꾼다.
  bool _notInvite = false;

  // 생명주기를 직접 맡으므로 지금 상태를 들고 있는다. 화면이 열릴 때는 앱이 떠 있다.
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scanner.addListener(_stopIfAway);
  }

  // 카메라가 켜지는 순간을 본다. 그때 앱이 떠 있지 않으면 바로 끈다.
  void _stopIfAway() {
    if (shouldStopCamera(
      lifecycle: _lifecycle,
      isRunning: _scanner.value.isRunning,
    )) {
      unawaited(_guarded(_scanner.stop));
    }
  }

  @override
  void dispose() {
    _scanner.removeListener(_stopIfAway);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_scanner.dispose());
    super.dispose();
  }

  /// 앱이 물러나면 카메라를 끄고 돌아오면 다시 켠다.
  ///
  /// controller를 직접 만들어 넘기면 플러그인은 생명주기를 보지 않는다
  /// (`MobileScanner`는 `widget.controller == null`일 때만 관찰자를 등록한다, 7.5.0).
  /// 그래서 이 화면이 직접 맡는다. 권한을 켜고 돌아온 경우도 여기서 다시 시작된다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_retry());
      case AppLifecycleState.inactive:
        unawaited(_guarded(_scanner.stop));
      case AppLifecycleState.detached ||
          AppLifecycleState.hidden ||
          AppLifecycleState.paused:
        return;
    }
  }

  // 권한을 켜고 돌아왔을 때 화면을 닫았다 다시 열지 않아도 되게 한다.
  // 플러그인은 권한이 없던 동안에는 앱이 돌아와도 카메라를 다시 켜지 않는다(mobile_scanner 7.5.0).
  Future<void> _retry() => _guarded(_scanner.start);

  // 카메라를 켜고 끄는 것은 상태에 따라 실패한다(이미 시작 중, 아직 안 켜짐).
  // 실패해도 화면은 지금 상태 그대로 두면 된다. 금액·메모 같은 사용자 입력은 남기지 않는다.
  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } on MobileScannerException catch (e) {
      debugPrint('QR 스캔 조작 실패: ${e.errorCode}');
    }
  }

  void _detected(BarcodeCapture capture) {
    if (_handled || !mounted) return;
    final (outcome, code) = readScannedQr(context, capture);
    switch (outcome) {
      case ScanOutcome.closing:
        return;
      case ScanOutcome.invite:
        _handled = true;
        Navigator.of(context).pop(code);
      case ScanOutcome.other:
        if (!_notInvite) setState(() => _notInvite = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLowest,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            key: const Key('qr-scanner'),
            controller: _scanner,
            onDetect: _detected,
            errorBuilder: (context, error) => _ScanMessage(
              text: scanErrorMessage(error.errorCode),
              // 기기가 못 읽는 것은 다시 해도 같다. 권한을 켜고 돌아온 경우에만 다시 시작한다.
              onRetry: error.errorCode == MobileScannerErrorCode.unsupported
                  ? null
                  : () => unawaited(_retry()),
            ),
            placeholderBuilder: (_) =>
                const Center(child: CircularProgressIndicator()),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BackCircleButton(tooltip: '스캔 그만두기'),
                  const Spacer(),
                  _ScanHint(
                    text: _notInvite
                        ? '이 QR은 초대 코드가 아니에요.'
                        : '상대 화면의 초대 코드 QR을 비춰 주세요.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 카메라 위에 겹쳐 두는 안내. 카메라 그림 위에서도 읽히게 바탕을 깐다.
class _ScanHint extends StatelessWidget {
  const _ScanHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text(
          keepAll(text),
          key: const Key('scan-hint'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      ),
    );
  }
}

/// 카메라를 아예 열지 못했을 때 그 자리에 두는 안내.
class _ScanMessage extends StatelessWidget {
  const _ScanMessage({required this.text, this.onRetry});

  final String text;

  /// 다시 시작하기. 다시 해도 소용없는 이유(기기 미지원)면 null이라 단추를 두지 않는다.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            keepAll(text),
            key: const Key('scan-error'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              key: const Key('scan-retry'),
              onPressed: onRetry,
              child: const Text('다시 시도'),
            ),
          ],
        ],
      ),
    ),
  );
}
