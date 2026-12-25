import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/linkdesk/desktop_thumbnail_store.dart';
import 'package:flutter_hbb/linkdesk/device_workbench_view.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

// Valid 1x1 dark-slate PNG for deterministic widget tests without network/OS I/O.
final _kOnePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  group('DesktopThumbnailStore', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('linkdesk_thumb_test_');
      DesktopThumbnailStore.customDirectoryForTest = tmpDir.path;
    });

    tearDown(() async {
      DesktopThumbnailStore.customDirectoryForTest = null;
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('sanitizes peer targets cleanly into safe file keys', () {
      expect(DesktopThumbnailStore.sanitizePeerKey('192.168.1.20'),
          '192_168_1_20');
      expect(DesktopThumbnailStore.sanitizePeerKey('192.168.1.20:21118'),
          '192_168_1_20_21118');
      expect(DesktopThumbnailStore.sanitizePeerKey('102 345 678'), '102345678');
      expect(DesktopThumbnailStore.sanitizePeerKey('   '), isEmpty);
    });

    test('resolves newest non-empty thumbnail across device routes', () async {
      final device = SmartDevice(
        uid: 'mac-1',
        name: 'Mac Studio',
        platform: kPeerPlatformMacOS,
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102345678',
      );

      expect(DesktopThumbnailStore.resolveLatestForDevice(device), isNull);

      final lanFile = DesktopThumbnailStore.fileForTarget('192.168.1.20')!;
      final tsFile = DesktopThumbnailStore.fileForTarget('100.64.0.20')!;
      final idFile = DesktopThumbnailStore.fileForTarget('102345678')!;

      // Empty file should be ignored.
      await idFile.writeAsBytes(const <int>[]);
      expect(DesktopThumbnailStore.resolveLatestForDevice(device), isNull);

      await lanFile.writeAsBytes(_kOnePixelPng);
      await lanFile.setLastModified(DateTime(2026, 12, 24, 10, 0, 0));

      await tsFile.writeAsBytes(_kOnePixelPng);
      await tsFile.setLastModified(DateTime(2026, 12, 24, 10, 5, 0));

      final resolved = DesktopThumbnailStore.resolveLatestForDevice(device);
      expect(resolved, isNotNull);
      expect(resolved!.file.path, tsFile.path);

      // Default coverMode is pure OS wallpaper -> ignores live screenshots.
      expect(device.coverMode, SmartDeviceCoverMode.osWallpaper);
      expect(DesktopThumbnailStore.resolveCoverForDevice(device), isNull);

      // Opt-in liveCapture resolves the latest screenshot.
      final liveDevice =
          device.copyWith(coverMode: SmartDeviceCoverMode.liveCapture);
      expect(DesktopThumbnailStore.resolveCoverForDevice(liveDevice)?.file.path,
          tsFile.path);

      // Custom image mode resolves custom cover path.
      final customFile = File('${tmpDir.path}/custom_cover.png');
      await customFile.writeAsBytes(_kOnePixelPng);
      final customDevice = device.copyWith(
        coverMode: SmartDeviceCoverMode.customImage,
        customCoverPath: customFile.path,
      );
      expect(
          DesktopThumbnailStore.resolveCoverForDevice(customDevice)?.file.path,
          customFile.path);
    });

    test('shouldAutoCaptureForTarget is false by default and true only for opt-in',
        () async {
      final store = SmartDeviceStore(
        storagePath: '${tmpDir.path}/devices.json',
      );
      await store.upsert(SmartDevice(
        uid: 'mac-default',
        name: 'Mac Default',
        lanAddress: '192.168.1.20',
      ));
      await store.upsert(SmartDevice(
        uid: 'mac-live',
        name: 'Mac Live',
        lanAddress: '192.168.1.21',
        coverMode: SmartDeviceCoverMode.liveCapture,
      ));

      expect(
        DesktopThumbnailStore.shouldAutoCaptureForTarget('192.168.1.20',
            store: store),
        isFalse,
      );
      expect(
        DesktopThumbnailStore.shouldAutoCaptureForTarget('192.168.1.21',
            store: store),
        isTrue,
      );
      expect(
        DesktopThumbnailStore.shouldAutoCaptureForTarget('192.168.1.99',
            store: store),
        isFalse,
      );
    });

    test('formats updated timestamps concisely', () {
      final now = DateTime(2026, 12, 24, 14, 30);
      expect(
        DesktopThumbnailStore.formatUpdatedTime(
          DateTime(2026, 12, 24, 14, 29, 30),
          now: now,
        ),
        '刚刚更新',
      );
      expect(
        DesktopThumbnailStore.formatUpdatedTime(
          DateTime(2026, 12, 24, 14, 18),
          now: now,
        ),
        '12 分钟前',
      );
      expect(
        DesktopThumbnailStore.formatUpdatedTime(
          DateTime(2026, 12, 24, 9, 5),
          now: now,
        ),
        '09:05',
      );
      expect(
        DesktopThumbnailStore.formatUpdatedTime(
          DateTime(2026, 12, 22, 21, 8),
          now: now,
        ),
        '12/22 21:08',
      );
    });

    test('silent capture markers consume once and expire after TTL', () {
      final sid = const Uuid().v4obj();
      final t0 = DateTime(2026, 12, 24, 12, 0, 0);

      DesktopThumbnailStore.markSilentCapture(sid, now: t0);
      expect(
        DesktopThumbnailStore.consumeSilentCapture(
          sid,
          now: t0.add(const Duration(seconds: 3)),
        ),
        isTrue,
      );
      // Consumed once -> second consume must return false.
      expect(
        DesktopThumbnailStore.consumeSilentCapture(
          sid,
          now: t0.add(const Duration(seconds: 4)),
        ),
        isFalse,
      );

      // Expired marker must return false so later manual screenshots are unaffected.
      DesktopThumbnailStore.markSilentCapture(sid, now: t0);
      expect(
        DesktopThumbnailStore.consumeSilentCapture(
          sid,
          now: t0.add(const Duration(seconds: 20)),
        ),
        isFalse,
      );
    });
  });

  group('DesktopPreviewSurface & SmartDeviceCard widgets', () {
    late Directory tmpDir;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('linkdesk_preview_ui_');
    });

    tearDown(() {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    });

    testWidgets('renders pure OS wallpaper cleanly and handles tap',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: DesktopPreviewSurface(
                  platform: kPeerPlatformMacOS,
                  onTap: () => tapped = true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OsDesktopWallpaper), findsOneWidget);
      expect(find.text('连接后自动更新桌面缩略图'), findsNothing);
      expect(find.text('刚刚更新'), findsNothing);

      await tester.tap(find.byType(DesktopPreviewSurface));
      expect(tapped, isTrue);
    });

    testWidgets('renders real PNG thumbnail inside SmartDeviceCard',
        (tester) async {
      final pngFile = File('${tmpDir.path}/192_168_1_20.png');
      pngFile.writeAsBytesSync(_kOnePixelPng);
      final entry = DesktopThumbnailEntry(
        file: pngFile,
        modifiedAt: DateTime.now(),
      );

      bool connected = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: SmartDeviceCard(
                  device: SmartDevice(
                    uid: 'mac-1',
                    name: 'Mac Studio',
                    platform: kPeerPlatformMacOS,
                    lanAddress: '192.168.1.20',
                  ),
                  probe: DeviceProbeSummary(
                    bestRoute: const RouteProbeOutcome(
                      kind: SmartRouteKind.lan,
                      target: '192.168.1.20',
                      reachable: true,
                      latencyMs: 3,
                    ),
                    outcomes: const [],
                    checkedAt: DateTime.now(),
                  ),
                  probing: false,
                  connecting: false,
                  thumbnail: entry,
                  onSelect: () {},
                  onConnect: () => connected = true,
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
        ),
      );

      expect(find.text('Mac Studio'), findsOneWidget);
      expect(find.text('在线 · 3ms'), findsOneWidget);
      expect(find.text('刚刚更新'), findsNothing);
      expect(find.byType(Image), findsOneWidget);

      await tester.tap(find.text('连接'));
      expect(connected, isTrue);
    });
  });
}
