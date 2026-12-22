import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/providers.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/year_month.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/keep_all.dart';
import '../../domain/repository/entries_repository.dart';
import '../../domain/usecase/month/plan_auto_settle_use_case.dart';
import '../../domain/format/won.dart';
import '../../core/widget/entry_kind_label.dart';
import 'auto_settle_notifier.dart';
import 'installment_fill_notifier.dart';
import 'month_fill_notifier.dart';
import 'months_backfill_notifier.dart';

/// 이 폭부터 아래 탭 막대 대신 옆 탭 막대를 쓴다. 아이패드·Mac, 가로로 눕힌 휴대폰이 해당한다.
const wideLayoutMinWidth = 600.0;

/// 홈의 탭. 순서가 router.dart의 탭 경로(branch) 순서다.
enum HomeTab {
  home('홈', Icons.home_outlined, Icons.home),
  // 내역·통계 아이콘은 채운 모양이 따로 없어 고른 탭에서도 같다. 굵은 이름과 바탕으로 구분한다.
  entries('내역', Icons.format_list_bulleted, Icons.format_list_bulleted),
  stats('통계', Icons.bar_chart_rounded, Icons.bar_chart_rounded),
  settings('설정', Icons.settings_outlined, Icons.settings);

  const HomeTab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;

  /// 고른 탭의 아이콘. 바탕색 차이가 작아서 색만으로 고른 탭을 알리지 않게 채운 모양을 쓴다.
  final IconData selectedIcon;

  /// 테스트에서 탭을 찾을 키.
  Key get key => Key('tab-$name');
}

/// [month]에 [kind] 항목을 더하는 입력 화면을 연다. 화면 이동은 router.dart가 정해서 넘겨준다.
typedef AddEntry =
    void Function(BuildContext context, EntryKind kind, YearMonth month);

/// 홈의 탭 틀. 좁은 화면에서는 아래에 떠 있는 탭 막대, 넓은 화면에서는 옆 탭 막대를 둔다.
///
/// 내역 탭에서만 + 버튼을 둔다. 좁은 화면은 탭 막대 위 오른쪽에 떠 있고, 넓은 화면은 옆 탭 막대 맨 위다.
/// 어느 쪽이든 + 버튼이 있든 없든 탭 막대의 폭과 탭 위치는 그대로다.
/// 탭마다 화면 상태(스크롤 위치 등)를 [StatefulNavigationShell]이 따로 지킨다.
/// 보고 있는 달(이번 달·다음 달)에 빠진 고정 지출은 어느 탭에 있든 반복 설정으로 채운다.

/// 서버가 받지 않아 목록에서 빠진 항목을 알리는 문구. 어느 항목인지 제목(없으면 종류)과 금액으로 보여준다.
String rejectedEntryMessage(RejectedEntry entry) {
  final name = entry.title.isEmpty ? entryKindLabel(entry.kind) : entry.title;
  final amount = entry.amount;
  final item = amount == null ? name : '$name · ${won(amount)}';
  // 문장마다 줄을 바꾸고, 항목은 가운데 줄에 따로 둬서 제목·금액 중간에서 줄이 바뀌지 않게 한다.
  return '서버가 받지 않아 목록에서 빠졌어요.\n$item\n쓰기 권한이 있는지 확인해 주세요.';
}

