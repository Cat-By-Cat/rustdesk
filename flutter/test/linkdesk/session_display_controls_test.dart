import 'package:flutter/material.dart';
import 'package:flutter_hbb/linkdesk/session_display_controls.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapDark(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(
      backgroundColor: const Color(0xFF1C1C1E),
      body: Center(
        child: SizedBox(width: 292, child: child),
      ),
    ),
  );
}

void main() {
  group('nextAvailableVirtualDisplaySlot', () {
    test('picks first unused slot in [1..maxCount] and fills gaps', () {
      expect(nextAvailableVirtualDisplaySlot(const []), 1);
      expect(nextAvailableVirtualDisplaySlot(const [1]), 2);
      expect(nextAvailableVirtualDisplaySlot(const [1, 3]), 2);
      expect(nextAvailableVirtualDisplaySlot(const [2, 3, 4]), 1);
      expect(nextAvailableVirtualDisplaySlot(const [1, 2, 3, 4]), isNull);
    });
  });

  group('SessionMultiDisplaySection', () {
    const monitors = [
      DisplayMonitorItem(
        index: 0,
        width: 2560,
        height: 1440,
        isCurrent: true,
      ),
      DisplayMonitorItem(
        index: 1,
        width: 1920,
        height: 1080,
        isCurrent: false,
        isVirtual: true,
      ),
    ];

    testWidgets(
        'switches monitor in same window, pops out to independent window, merges all, and spans local monitors',
        (tester) async {
      int? selectedSameWindow;
      int? poppedOutMonitor;
      var selectedAll = false;
      var spannedAll = false;

      await tester.pumpWidget(_wrapDark(
        SessionMultiDisplaySection(
          monitors: monitors,
          isAllDisplaysSelected: false,
          supportsMultiWindow: true,
          localMonitorCount: 2,
          onSelectInSameWindow: (idx) => selectedSameWindow = idx,
          onOpenInNewWindow: (idx) => poppedOutMonitor = idx,
          onSelectAllDisplays: () => selectedAll = true,
          onSpanAllLocalMonitors: () => spannedAll = true,
        ),
      ));

      expect(find.text('屏幕 1'), findsOneWidget);
      expect(find.text('屏幕 2'), findsOneWidget);
      expect(find.text('虚拟'), findsOneWidget);
      expect(find.text('2560×1440'), findsOneWidget);
      expect(find.text('1920×1080'), findsOneWidget);
      expect(find.text('合并查看全部屏'), findsOneWidget);
      expect(find.text('铺满我的 2 块屏'), findsOneWidget);

      await tester.tap(find.text('屏幕 2'));
      await tester.pump();
      expect(selectedSameWindow, 1);

      await tester.tap(find.byIcon(Icons.open_in_new_rounded).at(1));
      await tester.pump();
      expect(poppedOutMonitor, 1);

      await tester.tap(find.text('合并查看全部屏'));
      await tester.pump();
      expect(selectedAll, isTrue);

      await tester.tap(find.text('铺满我的 2 块屏'));
      await tester.pump();
      expect(spannedAll, isTrue);
    });

    testWidgets('hides span-all pill when local machine has only 1 monitor',
        (tester) async {
      await tester.pumpWidget(_wrapDark(
        SessionMultiDisplaySection(
          monitors: monitors,
          isAllDisplaysSelected: false,
          supportsMultiWindow: true,
          localMonitorCount: 1,
          onSelectInSameWindow: (_) {},
          onOpenInNewWindow: (_) {},
          onSelectAllDisplays: () {},
          onSpanAllLocalMonitors: () {},
        ),
      ));

      expect(find.text('合并查看全部屏'), findsOneWidget);
      expect(find.textContaining('铺满我的'), findsNothing);
    });

    testWidgets('blocks switching and pop-out when privacy mode locks displays',
        (tester) async {
      int? selected;
      int? popped;

      await tester.pumpWidget(_wrapDark(
        SessionMultiDisplaySection(
          monitors: monitors,
          isAllDisplaysSelected: false,
          supportsMultiWindow: true,
          localMonitorCount: 2,
          privacyLocked: true,
          onSelectInSameWindow: (idx) => selected = idx,
          onOpenInNewWindow: (idx) => popped = idx,
          onSelectAllDisplays: () {},
          onSpanAllLocalMonitors: () {},
        ),
      ));

      await tester.tap(find.text('屏幕 2'));
      await tester.tap(find.byIcon(Icons.open_in_new_rounded).first);
      await tester.pump();
      expect(selected, isNull);
      expect(popped, isNull);
      expect(find.textContaining('铺满我的'), findsNothing);
    });
  });

  group('SessionVirtualDisplaySection', () {
    testWidgets('adds, removes single slot, and unplugs all RustDesk virtual displays',
        (tester) async {
      var addCount = 0;
      int? removedSlot;
      var removedAll = false;

      await tester.pumpWidget(_wrapDark(
        SessionVirtualDisplaySection(
          isRustDeskIdd: true,
          isAmyuniIdd: false,
          activeRustDeskSlots: const [1, 2],
          amyuniCount: 0,
          maxVirtualDisplays: 4,
          privacyActive: false,
          onAddVirtualDisplay: () => addCount++,
          onRemoveRustDeskSlot: (slot) => removedSlot = slot,
          onRemoveAllRustDesk: () => removedAll = true,
        ),
      ));

      expect(find.text('虚拟扩展屏'), findsOneWidget);
      expect(find.text('已开启 2 块'), findsOneWidget);
      expect(find.text('+ 添加虚拟屏'), findsOneWidget);
      expect(find.text('虚拟屏 1'), findsOneWidget);
      expect(find.text('虚拟屏 2'), findsOneWidget);
      expect(find.text('全部拔出'), findsOneWidget);

      await tester.tap(find.text('+ 添加虚拟屏'));
      await tester.tap(find.text('虚拟屏 2'));
      await tester.tap(find.text('全部拔出'));
      await tester.pump();

      expect(addCount, 1);
      expect(removedSlot, 2);
      expect(removedAll, isTrue);
    });

    testWidgets('shows explicit privacy warning and disables actions when privacy mode is active',
        (tester) async {
      var addCalled = false;
      var removeCalled = false;

      await tester.pumpWidget(_wrapDark(
        SessionVirtualDisplaySection(
          isRustDeskIdd: true,
          isAmyuniIdd: false,
          activeRustDeskSlots: const [1],
          amyuniCount: 0,
          maxVirtualDisplays: 4,
          privacyActive: true,
          onAddVirtualDisplay: () => addCalled = true,
          onRemoveRustDeskSlot: (_) => removeCalled = true,
        ),
      ));

      expect(find.text('开启防窥黑屏时暂不可增删虚拟屏'), findsOneWidget);
      await tester.tap(find.text('+ 添加虚拟屏'));
      await tester.tap(find.text('虚拟屏 1'));
      await tester.pump();
      expect(addCalled, isFalse);
      expect(removeCalled, isFalse);
    });

    testWidgets('supports Amyuni virtual display add and remove actions',
        (tester) async {
      var added = false;
      var removed = false;

      await tester.pumpWidget(_wrapDark(
        SessionVirtualDisplaySection(
          isRustDeskIdd: false,
          isAmyuniIdd: true,
          activeRustDeskSlots: const [],
          amyuniCount: 1,
          maxVirtualDisplays: 4,
          privacyActive: false,
          onAddVirtualDisplay: () => added = true,
          onRemoveOneAmyuni: () => removed = true,
        ),
      ));

      expect(find.text('已开启 1 块'), findsOneWidget);
      await tester.tap(find.text('+ 添加虚拟屏'));
      await tester.tap(find.text('移除一块虚拟屏'));
      await tester.pump();
      expect(added, isTrue);
      expect(removed, isTrue);
    });
  });

  group('SessionQuickResolutionBanner', () {
    testWidgets('triggers one-click match-local and restore-original callbacks',
        (tester) async {
      var matched = false;
      var restored = false;

      await tester.pumpWidget(_wrapDark(
        SessionQuickResolutionBanner(
          fitWidth: 2560,
          fitHeight: 1440,
          originalWidth: 1920,
          originalHeight: 1080,
          onMatchLocal: () => matched = true,
          onRestoreOriginal: () => restored = true,
        ),
      ));

      expect(find.text('一键匹配本机 2560×1440'), findsOneWidget);
      expect(find.text('恢复原分辨率 1920×1080'), findsOneWidget);

      await tester.tap(find.text('一键匹配本机 2560×1440'));
      await tester.tap(find.text('恢复原分辨率 1920×1080'));
      await tester.pump();

      expect(matched, isTrue);
      expect(restored, isTrue);
    });
  });
}
