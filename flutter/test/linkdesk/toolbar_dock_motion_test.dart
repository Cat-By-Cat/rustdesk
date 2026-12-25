import 'package:flutter/material.dart';
import 'package:flutter_hbb/linkdesk/toolbar_dock_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LinkDeskAnimatedToolbarDock Apple morph motion', () {
    testWidgets('animates smoothly between expanded pill and collapsed notch',
        (tester) async {
      bool collapsed = false;
      int settledCount = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Align(
                  alignment: Alignment.topCenter,
                  child: LinkDeskAnimatedToolbarDock(
                    collapsed: collapsed,
                    edge: LinkDeskDockEdge.top,
                    onAnimationSettled: () => settledCount++,
                    expandedChild: const SizedBox(
                      key: Key('expanded_pill'),
                      width: 420,
                      height: 36,
                    ),
                    collapsedChild: const SizedBox(
                      key: Key('collapsed_notch'),
                      width: 62,
                      height: 14,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      // Initially settled expanded: expanded pill visible, collapsed notch offstage.
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);
      expect(find.byKey(const Key('collapsed_notch')), findsNothing);
      final expandedDockSize =
          tester.getSize(find.byType(LinkDeskAnimatedToolbarDock));
      expect(expandedDockSize.width, equals(420.0));

      // Trigger smooth collapse -> mid-flight both layers animate together.
      setHostState(() => collapsed = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);

      // Settle collapse -> expanded pill offstage, collapsed notch owns exact bounds.
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expanded_pill')), findsNothing);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);
      final collapsedDockSize =
          tester.getSize(find.byType(LinkDeskAnimatedToolbarDock));
      expect(collapsedDockSize.width, equals(62.0));
      expect(collapsedDockSize.height, equals(14.0));
      expect(settledCount, equals(1));

      // Trigger expand and interrupt mid-flight back to collapse cleanly.
      setHostState(() => collapsed = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('expanded_pill')), findsOneWidget);

      setHostState(() => collapsed = true);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expanded_pill')), findsNothing);
      expect(find.byKey(const Key('collapsed_notch')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final edge in LinkDeskDockEdge.values) {
      testWidgets('transitions cleanly on $edge edge', (tester) async {
        bool collapsed = true;
        late StateSetter setHostState;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, setState) {
                  setHostState = setState;
                  return LinkDeskAnimatedToolbarDock(
                    collapsed: collapsed,
                    edge: edge,
                    expandedChild: const SizedBox(
                      key: Key('exp'),
                      width: 240,
                      height: 36,
                    ),
                    collapsedChild: const SizedBox(
                      key: Key('col'),
                      width: 48,
                      height: 14,
                    ),
                  );
                },
              ),
            ),
          ),
        );

        expect(find.byKey(const Key('col')), findsOneWidget);
        setHostState(() => collapsed = false);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('exp')), findsOneWidget);
        expect(find.byKey(const Key('col')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