class HomeShell extends ConsumerWidget {
  const HomeShell({
    required this.navigationShell,
    required this.onAddEntry,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final AddEntry onAddEntry;

  HomeTab get _current => HomeTab.values[navigationShell.currentIndex];

  // 지금 탭을 다시 누르면 그 탭의 첫 화면으로 돌아간다.
  void _select(HomeTab tab) => navigationShell.goBranch(
    tab.index,
    initialLocation: tab.index == navigationShell.currentIndex,
  );

  // 홈에서는 일상 지출, 내역에서는 보던 칸에 맞는 항목을 더한다.
  // 달 목록이 없는 옛 가계부는 그대로 허용한다.
  VoidCallback? _addEntry(BuildContext context, WidgetRef ref) {
    final canWrite = ref.watch(myRoleProvider)?.canWrite ?? false;
    final months = ref.watch(ledgerMonthsProvider);
    final month = ref.watch(selectedMonthProvider);
    if (!canWrite || (months != null && !months.contains(month))) return null;
    return switch (_current) {
      HomeTab.entries => () => onAddEntry(
        context,
        ref.read(selectedEntryTabProvider).addKind,
        ref.read(selectedMonthProvider),
      ),
      HomeTab.home => () => onAddEntry(context, EntryKind.extra, month),
      HomeTab.stats || HomeTab.settings => null,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 그달을 처음 열거나 반복 설정이 늘면 빠진 고정 지출을 만든다. 탭 화면보다 먼저 듣기 시작해서
    // 처음 값은 늘 불러오는 중(null)이고, 그달 항목과 고정 지출을 받은 뒤 바뀐 값으로 불린다.
    ref.listen(plannedFillProvider, (_, fill) {
      if (fill == null) return;
      ref.read(monthFillNotifierProvider.notifier).fill(fill);
    });
    // 할부도 같은 방식으로 그달에 빠진 회차(추가 지출)를 만든다. 고정 지출과 따로 된 트랜잭션이다.
    ref.listen(installmentFillProvider, (_, fill) {
      if (fill == null) return;
      ref.read(installmentFillNotifierProvider.notifier).fill(fill);
    });
    // 목록이 생기기 전에 만든 가계부면 항목 있는 달을 한 번 모은다. Notifier가 스스로 듣고, 여기서는 살려 두기만 한다.
    ref.listen(monthsBackfillNotifierProvider, (_, _) {});
    // 기다리지 않고 더한 항목을 서버가 거부하면 목록에서 조용히 빠지므로, 어느 탭에 있든 알린다.
    ref.listen(rejectedEntriesProvider, (_, rejected) {
      if (rejected case AsyncData(value: final entry)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const Key('entry-rejected'),
            content: Text(keepAll(rejectedEntryMessage(entry))),
          ),
        );
      }
    });
    final onAdd = _addEntry(context, ref);
    // 예정일이 된 고정 지출·고정 수입을 저절로 완료한다. 홈·내역 탭을 보고 있을 때만 한다(_AutoSettleGate).
    return _AutoSettleGate(
      current: _current,
      child: _HomeBackHandler(
        current: _current,
        onBackToHome: () => navigationShell.goBranch(HomeTab.home.index),
        child: MediaQuery.sizeOf(context).width >= wideLayoutMinWidth
            ? Scaffold(
                body: Row(
                  children: [
                    _SideTabBar(
                      selected: _current,
                      onSelect: _select,
                      onAdd: onAdd,
                    ),
                    Expanded(child: navigationShell),
                  ],
                ),
              )
            : Scaffold(
                // 탭 막대가 내용 위에 떠 있도록 본문을 막대 뒤까지 늘린다. 본문은 그 높이만큼 아래 여백을 둔다(TabPage).
                extendBody: true,
                body: navigationShell,
                bottomNavigationBar: _BottomTabBar(
                  selected: _current,
                  onSelect: _select,
                  onAdd: onAdd,
                ),
              ),
      ),
    );
  }
}

/// 예정일이 된 고정 지출·고정 수입을 저절로 완료하는 때를 정한다. 항목마다 한 번만이고, 채우기와 따로 된 트랜잭션이다.
///
/// 홈·내역 탭을 보고 있을 때만 한다. 설정의 휴지통도 같은 보고 있는 달을 써서, 거기서 지난달로 옮기기만 해도
/// 그달 항목이 완료되면 안 되기 때문이다. 다음 때에 [AutoSettleNotifier.settle]로 넘긴다.
/// - 홈·내역 탭에서 요청([autoSettleProvider])이 바뀔 때
/// - 통계·설정 탭에서 홈·내역 탭으로 올 때(뒤로 가기로 홈에 올 때 포함). 그사이 요청이 그대로여도 지금 요청으로 한 번 부른다.
/// - 앱이 다시 앞으로 올 때. 요청을 지금 시각으로 다시 계산하고 홈·내역 탭이면 한 번 부른다.
///   예정일 전날 홈을 본 채 내려 두었다가 당일에 돌아왔거나, 지난번 쓰기가 오프라인으로 실패했으면
///   달·항목이 그대로라 요청이 다시 계산되지 않거나 같은 값이라 알리지 않기 때문이다.
///
/// 같은 요청이 겹쳐 와도 Notifier가 한 번만 한다.
class _AutoSettleGate extends ConsumerStatefulWidget {
  const _AutoSettleGate({required this.current, required this.child});

