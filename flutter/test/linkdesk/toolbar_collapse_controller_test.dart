import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/linkdesk/session_popover_host.dart';
import 'package:flutter_hbb/linkdesk/session_safety_dialogs.dart';
import 'package:flutter_hbb/linkdesk/toolbar_collapse_controller.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _PrefBinding extends Fake implements RustdeskImpl {
  final Map<String, String> opts = {};

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) =>
      opts[k] ?? '';

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    opts[k] = v;
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
}

void main() {
  late _PrefBinding binding;

  setUpAll(() async {
    isTest = true;
    binding = _PrefBinding();
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
  });

  setUp(() {
    binding.opts.clear();
    LinkDeskToolbarPrefs.setConfirmDisconnect(true);
    LinkDeskToolbarPrefs.setHoverExpand(true);
    LinkDeskPopoverState.isOpen.value = false;
  });

  group('ToolbarAutoCollapseController state machine', () {
    test('hovering collapsed handle waits expandDelay and cancels on fast sweep',
        () async {
      int expands = 0;
      int collapses = 0;
      final ctrl = ToolbarAutoCollapseController(
        collapsed: true,
        expandDelay: const Duration(milliseconds: 80),
        collapseDelay: const Duration(milliseconds: 100),
        onExpand: () => expands++,
        onCollapse: () => collapses++,
      );
      addTearDown(ctrl.dispose);

      // Fast sweep across top edge (< 80ms) must NOT pop open the toolbar.
      ctrl.onHandleHoverEnter();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      ctrl.onHandleHoverExit();
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(expands, 0);
      expect(ctrl.collapsed, isTrue);

      // Deliberate hover (>= 80ms) expands cleanly.
      ctrl.onHandleHoverEnter();
      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(expands, 1);
      expect(ctrl.collapsed, isFalse);

      // Leaving without hovering expanded toolbar auto-collapses symmetrically.
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(collapses, 1);
      expect(ctrl.collapsed, isTrue);
    });

    test('pointer over expanded bar keeps open; pointer exit collapses reliably',
        () async {
      int collapses = 0;
      final ctrl = ToolbarAutoCollapseController(
        collapsed: false,
        expandDelay: const Duration(milliseconds: 50),
        collapseDelay: const Duration(milliseconds: 80),
        onExpand: () {},
        onCollapse: () => collapses++,
      );
      addTearDown(ctrl.dispose);

      ctrl.onToolbarPointerEnter();
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(collapses, 0);
      expect(ctrl.collapsed, isFalse);

      // Pointer moves away (even without canvas enter callback!) -> collapses.
      ctrl.onToolbarPointerExit();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(collapses, 1);
      expect(ctrl.collapsed, isTrue);
    });

    test('popover open blocks collapse; closing popover resumes auto-collapse',
        () async {
      int collapses = 0;
      final ctrl = ToolbarAutoCollapseController(
        collapsed: false,
        expandDelay: const Duration(milliseconds: 50),
        collapseDelay: const Duration(milliseconds: 80),
        onExpand: () {},
        onCollapse: () => collapses++,
      );
      addTearDown(ctrl.dispose);

      ctrl.setPopoverOpen(true);
      ctrl.onToolbarPointerExit();
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(collapses, 0);

      ctrl.setPopoverOpen(false);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(collapses, 1);
    });

    test('pinned stays open; unpinning while pointer outside collapses',
        () async {
      int collapses = 0;
      final ctrl = ToolbarAutoCollapseController(
        pinned: true,
        collapsed: false,
        expandDelay: const Duration(milliseconds: 50),
        collapseDelay: const Duration(milliseconds: 80),
        onExpand: () {},
        onCollapse: () => collapses++,
      );
      addTearDown(ctrl.dispose);

      ctrl.onToolbarPointerExit();
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(collapses, 0);

      ctrl.syncExternalState(pinned: false);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(collapses, 1);
    });

    test('disabling hoverExpand requires explicit click to expand', () async {
      int expands = 0;
      final ctrl = ToolbarAutoCollapseController(
        collapsed: true,
        hoverExpandEnabled: false,
        expandDelay: const Duration(milliseconds: 40),
        collapseDelay: const Duration(milliseconds: 80),
        onExpand: () => expands++,
        onCollapse: () {},
      );
      addTearDown(ctrl.dispose);

      ctrl.onHandleHoverEnter();
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(expands, 0);
      expect(ctrl.collapsed, isTrue);

      ctrl.onExplicitToggle(nextCollapsed: false);
      expect(expands, 1);
      expect(ctrl.collapsed, isFalse);
    });
  });

  group('showLinkDeskDisconnectConfirmDialog progressive opt-out', () {
    testWidgets('cancels cleanly, then confirms with opt-out and skips next time',
        (tester) async {
      late BuildContext capturedCtx;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            capturedCtx = ctx;
            return const SizedBox.shrink();
          }),
        ),
      ));

      // First tap: cancel returns false and keeps confirmation enabled.
      final cancelF = showLinkDeskDisconnectConfirmDialog(
        capturedCtx,
        deviceLabel: 'Mac Studio',
      );
      await tester.pumpAndSettle();
      expect(find.text('断开与「Mac Studio」的远控连接？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await cancelF, isFalse);
      expect(LinkDeskToolbarPrefs.confirmDisconnect.value, isTrue);

      // Second tap: check "以后不再提示，直接断开" and confirm.
      final okF = showLinkDeskDisconnectConfirmDialog(
        capturedCtx,
        deviceLabel: 'Mac Studio',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('以后不再提示，直接断开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('断开连接'));
      await tester.pumpAndSettle();
      expect(await okF, isTrue);
      expect(LinkDeskToolbarPrefs.confirmDisconnect.value, isFalse);

      // Third tap: bypasses dialog immediately!
      final instant = await showLinkDeskDisconnectConfirmDialog(
        capturedCtx,
        deviceLabel: 'Mac Studio',
      );
      expect(instant, isTrue);
      expect(find.text('断开连接'), findsNothing);
    });
  });
}
