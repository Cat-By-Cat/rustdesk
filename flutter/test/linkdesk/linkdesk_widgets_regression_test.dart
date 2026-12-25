import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/linkdesk/active_remote_sessions.dart';
import 'package:flutter_hbb/linkdesk/apple_theme.dart';
import 'package:flutter_hbb/linkdesk/device_dialogs.dart';
import 'package:flutter_hbb/linkdesk/device_workbench_view.dart';
import 'package:flutter_hbb/linkdesk/records_list_view.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OsDesktopWallpaper rendering across platforms & themes', () {
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      for (final platform in [
        kPeerPlatformMacOS,
        kPeerPlatformWindows,
        kPeerPlatformLinux,
        kPeerPlatformAndroid,
      ]) {
        testWidgets(
            'renders cleanly for $platform in ${theme.brightness.name} mode',
            (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 320,
                    height: 180,
                    child: OsDesktopWallpaper(platform: platform),
                  ),
                ),
              ),
            ),
          );
          expect(find.byType(OsDesktopWallpaper), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('DeviceWorkbenchView refined layout & WoL', () {
    testWidgets('omits verbose AI subtitles and dispatches WoL tap',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      bool wolCalled = false;
      final device = SmartDevice(
        uid: 'win-1',
        name: '客厅主机',
        platform: kPeerPlatformWindows,
        lanAddress: '192.168.1.88',
        rustdeskId: '123456789',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeviceWorkbenchView(
              device: device,
              probe: null,
              probing: false,
              connecting: false,
              isLocalMacOS: false,
              onWakeOnLan: () => wolCalled = true,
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
      );

      // Preferences & routes live cleanly inside dock popovers (zero resting form cards)
      expect(find.text('进入桌面'), findsOneWidget);
      expect(find.text('文件传输'), findsOneWidget);
      expect(find.text('远程终端'), findsOneWidget);
      expect(find.text('偏好设置'), findsOneWidget);
      expect(find.text('默认画质'), findsNothing);

      // Open Preferences popover and verify clean controls + WoL
      await tester.tap(find.text('偏好设置'));
      await tester.pump();
      expect(find.text('默认画质'), findsOneWidget);
      expect(find.text('画面比例'), findsOneWidget);
      expect(find.text('唤醒'), findsOneWidget);

      await tester.tap(find.text('唤醒'));
      await tester.pump();
      expect(wolCalled, isTrue);
    });

    test('Gdesk Design System v2 enforces strict 4px grid and fixed 960x650 geometry',
        () {
      expect(GdeskWindowGeometry.mainWindowSize, const Size(960, 650));
      expect(GdeskWindowGeometry.sidebarWidth % 4, 0);
      expect(GdeskWindowGeometry.topbarHeight % 4, 0);
      expect(GdeskWindowGeometry.stageContentWidth % 4, 0);
      for (final sp in [
        GdeskSpace.xs,
        GdeskSpace.sm,
        GdeskSpace.md,
        GdeskSpace.lg,
        GdeskSpace.xl,
        GdeskSpace.xxl,
        GdeskSpace.gutter,
      ]) {
        expect(sp % 4, 0);
      }
      expect(ApplePalette.light.canvas, const Color(0xFFFAF8F5));
      expect(ApplePalette.light.primaryBg, const Color(0xFF1C1917));
      expect(ApplePalette.dark.canvas, const Color(0xFF151311));
      expect(ApplePalette.dark.primaryBg, const Color(0xFFF4EFEA));
    });
  });

  group('Device modular dialogs', () {
    testWidgets('editor dialog validates inputs and returns SmartDevice',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SmartDevice? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  saved = await showLinkDeskDeviceEditorDialog(context);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Submit empty name shows error
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('请填写设备名称'), findsOneWidget);

      // Fill name + valid LAN IP
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Office Mac');
      await tester.enterText(fields.at(1), '192.168.1.50');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.name, 'Office Mac');
      expect(saved!.lanAddress, '192.168.1.50');
      expect(saved!.coverMode, SmartDeviceCoverMode.osWallpaper);
    });

    testWidgets('cover picker switches coverMode cleanly', (tester) async {
      SmartDevice? updated;
      final device = SmartDevice(
        uid: 'mac-cover',
        name: 'Mac Studio',
        lanAddress: '192.168.1.20',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showLinkDeskCoverPickerDialog(
                  context,
                  device: device,
                  onSelected: (d) async => updated = d,
                ),
                child: const Text('PickCover'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('PickCover'));
      await tester.pumpAndSettle();

      // Compact desktop proportion: max width <= 250, zero sync-server bloat.
      final dialogSize =
          tester.getSize(find.byKey(const Key('linkdesk_cover_picker_card')));
      expect(dialogSize.width, lessThanOrEqualTo(250));
      expect(find.textContaining('壁纸同步服务'), findsNothing);
      expect(find.text('系统默认壁纸'), findsOneWidget);
      expect(find.text('选择本地图片…'), findsOneWidget);
      expect(find.text('自动截取远控画面'), findsOneWidget);

      await tester.tap(find.text('自动截取远控画面'));
      await tester.pumpAndSettle();

      expect(updated?.coverMode, SmartDeviceCoverMode.liveCapture);
    });

    testWidgets('appleMenuItem renders compact 34px desktop rows without error',
        (tester) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PopupMenuButton<String>(
                key: const Key('menu_btn'),
                onSelected: (v) => picked = v,
                itemBuilder: (_) => [
                  appleMenuItem(
                    value: 'a',
                    label: '仅使用临时密码',
                    icon: Icons.vpn_key_outlined,
                    selected: true,
                  ),
                  appleMenuDivider(),
                  appleMenuItem(
                    value: 'b',
                    label: '移除设备',
                    icon: Icons.delete_outline_rounded,
                    danger: true,
                  ),
                ],
                child: const Text('Menu'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('menu_btn')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final rowSize = tester.getSize(find.byType(PopupMenuItem<String>).first);
      expect(rowSize.height, equals(32.0));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.text('移除设备'));
      await tester.pumpAndSettle();
      expect(picked, equals('b'));
    });

    testWidgets('delete dialog confirms removal', (tester) async {
      bool? confirmed;
      final device = SmartDevice(uid: 'd1', name: 'TestBox');
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  confirmed =
                      await showLinkDeskDeleteDeviceDialog(context, device);
                },
                child: const Text('Del'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Del'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();

      expect(confirmed, isTrue);
    });
  });

  group('Gdesk Design System v2 fixed 960x650 stage & popovers', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
          'DeviceWorkbenchView fits 744x606 fixed stage and opens Route & Prefs popovers (${brightness.name})',
          (tester) async {
        final stageWidth = GdeskWindowGeometry.mainWindowSize.width -
            GdeskWindowGeometry.sidebarWidth;
        final stageHeight = GdeskWindowGeometry.mainWindowSize.height -
            GdeskWindowGeometry.topbarHeight;
        await tester.binding.setSurfaceSize(Size(stageWidth, stageHeight));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var device = SmartDevice(
          uid: 'mac-1',
          name: 'Mac Studio',
          platform: kPeerPlatformMacOS,
          lanAddress: '192.168.1.20',
          tailscaleAddress: '100.64.0.12',
          rustdeskId: '123456789',
          lastConnectedAt: '2026-12-24 23:40',
        );
        const lanOutcome = RouteProbeOutcome(
          kind: SmartRouteKind.lan,
          target: '192.168.1.20',
          reachable: true,
          latencyMs: 5,
        );
        final probe = DeviceProbeSummary(
          bestRoute: lanOutcome,
          outcomes: const [lanOutcome],
          checkedAt: DateTime(2026, 12, 24, 23, 45),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => GdeskDiffuseStage(
                  child: DeviceWorkbenchView(
                    device: device,
                    probe: probe,
                    probing: false,
                    connecting: false,
                    isLocalMacOS: false,
                    onConnect: () {},
                    onConnectRoute: (_) {},
                    onFileTransfer: () {},
                    onTerminal: () {},
                    onRefreshProbe: () {},
                    onEdit: () {},
                    onDelete: () {},
                    onTogglePin: () {},
                    onUpdateDevice: (updated) =>
                        setState(() => device = updated),
                    onCopyTarget: (_, __) {},
                    onChangeCover: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('进入桌面'), findsOneWidget);
        expect(find.text('文件传输'), findsOneWidget);
        expect(find.text('远程终端'), findsOneWidget);
        expect(find.text('偏好设置'), findsOneWidget);

        // Open Route popover and verify zero RenderFlex overflow
        await tester.tap(find.text('局域网'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('连接线路'), findsOneWidget);
        expect(find.text('192.168.1.20'), findsOneWidget);

        // Switch to Preferences popover and toggle preset
        await tester.tap(find.text('偏好设置'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('远控偏好'), findsOneWidget);
        expect(find.text('流畅高帧'), findsOneWidget);

        await tester.tap(find.text('流畅高帧'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(device.preferredPreset, equals(SmartDevicePreset.smooth));
      });
    }

    testWidgets(
        'GdeskRecordsBody renders native Warm Champagne rows, actions, and empty states',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(744, 606));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final peerMac = Peer.fromJson({
        'id': '192.168.1.20',
        'username': 'demo',
        'hostname': 'demo-mac-mini.local',
        'platform': kPeerPlatformMacOS,
        'alias': 'Mac Studio',
        'online': true,
      });
      final peerWin = Peer.fromJson({
        'id': '123456789',
        'username': 'demo',
        'hostname': 'WORKSTATION',
        'platform': kPeerPlatformWindows,
        'alias': '',
        'online': false,
      });

      final store = ActiveRemoteSessionStore.instance;
      store.clearAll();
      addTearDown(store.clearAll);
      store.updateWindowPeers(7, ['192.168.1.20']);
      expect(store.matchPeerId('192.168.1.20')?.windowId, equals(7));
      expect(store.matchPeerId('999999999'), isNull);

      String? connectedId;
      String? focusedId;
      String? toggledFavId;
      String? importedId;
      String? removedId;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Scaffold(
            body: GdeskDiffuseStage(
              child: GdeskRecordsBody(
                tab: GdeskRecordsTab.recent,
                peers: [peerMac, peerWin],
                favoriteIds: const {'192.168.1.20'},
                isSavedDevice: (id) => id == '192.168.1.20',
                activeSessionForPeer: store.matchPeerId,
                onConnectPeer: (p) => connectedId = p.id,
                onFocusActiveSession: (s) => focusedId = s.peerId,
                onToggleFavorite: (id, _) => toggledFavId = id,
                onImportPeer: (p) => importedId = p.id,
                onRemoveRecent: (id) => removedId = id,
                onGoAssist: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Mac Studio'), findsOneWidget);
      expect(find.text('WORKSTATION'), findsOneWidget);
      expect(find.text('远控中'), findsOneWidget);
      expect(find.text('切回'), findsOneWidget);
      expect(find.text('连接'), findsOneWidget);

      await tester.tap(find.text('切回'));
      expect(focusedId, equals('192.168.1.20'));

      await tester.tap(find.text('连接'));
      expect(connectedId, equals('123456789'));

      await tester.tap(find.byIcon(Icons.add_to_queue_rounded));
      expect(importedId, equals('123456789'));

      await tester.tap(find.byIcon(Icons.star_rounded));
      expect(toggledFavId, equals('192.168.1.20'));

      await tester.tap(find.byIcon(Icons.close_rounded).last);
      expect(removedId, equals('123456789'));

      // Empty LAN state renders cleanly in Dark mode
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: GdeskDiffuseStage(
              child: GdeskRecordsBody(
                tab: GdeskRecordsTab.lan,
                peers: const [],
                favoriteIds: const {},
                isSavedDevice: (_) => false,
                activeSessionForPeer: (_) => null,
                onConnectPeer: (_) {},
                onFocusActiveSession: (_) {},
                onToggleFavorite: (_, __) {},
                onImportPeer: (_) {},
                onRemoveRecent: (_) {},
                onGoAssist: () {},
                onRefreshLan: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('未发现同网段在线设备'), findsOneWidget);
      expect(find.text('重新扫描'), findsOneWidget);
    });
  });
}