  final HomeTab current;
  final Widget child;

  @override
  ConsumerState<_AutoSettleGate> createState() => _AutoSettleGateState();
}

class _AutoSettleGateState extends ConsumerState<_AutoSettleGate> {
  late final AppLifecycleListener _lifecycle;

  static bool _settlesOn(HomeTab tab) => switch (tab) {
    HomeTab.home || HomeTab.entries => true,
    HomeTab.stats || HomeTab.settings => false,
  };

  // 홈·내역 탭이고 앱이 앞에 있을 때만 쓴다. 뒤로 내려 둔 동안 그달 항목이 바뀌어도 쓰지 않고 돌아올 때 한다.
  // 생명주기를 아직 모르면(앱을 막 띄운 때) 앞에 있는 것으로 본다.
  bool get _active =>
      _settlesOn(widget.current) &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed => true,
        AppLifecycleState.inactive ||
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => false,
      };

  // 기다리던 요청을 이어서 하기 직전에 다시 묻는다. 그사이 앱을 내렸거나 다른 탭·다른 달·다른 가계부로 옮겼으면 하지 않는다.
  bool _canRun(AutoSettle request) =>
      mounted &&
      _active &&
      ref.read(selectedMonthProvider) == request.month &&
      ref.read(currentLedgerProvider)?.id == request.ledgerId;

  void _settle(AutoSettle request) => ref
      .read(autoSettleNotifierProvider.notifier)
      .settle(request, canRun: () => _canRun(request));

  // 지금 시각으로 다시 계산한 요청으로 한 번 부른다. 공급자 값이 바뀌지 않았어도 부른다.
  // 탭을 밤새 두었다가 옮기거나 앱으로 돌아오면 오늘이 바뀌었을 수 있다.
  // 이번 달도 오늘로 다시 정해서, 달을 직접 옮기지 않았으면 보는 달이 새 이번 달로 따라간 뒤 판단한다.
  void _settleNow() {
    if (!mounted || !_active) return;
    ref
      ..invalidate(todayHolidaysProvider)
      ..invalidate(thisLedgerMonthProvider)
      ..read(thisLedgerMonthProvider)
      ..invalidate(autoSettleProvider);
    final request = ref.read(autoSettleProvider);
    if (request == null) return;
    _settle(request);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _settleNow);
  }

  @override
  void didUpdateWidget(_AutoSettleGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 홈 ↔ 내역처럼 둘 다 쓰는 탭 사이를 옮겨도 다시 판단한다(자정을 넘겼거나 앞서 오프라인으로 실패했을 수 있다).
    if (oldWidget.current != widget.current && _active) {
      // 그리는 중에는 공급자 상태를 바꿀 수 없어서 다 그린 뒤에 부른다.
      WidgetsBinding.instance.addPostFrameCallback((_) => _settleNow());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(autoSettleProvider, (_, request) {
      if (request == null || !_active) return;
      _settle(request);
    });
    return widget.child;
  }
}

/// 홈 탭에서 한 번 뒤로 간 뒤 이 시간 안에 다시 뒤로 가면 앱을 닫는다. 안내 스낵바도 이만큼 보인다.
const homeExitWindow = Duration(seconds: 2);

/// Android 뒤로가기(버튼이나 스와이프 동작)로 탭의 첫 화면을 벗어날 때의 동작.
///
/// 홈이 아닌 탭에서는 홈 탭으로 가고, 홈 탭에서는 안내를 띄운 뒤 [homeExitWindow] 안에 한 번 더 뒤로 가면 앱을 닫는다.
/// 탭 안의 하위 화면(설정 → 분류)과 탭 위로 연 화면(항목 입력)은 go_router가 안쪽 Navigator부터 닫으므로
/// 여기까지 오지 않고 평소처럼 닫힌다.
class _HomeBackHandler extends StatefulWidget {
  const _HomeBackHandler({
    required this.current,
    required this.onBackToHome,
    required this.child,
  });

  final HomeTab current;
  final VoidCallback onBackToHome;
  final Widget child;

  @override
  State<_HomeBackHandler> createState() => _HomeBackHandlerState();
}

class _HomeBackHandlerState extends State<_HomeBackHandler> {
  // 한 번 뒤로 간 뒤 앱 닫기를 기다리는 동안 살아 있다. 화면에서만 쓰는 상태라 위젯이 갖는다.
  Timer? _exitArmed;

