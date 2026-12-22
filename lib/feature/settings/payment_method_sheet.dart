import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/model/payment_method.dart';
import '../../core/widget/form_parts.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import 'payment_method_form_notifier.dart';
import 'setting_sheet.dart';

/// 화면에 보이는 결제수단 종류 이름.
String paymentKindLabel(PaymentKind kind) => switch (kind) {
  PaymentKind.account => '현금·계좌이체',
  PaymentKind.autoTransfer => '자동이체',
  PaymentKind.card => '신용카드',
};

/// 결제수단 종류 아이콘.
IconData paymentKindIcon(PaymentKind kind) => switch (kind) {
  PaymentKind.account => Icons.account_balance_outlined,
  PaymentKind.autoTransfer => Icons.autorenew,
  PaymentKind.card => Icons.credit_card,
};

/// 지우려 했지만 지우지 않은 이유를 시트에 보여 줄 문구.
String paymentMethodDeleteProblemMessage(PaymentMethodDeleteProblem problem) =>
    switch (problem) {
      PaymentMethodDeleteProblem.inUse =>
        '쓴 곳이 있어 지울 수 없어요.\n항목·고정 지출·할부를 보고, 휴지통에 든 항목도 세요.',
      PaymentMethodDeleteProblem.monthsUnknown =>
        '아직 확인할 수 없어요.\n잠시 뒤 다시 해 주세요.',
    };

/// 결제수단(카드 포함) 추가·고치기 시트. 새로 더할 때는 이름과 종류를, 고칠 때는 이름만 받고
/// 지운다(어디에도 쓰지 않았을 때만). 결제수단을 새로 숨기지는 않는다(2026-12-16). 예전에 숨긴 것만 다시 보이게 한다.
/// 저장하거나 다시 보이게 하거나 지우면 [SettingFormOutcome]을 돌려주며 닫힌다.
class PaymentMethodSheet extends ConsumerStatefulWidget {
  const PaymentMethodSheet({required this.args, super.key});

  final PaymentMethodFormArgs args;

  @override
  ConsumerState<PaymentMethodSheet> createState() => _PaymentMethodSheetState();
}

class _PaymentMethodSheetState extends ConsumerState<PaymentMethodSheet> {
  // 입력란 글자는 화면에만 필요한 상태라 위젯이 갖고, 저장할 때 Notifier에 넘긴다.
  late final TextEditingController _name = TextEditingController(
    text: widget.args.method?.name ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => ref
      .read(paymentMethodFormNotifierProvider(widget.args).notifier)
      .save(_name.text);

  // 되돌릴 수 없어서 먼저 묻고, 지운다고 하면 지운다.
  Future<void> _confirmDelete(PaymentMethod method) async {
    final notifier = ref.read(
      paymentMethodFormNotifierProvider(widget.args).notifier,
    );
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => _DeleteDialog(name: method.name),
    );
    if (delete != true || !mounted) return;
    await notifier.delete();
  }

