import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'usecases.dart';

/// 마지막으로 입력한 일상 지출의 결제수단. 쓰기 권한이 없는 계정에는 제안하지 않는다.
final lastPaymentMethodProvider =
    AsyncNotifierProvider<LastPaymentMethodNotifier, String?>(
      LastPaymentMethodNotifier.new,
    );

class LastPaymentMethodNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final uid = ref.watch(authUserProvider.select((value) => value.value?.uid));
    final ledgerId = ref.watch(
      currentLedgerProvider.select((value) => value?.id),
    );
    final canWrite = ref.watch(myRoleProvider)?.canWrite ?? false;
    if (uid == null || ledgerId == null || !canWrite) return null;
    try {
      return await ref
          .watch(entryUseCasesProvider)
          .loadLastPaymentMethod(uid: uid, ledgerId: ledgerId);
    } on Exception {
      // 기기 저장소 오류로 지출 입력을 막지 않는다.
      return null;
    }
  }

  /// 기기에 기억하지 못해도 이미 성공한 항목 저장은 그대로 둔다.
  Future<void> remember(String methodId) async {
    if (!ref.mounted) return;
    final uid = ref.read(authUserProvider).value?.uid;
    final ledgerId = ref.read(currentLedgerProvider)?.id;
    if (uid == null ||
        ledgerId == null ||
        !(ref.read(myRoleProvider)?.canWrite ?? false)) {
      return;
    }
    try {
      await ref
          .read(entryUseCasesProvider)
          .saveLastPaymentMethod(
            uid: uid,
            ledgerId: ledgerId,
            methodId: methodId,
          );
      if (!ref.mounted ||
          ref.read(authUserProvider).value?.uid != uid ||
          ref.read(currentLedgerProvider)?.id != ledgerId) {
        return;
      }
      ref.invalidateSelf();
    } on Exception {
      // 다음 입력에서는 마지막으로 저장에 성공한 기본값을 사용한다.
      return;
    }
  }
}
