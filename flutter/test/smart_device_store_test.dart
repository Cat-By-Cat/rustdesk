import 'dart:io';

import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('SmartRouteClassifier', () {
    test('classifies LAN, Tailscale, and RustDesk ID targets', () {
      expect(SmartRouteClassifier.isIpv4Target('192.168.1.20'), isTrue);
      expect(SmartRouteClassifier.isIpv4Target('192.168.1.20:21118'), isTrue);
      expect(SmartRouteClassifier.isIpv4Target('100.64.0.20'), isTrue);
      expect(SmartRouteClassifier.isIpv4Target('102345678'), isFalse);
      expect(SmartRouteClassifier.isIpv4Target('999.1.1.1'), isFalse);

      expect(SmartRouteClassifier.classifyAddress('192.168.1.20'),
          SmartRouteKind.lan);
      expect(SmartRouteClassifier.classifyAddress('10.0.0.8'),
          SmartRouteKind.lan);
      expect(SmartRouteClassifier.classifyAddress('100.64.0.20'),
          SmartRouteKind.tailscale);
      expect(SmartRouteClassifier.classifyAddress('100.127.255.1'),
          SmartRouteKind.tailscale);
      expect(SmartRouteClassifier.classifyAddress('102 345 678'),
          SmartRouteKind.rustdeskId);
    });

    test('detects proxy Fake-IP range 198.18.0.0/15', () {
      expect(SmartRouteClassifier.isFakeIp('198.18.0.33'), isTrue);
      expect(SmartRouteClassifier.isFakeIp('198.19.12.1'), isTrue);
      expect(SmartRouteClassifier.isFakeIp('192.168.1.20'), isFalse);
      expect(SmartRouteClassifier.isFakeIp('100.64.0.20'), isFalse);
    });

    test('parses custom ports and defaults to 21118', () {
      final def = SmartRouteClassifier.splitHostPort('192.168.1.20');
      expect(def.host, '192.168.1.20');
      expect(def.port, 21118);

      final custom = SmartRouteClassifier.splitHostPort('192.168.1.20:21120');
      expect(custom.host, '192.168.1.20');
      expect(custom.port, 21120);
    });

    test('prefers LAN over Tailscale over RustDesk ID', () {
      final mac = SmartDevice(
        uid: 'mac-1',
        name: 'Mac mini',
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102345678',
      );

      final bothUp = SmartRouteClassifier.pickBestOutcome(mac, const [
        RouteProbeOutcome(
            kind: SmartRouteKind.lan,
            target: '192.168.1.20',
            reachable: true,
            latencyMs: 4),
        RouteProbeOutcome(
            kind: SmartRouteKind.tailscale,
            target: '100.64.0.20',
            reachable: true,
            latencyMs: 38),
      ]);
      expect(bothUp?.kind, SmartRouteKind.lan);
      expect(bothUp?.target, '192.168.1.20');

      final onlyTs = SmartRouteClassifier.pickBestOutcome(mac, const [
        RouteProbeOutcome(
            kind: SmartRouteKind.lan,
            target: '192.168.1.20',
            reachable: false),
        RouteProbeOutcome(
            kind: SmartRouteKind.tailscale,
            target: '100.64.0.20',
            reachable: true,
            latencyMs: 42),
      ]);
      expect(onlyTs?.kind, SmartRouteKind.tailscale);
      expect(onlyTs?.target, '100.64.0.20');

      final fallbackId = SmartRouteClassifier.pickBestOutcome(mac, const [
        RouteProbeOutcome(
            kind: SmartRouteKind.lan,
            target: '192.168.1.20',
            reachable: false),
        RouteProbeOutcome(
            kind: SmartRouteKind.tailscale,
            target: '100.64.0.20',
            reachable: false),
      ]);
      expect(fallbackId?.kind, SmartRouteKind.rustdeskId);
      expect(fallbackId?.target, '102345678');
    });
  });

  group('SmartDeviceStore persistence and probing', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('linkdesk_store_test_');
    });

    tearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('persists, reloads, pins, and probes devices cleanly', () async {
      final path = p.join(tmpDir.path, 'smart_devices.json');
      final store = SmartDeviceStore(
        storagePath: path,
        probeFn: (host, port, _) async {
          if (host == '192.168.1.20' && port == 21118) return 5;
          if (host == '100.64.0.20' && port == 21118) return 60;
          return null;
        },
      );

      await store.load(autoProbe: false);
      expect(store.devices, isEmpty);

      await store.upsert(SmartDevice(
        uid: 'win-1',
        name: 'Office PC',
        platform: 'Windows',
        rustdeskId: '111222333',
      ));
      await store.upsert(SmartDevice(
        uid: 'mac-1',
        name: 'Mac mini',
        platform: 'Mac OS',
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102345678',
      ));

      await store.togglePin('mac-1');
      expect(store.devices.first.uid, 'mac-1');

      final best = await store.resolveBestRoute(store.devices.first);
      expect(best?.kind, SmartRouteKind.lan);
      expect(best?.latencyMs, 5);

      // Reload from disk in a fresh store instance.
      final reloaded = SmartDeviceStore(
        storagePath: path,
        probeFn: (_, __, ___) async => null,
      );
      await reloaded.load(autoProbe: false);
      expect(reloaded.devices.length, 2);
      expect(reloaded.devices.first.uid, 'mac-1');
      expect(reloaded.devices.first.pinned, isTrue);
      expect(reloaded.devices.first.lanAddress, '192.168.1.20');
      expect(reloaded.devices.first.preferredPreset, SmartDevicePreset.office);
      expect(reloaded.devices.first.preferredScale, SmartDeviceScale.adaptive);
      expect(reloaded.devices.first.reverseMouseWheel, isFalse);
      expect(reloaded.findByAnyAddress('192.168.1.20')?.uid, 'mac-1');
      expect(reloaded.findByAnyAddress('102 345 678')?.uid, 'mac-1');
      expect(reloaded.findByAnyAddress('10.10.10.10'), isNull);
    });

    test('persists per-device preferences and classifies imported peers', () async {
      final path = p.join(tmpDir.path, 'prefs_devices.json');
      final store = SmartDeviceStore(
        storagePath: path,
        probeFn: (_, __, ___) async => null,
      );
      await store.load(autoProbe: false);

      final importedLan = SmartDevice.fromPeer(
        uid: 'imp-lan',
        addressOrId: '192.168.1.20',
        hostname: 'Mac Studio',
        platform: 'Mac OS',
      );
      expect(importedLan.name, 'Mac Studio');
      expect(importedLan.lanAddress, '192.168.1.20');
      expect(importedLan.tailscaleAddress, isEmpty);
      expect(importedLan.rustdeskId, isEmpty);
      expect(importedLan.reverseMouseWheel, isFalse);

      final importedTs = SmartDevice.fromPeer(
        uid: 'imp-ts',
        addressOrId: '100.64.0.20',
        alias: '外出Mac',
        platform: 'Mac OS',
      );
      expect(importedTs.name, '外出Mac');
      expect(importedTs.tailscaleAddress, '100.64.0.20');

      final importedId = SmartDevice.fromPeer(
        uid: 'imp-id',
        addressOrId: '102 345 678',
        platform: 'Windows',
      );
      expect(importedId.rustdeskId, '102345678');
      expect(importedId.reverseMouseWheel, isFalse);

      await store.upsert(importedLan.copyWith(
        preferredPreset: SmartDevicePreset.smooth,
        preferredScale: SmartDeviceScale.original,
        reverseMouseWheel: true,
      ));

      final reloaded = SmartDeviceStore(
        storagePath: path,
        probeFn: (_, __, ___) async => null,
      );
      await reloaded.load(autoProbe: false);
      final saved = reloaded.findByUid('imp-lan');
      expect(saved, isNotNull);
      expect(saved!.preferredPreset, SmartDevicePreset.smooth);
      expect(saved.preferredScale, SmartDeviceScale.original);
      expect(saved.reverseMouseWheel, isTrue);
    });
  });

  test('formatShareCredentials builds concise shareable invitation text', () {
    final full = SmartRouteClassifier.formatShareCredentials(
      id: '559 877 696',
      password: 'ab12cd',
      lanIps: const ['192.168.1.10'],
      tailscaleIps: const ['100.64.0.10'],
      directEnabled: true,
    );
    expect(full, contains('设备 ID：559 877 696'));
    expect(full, contains('临时密码：ab12cd'));
    expect(full, contains('局域网直连：192.168.1.10'));
    expect(full, contains('Tailscale 直连：100.64.0.10'));

    final noDirect = SmartRouteClassifier.formatShareCredentials(
      id: '559 877 696',
      password: '-',
      lanIps: const ['192.168.1.10'],
      directEnabled: false,
    );
    expect(noDirect, '设备 ID：559 877 696');
  });

  group('SmartRouteClassifier.parseShareCredentials', () {
    test('round-trips LinkDesk formatted credentials preferring LAN over ID',
        () {
      final share = SmartRouteClassifier.formatShareCredentials(
        id: '123 456 789',
        password: 'Ab9#k2',
        lanIps: const ['192.168.1.20'],
        tailscaleIps: const ['100.64.0.20'],
        directEnabled: true,
      );
      final parsed = SmartRouteClassifier.parseShareCredentials(share);
      expect(parsed, isNotNull);
      expect(parsed!.target, '192.168.1.20');
      expect(parsed.password, 'Ab9#k2');
      expect(parsed.rustdeskId, '123456789');
      expect(parsed.tailscaleIp, '100.64.0.20');
    });

    test('parses UU / chat style single-line ID and passcode', () {
      final parsed = SmartRouteClassifier.parseShareCredentials(
        '设备ID: 102 345 678 验证码: x8k9p2',
      );
      expect(parsed, isNotNull);
      expect(parsed!.target, '102345678');
      expect(parsed.password, 'x8k9p2');
    });

    test('parses inline IP + password block', () {
      final parsed = SmartRouteClassifier.parseShareCredentials(
        '100.64.0.20 password: myPass_01',
      );
      expect(parsed, isNotNull);
      expect(parsed!.target, '100.64.0.20');
      expect(parsed.password, 'myPass_01');
    });

    test('returns null for ordinary plain manual ID/IP typing', () {
      expect(SmartRouteClassifier.parseShareCredentials('192.168.1.20'),
          isNull);
      expect(SmartRouteClassifier.parseShareCredentials('123 456 789'), isNull);
    });
  });

  group('Multi-route auto-failover', () {
    test('buildOrderedConnectRoutes places known-reachable routes first', () {
      final mac = SmartDevice(
        uid: 'mac-order',
        name: 'Mac mini',
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102345678',
      );

      final defaultOrder =
          SmartRouteClassifier.buildOrderedConnectRoutes(mac, null);
      expect(
        defaultOrder.map((e) => e.kind).toList(),
        [
          SmartRouteKind.lan,
          SmartRouteKind.tailscale,
          SmartRouteKind.rustdeskId,
        ],
      );

      final tsKnownUp = SmartRouteClassifier.buildOrderedConnectRoutes(
        mac,
        DeviceProbeSummary(
          bestRoute: const RouteProbeOutcome(
            kind: SmartRouteKind.tailscale,
            target: '100.64.0.20',
            reachable: true,
            latencyMs: 32,
          ),
          outcomes: const [
            RouteProbeOutcome(
              kind: SmartRouteKind.lan,
              target: '192.168.1.20',
              reachable: false,
            ),
            RouteProbeOutcome(
              kind: SmartRouteKind.tailscale,
              target: '100.64.0.20',
              reachable: true,
              latencyMs: 32,
            ),
          ],
          checkedAt: DateTime.now(),
        ),
      );
      expect(
        tsKnownUp.map((e) => e.kind).toList(),
        [
          SmartRouteKind.tailscale,
          SmartRouteKind.lan,
          SmartRouteKind.rustdeskId,
        ],
      );
    });

    test('resolveBestRouteWithFailover falls back LAN -> Tailscale -> ID live',
        () async {
      bool lanAlive = true;
      bool tsAlive = true;
      final tmpDir =
          await Directory.systemTemp.createTemp('linkdesk_failover_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final store = SmartDeviceStore(
        storagePath: p.join(tmpDir.path, 'smart_devices.json'),
        probeFn: (host, port, _) async {
          if (host == '192.168.1.20') return lanAlive ? 4 : null;
          if (host == '100.64.0.20') return tsAlive ? 38 : null;
          return null;
        },
      );
      final mac = SmartDevice(
        uid: 'mac-failover',
        name: 'Mac mini',
        lanAddress: '192.168.1.20',
        tailscaleAddress: '100.64.0.20',
        rustdeskId: '102345678',
      );
      await store.upsert(mac);

      // 1. Prime cache while LAN is reachable.
      final first = await store.resolveBestRouteWithFailover(mac);
      expect(first?.kind, SmartRouteKind.lan);
      expect(first?.failedOverFrom, isNull);

      // 2. Simulate leaving home Wi-Fi: cached LAN was fresh, but live check
      // fails and immediately fails over to Tailscale.
      lanAlive = false;
      final second = await store.resolveBestRouteWithFailover(mac);
      expect(second?.kind, SmartRouteKind.tailscale);
      expect(second?.target, '100.64.0.20');
      expect(second?.failedOverFrom, SmartRouteKind.lan);

      // 3. Simulate Tailscale going offline too: auto-fails over to RustDesk ID.
      tsAlive = false;
      final third = await store.resolveBestRouteWithFailover(mac);
      expect(third?.kind, SmartRouteKind.rustdeskId);
      expect(third?.target, '102345678');
      expect(third?.failedOverFrom, SmartRouteKind.tailscale);
    });
  });
}
