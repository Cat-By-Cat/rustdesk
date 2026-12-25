import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/linkdesk/session_popover_host.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computePopoverAnchorLayout', () {
    const screen = Size(1440, 900);

    test('anchors top horizontal toolbar button centered below the bar', () {
      final layout = computePopoverAnchorLayout(
        anchorTopLeft: const Offset(680, 12),
        anchorSize: const Size(64, 26),
        screenSize: screen,
        panelWidth: 344,
        anchorAxis: Axis.horizontal,
      );

      expect(layout.top, 48); // 12 + 26 + 10
      expect(layout.bottom, isNull);
      expect(layout.left, closeTo(680 + 32 - 172, 0.01));
      expect(layout.scaleAlignment, Alignment.topCenter);
    });

    test('anchors bottom horizontal toolbar button above the bar', () {
      final layout = computePopoverAnchorLayout(
        anchorTopLeft: const Offset(680, 856),
        anchorSize: const Size(64, 26),
        screenSize: screen,
        panelWidth: 344,
        anchorAxis: Axis.horizontal,
      );

      expect(layout.top, isNull);
      expect(layout.bottom, isNotNull);
      expect(layout.bottom!, greaterThan(50));
      expect(layout.scaleAlignment, Alignment.bottomCenter);
    });

    test('anchors left vertical docked toolbar button to the right of the bar',
        () {
      final layout = computePopoverAnchorLayout(
        anchorTopLeft: const Offset(10, 260),
        anchorSize: const Size(28, 28),
        screenSize: screen,
        panelWidth: 348,
        anchorAxis: Axis.vertical,
      );

      expect(layout.left, 48); // 10 + 28 + 10
      expect(layout.top, 260);
      expect(layout.bottom, isNull);
      expect(layout.scaleAlignment, Alignment.topLeft);
    });

    test('anchors right vertical docked toolbar button to the left of the bar',
        () {
      final layout = computePopoverAnchorLayout(
        anchorTopLeft: const Offset(1400, 260),
        anchorSize: const Size(28, 28),
        screenSize: screen,
        panelWidth: 348,
        anchorAxis: Axis.vertical,
      );

      expect(layout.left, 1400 - 348 - 10);
      expect(layout.top, 260);
      expect(layout.scaleAlignment, Alignment.topRight);
    });

    test('clamps panel inside horizontal screen margins near edge', () {
      final layout = computePopoverAnchorLayout(
        anchorTopLeft: const Offset(4, 12),
        anchorSize: const Size(48, 26),
        screenSize: screen,
        panelWidth: 356,
        anchorAxis: Axis.horizontal,
      );

      expect(layout.left, 12);
    });
  });

  group('LinkDeskPopoverState', () {
    test('defaults to closed', () {
      expect(LinkDeskPopoverState.isOpen.value, isFalse);
    });
  });
}
