import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/linkdesk/apple_theme.dart';
import 'package:flutter_hbb/linkdesk/device_workbench_view.dart';
import 'package:flutter_hbb/linkdesk/remote_session_chrome.dart';
import 'package:flutter_hbb/linkdesk/session_input_popover.dart';
import 'package:flutter_hbb/linkdesk/session_popover_host.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppleSegmentedControl switches active selection',
      (tester) async {
    String current = 'a';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppleSegmentedControl<String>(
              selected: current,
              onChanged: (v) => setState(() => current = v),
              items: const [
                (value: 'a', label: '最近'),
                (value: 'b', label: '收藏'),
                (value: 'c', label: '局域网'),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(current, 'b');

    await tester.tap(find.text('局域网'));
    await tester.pumpAndSettle();
    expect(current, 'c');
  });

  testWidgets('AppleButton renders label and handles taps in light & dark',
      (tester) async {
    int count = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: AppleButton(
            label: '连接',
            icon: Icons.arrow_forward_rounded,
            style: AppleButtonStyle.primary,
            onPressed: () => count++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('连接'));
    await tester.pump();
    expect(count, 1);
  });

  testWidgets('DeviceWorkbenchView renders multi-route dashboard and updates prefs',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    SmartDevice device = SmartDevice(
      uid: 'mac-1',
      name: 'Mac Studio',
      platform: kPeerPlatformMacOS,
      lanAddress: '192.168.1.20',
      tailscaleAddress: '100.64.0.20',
      rustdeskId: '102345678',
    );
    SmartRouteKind? forced;
    bool enteredDesktop = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => DeviceWorkbenchView(
              device: device,
              probe: DeviceProbeSummary(
                bestRoute: const RouteProbeOutcome(
                  kind: SmartRouteKind.lan,
                  target: '192.168.1.20',
                  reachable: true,
                  latencyMs: 3,
                ),
                outcomes: const [
                  RouteProbeOutcome(
                    kind: SmartRouteKind.lan,
                    target: '192.168.1.20',
                    reachable: true,
                    latencyMs: 3,
                  ),
                  RouteProbeOutcome(
                    kind: SmartRouteKind.tailscale,
                    target: '100.64.0.20',
                    reachable: true,
                    latencyMs: 38,
                  ),
                ],
                checkedAt: DateTime.now(),
              ),
              probing: false,
              connecting: false,
              isLocalMacOS: false,
              onConnect: () => enteredDesktop = true,
              onFileTransfer: () {},
              onTerminal: () {},
              onConnectRoute: (r) => forced = r,
              onRefreshProbe: () {},
              onCopyTarget: (_, __) {},
              onUpdateDevice: (updated) => setState(() => device = updated),
              onTogglePin: () {},
              onEdit: () {},
              onDelete: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('进入桌面'), findsOneWidget);
    expect(find.text('局域网'), findsOneWidget);
    expect(find.text('3ms'), findsOneWidget);

    await tester.tap(find.text('进入桌面'));
    expect(enteredDesktop, isTrue);

    // Open Preferences popover from dock and update preferred preset
    await tester.tap(find.text('偏好设置'));
    await tester.pumpAndSettle();
    expect(find.text('反转鼠标滚轮方向'), findsOneWidget);
    await tester.tap(find.text('流畅高帧'));
    await tester.pumpAndSettle();
    expect(device.preferredPreset, SmartDevicePreset.smooth);

    // Open Routes popover from dock and trigger direct route connect
    await tester.tap(find.text('局域网'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('直连').first);
    await tester.pumpAndSettle();
    expect(forced, SmartRouteKind.lan);
  });

  testWidgets('AppleDarkControlTile and AppleDarkSegmentedControl handle state',
      (tester) async {
    bool toggled = false;
    String seg = 'office';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppleDarkGlassPanel(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppleDarkSegmentedControl<String>(
                    selected: seg,
                    onChanged: (v) => setState(() => seg = v),
                    items: const [
                      (value: 'office', label: '清晰办公'),
                      (value: 'smooth', label: '流畅高帧'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AppleDarkControlTile(
                    icon: Icons.volume_up_rounded,
                    label: '远端声音',
                    subtitle: toggled ? '已静音' : '播放中',
                    active: !toggled,
                    onTap: () => setState(() => toggled = !toggled),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('流畅高帧'));
    await tester.pumpAndSettle();
    expect(seg, 'smooth');

    await tester.tap(find.text('远端声音'));
    await tester.pumpAndSettle();
    expect(toggled, isTrue);
    expect(find.text('已静音'), findsOneWidget);
  });

  test('SessionPreset maps cleanly to RustDesk quality and FPS targets', () {
    expect(SessionPreset.officeClear.imageQuality, kRemoteImageQualityBest);
    expect(SessionPreset.officeClear.targetFps, 60);
    expect(SessionPreset.officeClear.preferTrueColor, isTrue);

    expect(
        SessionPreset.smoothHighFps.imageQuality, kRemoteImageQualityBalanced);
    expect(SessionPreset.smoothHighFps.targetFps, 120);
    expect(SessionPreset.smoothHighFps.preferTrueColor, isFalse);

    expect(SessionPreset.lowLatency.imageQuality, kRemoteImageQualityLow);
    expect(SessionPreset.lowLatency.targetFps, 30);
    expect(SessionPreset.lowLatency.preferTrueColor, isFalse);
  });

  test('resolveRemoteShortcutSpec compensates for Rust allow_swap_key', () {
    final noSwap = resolveRemoteShortcutSpec(
      name: 'VK_SPACE',
      command: true,
      swapCtrlCmdActive: false,
    );
    expect(noSwap.name, 'VK_SPACE');
    expect(noSwap.command, isTrue);
    expect(noSwap.ctrl, isFalse);

    // When allow_swap_key is ON, Rust swaps Ctrl<->Command, so sending ctrl=true
    // guarantees macOS receives Command+Space.
    final withSwap = resolveRemoteShortcutSpec(
      name: 'VK_SPACE',
      command: true,
      swapCtrlCmdActive: true,
    );
    expect(withSwap.name, 'VK_SPACE');
    expect(withSwap.ctrl, isTrue);
    expect(withSwap.command, isFalse);

    final winKeyWithSwap = resolveRemoteShortcutSpec(
      name: 'Meta',
      swapCtrlCmdActive: true,
    );
    expect(winKeyWithSwap.name, 'VK_CONTROL');
  });

  test('guards allow_swap_key against upstream legacy-mode ASCII corruption', () {
    // Switching away from map mode with allow_swap_key active must disable it.
    expect(shouldDisableSwapKeyForMode(kKeyLegacyMode, true), isTrue);
    expect(shouldDisableSwapKeyForMode(kKeyTranslateMode, true), isTrue);
    expect(shouldDisableSwapKeyForMode(kKeyMapMode, true), isFalse);
    expect(shouldDisableSwapKeyForMode(kKeyLegacyMode, false), isFalse);

    // Enabling allow_swap_key from legacy/translate mode must switch to map.
    expect(shouldSwitchToMapModeForSwapKey(kKeyLegacyMode, true), isTrue);
    expect(shouldSwitchToMapModeForSwapKey(kKeyTranslateMode, true), isTrue);
    expect(shouldSwitchToMapModeForSwapKey(kKeyMapMode, true), isFalse);
    expect(shouldSwitchToMapModeForSwapKey(kKeyLegacyMode, false), isFalse);

    expect(formatInputSourceLabel('Input source 1'), contains('全局抓取'));
    expect(formatInputSourceLabel('Input source 2'), contains('窗口兼容'));
  });
}
