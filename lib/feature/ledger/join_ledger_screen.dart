import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widget/form_parts.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import 'ledger_start_notifier.dart';
import 'ledger_start_screen.dart';

/// 초대 코드로 입장 화면(design/app/02b). 상대가 만든 가계부의 초대 코드를 넣어 들어간다.
///
/// 들어오면 초대에 정해진 역할을 받고, 가계부 목록이 바뀌어 화면 이동 규칙(router.dart)이 홈으로 옮긴다.
class JoinLedgerScreen extends ConsumerStatefulWidget {
  const JoinLedgerScreen({required this.openScan, this.initialCode, super.key});

  /// QR 스캔 화면을 열고 읽은 초대 코드를 돌려준다. 그만두면 null이다. router.dart가 넘겨준다.
  final Future<String?> Function(BuildContext context) openScan;

  /// 초대 링크로 들어왔을 때 미리 채울 초대 코드. 있으면 누르지 않아도 바로 들어간다.
  final String? initialCode;

  @override
  ConsumerState<JoinLedgerScreen> createState() => _JoinLedgerScreenState();
}

class _JoinLedgerScreenState extends ConsumerState<JoinLedgerScreen> {
  // 입력란 내용은 화면에만 필요한 상태라 위젯이 갖는다.
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _joinInitialCode();
  }

  @override
  void didUpdateWidget(JoinLedgerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 이 화면에 머무는 동안 다른 초대 링크로 들어올 수 있다(앞 코드로 못 들어갔을 때).
    // 같은 경로라 State가 그대로 쓰여서 initState가 다시 불리지 않는다.
    if (widget.initialCode != oldWidget.initialCode) _joinInitialCode();
  }

  // 초대 링크로 받은 코드를 채우고 바로 들어간다.
  void _joinInitialCode() {
    final code = widget.initialCode;
    if (code == null) return;
    _code.text = code;
    // 첫 프레임 뒤에 부른다. 화면을 그리는 중에 상태를 바꾸면 안 된다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _join();
    });
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _join() =>
      ref.read(ledgerStartNotifierProvider.notifier).join(_code.text);

  // QR을 읽으면 입력란을 채우고 바로 들어간다. 코드를 손으로 적는 것과 같은 길로 보낸다.
  Future<void> _scan() async {
    final code = await widget.openScan(context);
    if (code == null || !mounted) return;
    _code.text = code;
    _join();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(ledgerStartNotifierProvider);
    final notifier = ref.read(ledgerStartNotifierProvider.notifier);
    listenLedgerStartFailure(context, ref);
    final codeProblem = state.codeProblem;
    return DismissKeyboardOnBack(
      child: Scaffold(
        backgroundColor: theme.colorScheme.surfaceContainerLowest,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  const FormNavBar(
                    title: '초대 코드로 입장',
                    closeKey: Key('join-back'),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      children: [
                        LabeledField(
                          label: '초대 코드',
                          child: TextField(
                            key: const Key('invite-code'),
                            controller: _code,
                            enabled: !state.busy,
                            decoration: InputDecoration(
                              hintText: '받은 코드를 붙여 넣어 주세요',
                              errorText: codeProblem == null
                                  ? null
                                  : keepAll(
                                      inviteCodeProblemMessage(codeProblem),
                                    ),
                            ),
                            textCapitalization: TextCapitalization.characters,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) => notifier.codeEdited(),
                            onSubmitted: (_) => _join(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          keepAll('초대 코드는 만든 날부터 7일 동안 쓸 수 있어요.'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: context.appColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          key: const Key('scan-invite-qr'),
                          onPressed: state.busy
                              ? null
                              : () => unawaited(_scan()),
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('QR로 입장하기'),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          key: const Key('join-ledger'),
                          onPressed: state.busy ? null : _join,
                          child: const Text('입장하기'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
