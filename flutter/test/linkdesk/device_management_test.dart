import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/linkdesk/apple_theme.dart';
import 'package:flutter_hbb/linkdesk/device_dialogs.dart';
import 'package:flutter_hbb/linkdesk/device_workbench_view.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('SmartDeviceStore online status, filtering, and backup/import', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('gdesk_dev_mgmt_test_');
    });

    tearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('applies callback_query_onlines updates and computes verified status',
        () async {
      final store = SmartDeviceStore(
        storagePath: p.join(tmpDir.path, 'smart_devices.json'),
        probeFn: (_, __, ___) async => null,
      );
      await store.load(autoProbe: false);
      final d1 = SmartDevice(
        uid: 'u1',
        name: '客厅主机',
        rustdeskId: '102 345 678',
        group: '家用',
        note: '晚上常开',
      );
      final d2 = SmartDevice(
        uid: 'u2',
        name: '公司本',
        rustdeskId: '987654321/r',
        group: '办公',
      );
      await store.upsert(d1);
      await store.upsert(d2);

      expect(store.rustdeskIdsForOnlineQuery,
          containsAll(['102345678', '987654321']));

      final changed = store.applyOnlineStatusUpdate(
        onlines: const ['102345678'],
        offlines: const ['987654321'],
      );
      expect(changed, isTrue);
      expect(store.idOnlineFor('102 345 678'), isTrue);
      expect(store.idOnlineFor('987654321/r'), isFalse);

      final p1 = store.probeFor('u1')?.bestRoute;
      expect(p1?.kind, SmartRouteKind.rustdeskId);
      expect(p1?.reachable, isTrue);
      expect(p1?.statusVerified, isTrue);

      final p2 = store.probeFor('u2')?.bestRoute;
      expect(p2?.kind, SmartRouteKind.rustdeskId);
      expect(p2?.reachable, isFalse);
      expect(p2?.statusVerified, isTrue);
    });

    test('filters devices by group, name, note, and normalized ID/IP',
        () async {
      final store = SmartDeviceStore(
        storagePath: p.join(tmpDir.path, 'smart_devices.json'),
        probeFn: (_, __, ___) async => null,
      );
      await store.load(autoProbe: false);
      await store.upsert(SmartDevice(
        uid: 'a',
        name: '书房 PC',
        rustdeskId: '111222333',
        group: '家用',
        note: '主力游戏与剪辑',
      ));
      await store.upsert(SmartDevice(
        uid: 'b',
        name: 'MacBook Pro',
        lanAddress: '192.168.1.20',
        group: '办公',
        note: '开发机',
      ));

      expect(store.availableGroups, ['办公', '家用']);
      expect(store.filterDevices(group: '办公').map((e) => e.uid), ['b']);
      expect(store.filterDevices(query: '剪辑').map((e) => e.uid), ['a']);
      expect(store.filterDevices(query: '111 222').map((e) => e.uid), ['a']);
      expect(store.filterDevices(query: '192.168.1').map((e) => e.uid), ['b']);
    });

    test('exports portable backup JSON without local cover paths and imports with dedup/overwrite',
        () async {
      final srcStore = SmartDeviceStore(
        storagePath: p.join(tmpDir.path, 'src.json'),
        probeFn: (_, __, ___) async => null,
      );
      await srcStore.load(autoProbe: false);
      await srcStore.upsert(SmartDevice(
        uid: 'dev-1',
        name: '公司主机',
        platform: kPeerPlatformWindows,
        rustdeskId: '123456789',
        group: '办公',
        note: '财务软件',
        coverMode: SmartDeviceCoverMode.customImage,
        customCoverPath: r'C:\secret\local.png',
      ));

      final exported = srcStore.exportBackupJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      expect(decoded['format'], 'gdesk_devices_backup');
      expect((decoded['devices'] as List).first['customCoverPath'], isEmpty);
      expect((decoded['devices'] as List).first['coverMode'],
          SmartDeviceCoverMode.osWallpaper);

      final dstStore = SmartDeviceStore(
        storagePath: p.join(tmpDir.path, 'dst.json'),
        probeFn: (_, __, ___) async => null,
      );
      await dstStore.load(autoProbe: false);
      final firstImport = await dstStore.importBackupJson(
        exported,
        autoProbe: false,
      );
      expect(firstImport.imported, 1);
      expect(firstImport.skipped, 0);
      expect(dstStore.devices.single.group, '办公');
      expect(dstStore.devices.single.note, '财务软件');

      // Re-importing with skip preserves existing
      final skipImport = await dstStore.importBackupJson(
        exported,
        overwriteExisting: false,
        autoProbe: false,
      );
      expect(skipImport.imported, 0);
      expect(skipImport.skipped, 1);

      // Re-importing with overwrite updates fields
      final modified = exported.replaceFirst('公司主机', '公司新主机');
      final overwriteImport = await dstStore.importBackupJson(
        modified,
        overwriteExisting: true,
        autoProbe: false,
      );
      expect(overwriteImport.updated, 1);
      expect(dstStore.devices.single.name, '公司新主机');

      expect(
        () => dstStore.importBackupJson('{"bad": true}', autoProbe: false),
        throwsFormatException,
      );
    });
  });

  group('Everyday Device Management UI Widgets', () {
    testWidgets(
        'simplified editor dialog creates device from plain ID + group and expands advanced multi-route on demand',
        (tester) async {
      SmartDevice? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  saved = await showLinkDeskDeviceEditorDialog(context);
                },
                child: const Text('Add'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      // Everyday mode hides multi-route IP inputs initially.
      expect(find.text('设备号或连接地址'), findsOneWidget);
      expect(find.text('Tailscale IP（异地直连）'), findsNothing);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '爸妈的电脑');
      await tester.enterText(fields.at(1), '123 456 789');
      await tester.pump();
      expect(find.text('设备号'), findsOneWidget);

      await tester.tap(find.text('家用'));
      await tester.pump();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.name, '爸妈的电脑');
      expect(saved!.rustdeskId, '123456789');
      expect(saved!.group, '家用');
      expect(saved!.lanAddress, isEmpty);
    });

    testWidgets('AllDevicesView supports live search and group pill filtering',
        (tester) async {
      late Directory tmp;
      late SmartDeviceStore store;
      await tester.runAsync(() async {
        tmp = await Directory.systemTemp.createTemp('gdesk_grid_test_');
        store = SmartDeviceStore(
          storagePath: p.join(tmp.path, 'devices.json'),
          probeFn: (_, __, ___) async => null,
        );
        await store.load(autoProbe: false);
        await store.upsert(SmartDevice(
          uid: '1',
          name: '公司 Mac',
          rustdeskId: '100200300',
          group: '办公',
        ));
        await store.upsert(SmartDevice(
          uid: '2',
          name: '家里台式机',
          rustdeskId: '400500600',
          group: '家用',
        ));
      });
      addTearDown(() async {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AllDevicesView(
              devices: store.devices,
              store: store,
              connectingDeviceUid: null,
              importCandidates: const [],
              systemError: '',
              onSelectDevice: (_) {},
              onConnectDevice: (_) {},
              onFileTransferDevice: (_) {},
              onTerminalDevice: (_) {},
              onConnectRoute: (_, __) {},
              onTogglePin: (_) {},
              onEditDevice: (_) {},
              onDeleteDevice: (_) {},
              onAddDevice: () {},
              onImportPeer: (_) {},
              onGoAssist: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('公司 Mac'), findsOneWidget);
      expect(find.text('家里台式机'), findsOneWidget);

      // Filter by group pill
      await tester.tap(find.text('办公').first);
      await tester.pumpAndSettle();
      expect(find.text('公司 Mac'), findsOneWidget);
      expect(find.text('家里台式机'), findsNothing);

      // Switch back to all and filter by search query
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('gdesk_device_search_field')), '台式');
      await tester.pumpAndSettle();
      expect(find.text('家里台式机'), findsOneWidget);
      expect(find.text('公司 Mac'), findsNothing);
    });

    testWidgets(
        'status badges render verified ID online/offline and direct latency cleanly',
        (tester) async {
      final verifiedOnline = DeviceProbeSummary(
        bestRoute: const RouteProbeOutcome(
          kind: SmartRouteKind.rustdeskId,
          target: '123456789',
          reachable: true,
          statusVerified: true,
        ),
        outcomes: const [],
        checkedAt: DateTime(2026, 12, 25),
      );
      final verifiedOffline = DeviceProbeSummary(
        bestRoute: const RouteProbeOutcome(
          kind: SmartRouteKind.rustdeskId,
          target: '123456789',
          reachable: false,
          statusVerified: true,
        ),
        outcomes: const [],
        checkedAt: DateTime(2026, 12, 25),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final p = ApplePalette.of(context);
              return Scaffold(
                body: Column(
                  children: [
                    buildLinkDeskStatusBadge(p, verifiedOnline, false),
                    buildLinkDeskStatusBadge(p, verifiedOffline, false),
                  ],
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('在线'), findsOneWidget);
      expect(find.text('离线'), findsOneWidget);
    });
  });
}