  @override
  Widget build(BuildContext context) {
    final method = widget.args.method;
    final provider = paymentMethodFormNotifierProvider(widget.args);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    ref.listen(provider.select((s) => s.outcome), (_, outcome) {
      if (outcome != null) Navigator.of(context).pop(outcome);
    });
    final theme = Theme.of(context);
    final problem = state.problem;
    final failure = state.failure;
    final deleteProblem = state.deleteProblem;
    final enabled = !state.busy;
    return SettingSheet(
      title: method == null ? '결제수단 추가' : '결제수단 고치기',
      children: [
        LabeledField(
          label: '이름',
          child: TextField(
            key: const Key('method-name'),
            controller: _name,
            autofocus: method == null,
            enabled: enabled,
            maxLength: paymentMethodNameMaxLength,
            decoration: InputDecoration(
              counterText: '',
              hintText: '예: 하늘 신용카드',
              errorText: problem == null
                  ? null
                  : keepAll(
                      nameProblemMessage(
                        problem,
                        maxLength: paymentMethodNameMaxLength,
                      ),
                    ),
            ),
            textInputAction: TextInputAction.done,
            onChanged: (_) => notifier.nameEdited(),
            onSubmitted: (_) => _save(),
          ),
        ),
        if (method == null)
          ChoiceGroup(
            label: '종류',
            errorText: state.kindMissing ? keepAll('종류를 골라 주세요.') : null,
            note: state.kind == PaymentKind.card
                ? '신용카드 사용액은 다음 달 출금 예정액에 포함돼요.\n통장에서 빠져나간 금액만 내역의 신용카드 대금에 적어 주세요.'
                : null,
            noteKey: const Key('method-card-note'),
            children: [
              for (final kind in newPaymentKinds)
                ChoicePill(
                  key: Key('method-kind-${kind.name}'),
                  label: paymentKindLabel(kind),
                  selected: state.kind == kind,
                  onSelected: enabled ? () => notifier.selectKind(kind) : null,
                ),
            ],
          )
        else
          _KindReadOnly(kind: method.kind),
        if (method == null)
          Text(
            keepAll('종류는 만든 뒤에 바꿀 수 없어요.\n신용카드인지에 따라 지난 달 계산이 달라져서예요.'),
            style: theme.textTheme.labelSmall,
          ),
        if (failure != null) SheetFailureText(failure),
        FilledButton(
          key: const Key('method-save'),
          onPressed: enabled ? _save : null,
          child: const Text('저장'),
        ),
        // 예전에 숨긴 결제수단만 다시 보이게 하는 단추를 둔다. 새로 숨기는 단추는 없다.
        if (method != null && method.hidden)
          HideButton(
            hidden: true,
            onPressed: enabled ? () => notifier.setHidden(false) : null,
          ),
        if (method != null)
          _DeleteButton(
            problem: deleteProblem,
            onPressed: enabled ? () => _confirmDelete(method) : null,
          ),
      ],
    );
  }
}

/// 지우기 단추와 그 설명. 지우지 않았으면 그 이유를 설명 대신 보여 준다.
class _DeleteButton extends StatelessWidget {
  const _DeleteButton({required this.problem, required this.onPressed});

  final PaymentMethodDeleteProblem? problem;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final problem = this.problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        TextButton.icon(
          key: const Key('method-delete'),
          style: TextButton.styleFrom(
            minimumSize: const Size(64, 48),
            foregroundColor: theme.colorScheme.error,
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.delete_outline, size: 20),
          label: const Text('지우기'),
        ),
        if (problem == null)
          Text(
            keepAll('어디에도 쓰지 않은 결제수단만 지울 수 있어요.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall,
          )
        else
          Semantics(
            liveRegion: true,
            child: Text(
              keepAll(paymentMethodDeleteProblemMessage(problem)),
              key: const Key('method-delete-problem'),
              textAlign: TextAlign.center,
              // 고장이 아니라 정해진 대로 막은 것이라 오류 색이 아닌 설명 색으로 쓴다.
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.appColors.textMuted,
              ),
            ),
          ),
      ],
    );
  }
}

/// 결제수단을 지울지 묻는 대화상자. 지운다고 하면 true를 돌려준다.
class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('결제수단을 지울까요?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            name,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(keepAll('지우면 되돌릴 수 없어요.'), style: theme.textTheme.bodyMedium),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('method-delete-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        TextButton(
          key: const Key('method-delete-confirm'),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('지우기'),
        ),
      ],
    );
  }
}

/// 고칠 때 보여 주는 종류. 바꿀 수 없다고 함께 알린다.
class _KindReadOnly extends StatelessWidget {
  const _KindReadOnly({required this.kind});

  final PaymentKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        spacing: 10,
        children: [
          Icon(paymentKindIcon(kind), size: 20),
          Text(paymentKindLabel(kind), style: theme.textTheme.bodyLarge),
          Expanded(
            child: Text(
              keepAll('종류는 바꿀 수 없어요.'),
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
