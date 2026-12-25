import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/linkdesk/active_remote_sessions.dart';
import 'package:flutter_hbb/linkdesk/device_workbench_view.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';

void main() {
  group('ActiveRemoteSession.formatElapsed', () {
    test('formats minutes, seconds, hours, and clamps negative duration', () {
      final start = DateTime(2026, 12, 24, 10, 0, 0);
      final s = ActiveRemoteSession(
        peerId: '192.168.1.20',
        windowId: 1,
        startedAt: start,
      );
      expect(s.formatElapsed(start.subtract(const Duration(seconds: 5))),
          '00:00');
      expect(s.formatElapsed(start), '00:00');
      expect(s.formatElapsed(start.add(const Duration(seconds: 84))), '01:24');
      expect(
        s.formatElapsed(start.add(const Duration(hours: 1, minutes: 1, seconds: 5))),
        '1:01:05',
      );
    });
  });

  group('ActiveRemoteSessionStore', () {
    test('tracks multi-window peers, preserves startedAt, and clears cleanly',
        () {
      var now = DateTime(2026, 12, 24, 10, 0, 0);
      final store = ActiveRemoteSessionStore(clock: () => now);
      var notifications = 0;
      store.addListener(() => notifications++);

      store.updateWindowPeers(1, ['192.168.1.20']);
      expect(store.count, 1);
      expect(store.hasAny, isTrue);
      expect(notifications, 1);
      final firstStart = store.sessions.first.startedAt;

      // Redundant identical update should not notify.
      store.updateWindowPeers(1, [' 192.168.1.20 ']);
      expect(notifications, 1);

      // Adding a second tab later preserves the first tab's startedAt.
      now = now.add(const Duration(seconds: 42));
      store.updateWindowPeers(1, ['192.168.1.20', '102 345 678']);
      expect(store.count, 2);
      expect(store.sessions[0].startedAt, firstStart);
      expect(store.sessions[1].startedAt, now);

      // Separate window peer stays independent.
      store.updateWindowPeers(2, ['100.64.0.20']);
      expect(store.count, 3);

      // Clearing window 1 removes only window 1 peers.
      store.clearWindow(1);
      expect(store.count, 1);
      expect(store.sessions.single.peerId, '100.64.0.20');

      // Removing peer by normalized address removes remaining session.
      store.removePeer(' 100.64.0.20 ');
      expect(store.hasAny, isFalse);
      expect(store.count, 0);
    });

    test('matches SmartDevice routes and separates ad-hoc unmatched sessions',
        () {
      final store = ActiveRemoteSessionStore(
        clock: () => DateTime(2026, 12, 24, 10, 0, 0),
      );
      final mac = SmartDevice(
        uid: 'mac-1',
        name: 'Mac Studio',
        platform: 'Mac OS',
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102 345 678',
      );
      final win = SmartDevice(
        uid: 'win-1',
        name: '公司台式机',
        platform: 'Windows',
        rustdeskId: '998 877 665',
      );

      store.updateWindowPeers(1, ['102345678', '555 666 777']);

      final macSession = store.matchDevice(mac);
      expect(macSession, isNotNull);
      expect(macSession!.peerId, '102345678');
      expect(
        store.matchedRouteKind(mac, macSession),
        SmartRouteKind.rustdeskId,
      );
      expect(store.matchDevice(win), isNull);

      final unmatched = store.unmatchedSessions([mac, win]);
      expect(unmatched.length, 1);
      expect(unmatched.single.peerId, '555 666 777');

      // Reconciliation updates cleanly to LAN route.
      store.reconcileWindowSnapshots({
        1: ['192.168.1.20'],
      });
      final lanSession = store.matchDevice(mac);
      expect(lanSession, isNotNull);
      expect(store.matchedRouteKind(mac, lanSession), SmartRouteKind.lan);
      expect(store.unmatchedSessions([mac, win]), isEmpty);
    });
  });

  group('Home Window Active-Session UI Widgets', () {
    testWidgets(
      'DeviceWorkbenchView displays active control status, focus & disconnect actions',
      (tester) async {
        var focused = false;
        var disconnected = false;
        final device = SmartDevice(
          uid: 'mac-1',
          name: 'Mac Studio',
          platform: 'Mac OS',
          lanAddress: '192.168.1.20',
          tailscaleAddress: '100.64.0.20',
        );
        final session = ActiveRemoteSession(
          peerId: '192.168.1.20',
          windowId: 1,
          startedAt: DateTime.now().subtract(const Duration(seconds: 75)),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 700,
                child: DeviceWorkbenchView(
                  device: device,
                  probe: null,
                  probing: false,
                  connecting: false,
                  isLocalMacOS: false,
                  activeSession: session,
                  activeRouteKind: SmartRouteKind.lan,
                  onFocusActive: () => focused = true,
                  onDisconnectActive: () => disconnected = true,
                  onConnect: () {},
                  onFileTransfer: () {},
                  onTerminal: () {},
                  onConnectRoute: (_) {},
                  onRefreshProbe: () {},
                  onCopyTarget: (_, __) {},
                  onUpdateDevice: (_) {},
                  onTogglePin: () {},
                  onEdit: () {},
                  onDelete: () {},
                ),
              ),
            ),
          ),
        );

        expect(find.textContaining('本机正在远控'), findsOneWidget);
        expect(find.textContaining('本机正在控制此设备'), findsOneWidget);
        expect(find.text('切回画面'), findsOneWidget);
        expect(find.text('断开'), findsOneWidget);
        expect(find.text('进入桌面'), findsNothing);

        await tester.tap(find.text('切回画面'));
        await tester.pump();
        expect(focused, isTrue);

        await tester.tap(find.text('断开'));
        await tester.pump();
        expect(disconnected, isTrue);

        // Open anchored Route popover from dock and verify active route displays 切回
        await tester.tap(find.text('局域网'));
        await tester.pump();
        expect(find.text('连接线路'), findsOneWidget);
        expect(find.text('切回'), findsOneWidget);
      },
    );

    testWidgets(
      'SmartDeviceCard displays active overlay pill, focus & disconnect controls',
      (tester) async {
        var focused = false;
        var disconnected = false;
        final device = SmartDevice(
          uid: 'mac-1',
          name: 'Mac Studio',
          platform: 'Mac OS',
          lanAddress: '192.168.1.20',
        );
        final session = ActiveRemoteSession(
          peerId: '192.168.1.20',
          windowId: 1,
          startedAt: DateTime.now().subtract(const Duration(seconds: 15)),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: SmartDeviceCard(
                  device: device,
                  probe: null,
                  probing: false,
                  connecting: false,
                  activeSession: session,
                  onSelect: () {},
                  onConnect: () {},
                  onFocusActive: () => focused = true,
                  onDisconnectActive: () => disconnected = true,
                  onFileTransfer: () {},
                  onTerminal: () {},
                  onConnectRoute: (_) {},
                  onTogglePin: () {},
                  onEdit: () {},
                  onDelete: () {},
                ),
              ),
            ),
          ),
        );

        expect(find.textContaining('远控中 ·'), findsOneWidget);
        expect(find.text('切回'), findsOneWidget);
        expect(find.text('连接'), findsNothing);

        await tester.tap(find.text('切回'));
        await tester.pump();
        expect(focused, isTrue);

        await tester.tap(find.byTooltip('断开连接'));
        await tester.pump();
        expect(disconnected, isTrue);
      },
    );
  });
}