  // 띄운 종료 안내와 그 안내가 화면에 보이는지. 다른 스낵바를 잘못 닫지 않게 이 안내만 골라 닫는 데 쓴다.
  // 스낵바는 맨 앞(보이는 것)일 때만 닫을 수 있어서, 아직 다른 스낵바 뒤에 있으면 보일 때 닫는다(onVisible).
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _exitHint;
  bool _exitHintVisible = false;

  bool get _armed => _exitArmed?.isActive ?? false;

  void _disarm() {
    _exitArmed?.cancel();
    _exitArmed = null;
  }

  void _showExitHint(ScaffoldMessengerState messenger) {
    late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> hint;
    hint = messenger.showSnackBar(
      SnackBar(
        key: const Key('exit-hint'),
        duration: homeExitWindow,
        onVisible: () {
          // 기다리는 사이 탭을 옮기는 등 필요 없어졌으면 보이자마자 닫는다.
          if (_exitHint != hint) {
            hint.close();
            return;
          }
          _exitHintVisible = true;
        },
        // 버튼과 스와이프 동작 어느 쪽으로도 맞게 '누르면' 대신 '뒤로 가면'이라고 쓴다.
        content: Text(keepAll('한 번 더 뒤로 가면 앱이 종료돼요.')),
      ),
    );
    _exitHint = hint;
    _exitHintVisible = false;
    unawaited(
      hint.closed.then((_) {
        if (_exitHint != hint) return;
        _exitHint = null;
        _exitHintVisible = false;
      }),
    );
  }

  void _closeExitHint() {
    final hint = _exitHint;
    final visible = _exitHintVisible;
    _exitHint = null;
    _exitHintVisible = false;
    if (hint != null && visible) hint.close();
  }

  void _onBack() {
    final messenger = ScaffoldMessenger.of(context);
    if (widget.current != HomeTab.home) {
      widget.onBackToHome();
      return;
    }
    if (_armed) {
      _disarm();
      _closeExitHint();
      unawaited(SystemNavigator.pop());
      return;
    }
    _exitArmed = Timer(homeExitWindow, () {});
    _closeExitHint();
    messenger.hideCurrentSnackBar();
    _showExitHint(messenger);
  }

  @override
  void didUpdateWidget(_HomeBackHandler oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 다른 탭으로 옮기면 앱 닫기 대기를 풀고 종료 안내도 닫는다. 홈으로 돌아와 뒤로 가면 처음부터 다시 안내한다.
    if (oldWidget.current != widget.current) {
      _disarm();
      _closeExitHint();
    }
  }

  @override
  void dispose() {
    _disarm();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: widget.child,
    );
  }
}

/// 항목을 더하는 + 버튼. 포인트 색으로 채운 58 원이다.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed, required this.quick});

  static const diameter = 58.0;

  final bool quick;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // 탭 막대와 같은 중립 그림자. 포인트 색 그림자는 버튼이 빛나 보여서 쓰지 않는다.
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Tooltip(
        message: quick ? '일상 지출 추가' : '항목 추가',
        child: Semantics(
          // 식별자만 바뀌면 기기에 이전 값이 남으므로 탭별로 접근성 노드를 분리한다.
          key: ValueKey(quick),
          identifier: quick ? 'home-add-entry' : 'add-entry',
          button: true,
          child: Material(
            color: scheme.tertiary,
            shape: const CircleBorder(),
            child: InkWell(
              key: Key(quick ? 'home-add-entry' : 'add-entry'),
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox.square(
                dimension: diameter,
                child: Icon(Icons.add, size: 26, color: scheme.onTertiary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 좁은 화면의 아래 탭 막대. + 버튼은 탭 바로 옆에 두고, 자리 부족 시 위로 옮긴다.
class _BottomTabBar extends StatelessWidget {
  const _BottomTabBar({
    required this.selected,
    required this.onSelect,
    required this.onAdd,
  });

  final HomeTab selected;
  final ValueChanged<HomeTab> onSelect;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bar = _FloatingTabBar(selected: selected, onSelect: onSelect);
            final add = onAdd;
            if (add == null) return bar;
            final button = _AddButton(
              onPressed: add,
              quick: selected == HomeTab.home,
            );
            const gap = 12.0;
            if (constraints.maxWidth <
                _FloatingTabBar.minWidth + gap + _AddButton.diameter) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: button,
                  ),
                  bar,
                ],
              );
            }
            return Row(
              spacing: gap,
              children: [
                Expanded(child: bar),
                button,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 아래 탭 막대의 둥근 막대 부분.
class _FloatingTabBar extends StatelessWidget {
  const _FloatingTabBar({required this.selected, required this.onSelect});

  static const _padding = 6.0;
  static const _spacing = 2.0;
  static final minWidth =
      2 * _padding +
      HomeTab.values.length * kMinInteractiveDimension +
      (HomeTab.values.length - 1) * _spacing;

  final HomeTab selected;
  final ValueChanged<HomeTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const Key('tab-bar'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(31),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      // 고른 탭의 바탕(Ink)은 가장 가까운 Material 위에 그려진다. 막대 바탕을 Material로 둬야 가려지지 않는다.
      child: Material(
        // 뒤로 지나가는 내용이 살짝 비치게 카드 색을 95%로 둔다.
        color: scheme.surfaceContainer.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(31),
          side: BorderSide(color: scheme.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.all(_padding),
          // 막대 높이가 정해져 있어 글자 크기 설정은 1.3배까지만 따른다.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: SizedBox(
              height: 50,
              child: Row(
                spacing: _spacing,
                children: [
                  for (final tab in HomeTab.values)
                    Expanded(
                      child: _TabButton(
                        tab: tab,
                        selected: tab == selected,
                        onTap: () => onSelect(tab),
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

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final HomeTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 고른 탭은 연한 코발트 바탕에 파란 글자. 꽉 찬 포인트 색은 + 버튼과 남는 현금 카드에 남긴다.
    final color = selected
        ? scheme.onPrimaryContainer
        : context.appColors.textMuted;
    const radius = BorderRadius.all(Radius.circular(25));
    return Semantics(
      identifier: 'tab-${tab.name}',
      button: true,
      selected: selected,
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : null,
          borderRadius: radius,
        ),
        child: InkWell(
          key: tab.key,
          borderRadius: radius,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? tab.selectedIcon : tab.icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    // 고른 탭은 이름도 굵게 해서 색과 바탕 말고도 알아볼 수 있게 한다.
                    // 600과 700은 굵은 글꼴 하나로 그리는 기기가 있어 500과 700으로 벌린다.
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 넓은 화면의 옆 탭 막대. [onAdd]가 있으면 맨 위에 + 버튼을 둔다.
class _SideTabBar extends StatelessWidget {
  const _SideTabBar({
    required this.selected,
    required this.onSelect,
    required this.onAdd,
  });

  final HomeTab selected;
  final ValueChanged<HomeTab> onSelect;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = context.appColors.textMuted;
    final label = theme.textTheme.labelMedium?.copyWith(fontSize: 12);
    return NavigationRail(
      selectedIndex: selected.index,
      onDestinationSelected: (index) => onSelect(HomeTab.values[index]),
      labelType: NavigationRailLabelType.all,
      groupAlignment: -0.9,
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(
        color: scheme.onPrimaryContainer,
        size: 22,
      ),
      unselectedIconTheme: IconThemeData(color: muted, size: 22),
      selectedLabelTextStyle: label?.copyWith(
        color: scheme.onPrimaryContainer,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: label?.copyWith(
        color: muted,
        fontWeight: FontWeight.w500,
      ),
      // + 버튼이 없는 탭에서도 자리를 비워 둬서, 탭을 옮길 때 탭 막대가 위아래로 움직이지 않게 한다.
      leading: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 12),
        child: SizedBox.square(
          dimension: 58,
          child: switch (onAdd) {
            final onAdd? => _AddButton(
              onPressed: onAdd,
              quick: selected == HomeTab.home,
            ),
            null => null,
          },
        ),
      ),
      destinations: [
        for (final tab in HomeTab.values)
          NavigationRailDestination(
            icon: Semantics(
              identifier: 'tab-${tab.name}',
              child: Icon(tab.icon, key: tab.key),
            ),
            // 레일은 둘 중 하나만 그리므로 같은 키를 줘도 겹치지 않는다.
            selectedIcon: Semantics(
              identifier: 'tab-${tab.name}',
              child: Icon(tab.selectedIcon, key: tab.key),
            ),
            label: Text(tab.label),
          ),
      ],
    );
  }
}
