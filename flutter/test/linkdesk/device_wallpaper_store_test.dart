import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_hbb/linkdesk/desktop_thumbnail_store.dart';
import 'package:flutter_hbb/linkdesk/device_wallpaper_store.dart';
import 'package:flutter_hbb/linkdesk/smart_device_store.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sampleJpeg(int seed) {
  return Uint8List.fromList([
    0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
    seed & 0xFF, (seed >> 1) & 0xFF, 0xFF, 0xD9,
  ]);
}

Uint8List _samplePng(int seed) {
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, seed & 0xFF, 0x49, 0x45, 0x4E, 0x44,
  ]);
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('linkdesk_wallpaper_test_');
    DeviceWallpaperStore.customDirectoryForTest = tempDir.path;
    DeviceWallpaperStore.localReaderOverrideForTest = null;
    DeviceWallpaperStore.resetForTest();
  });

  tearDown(() async {
    DeviceWallpaperStore.localReaderOverrideForTest = null;
    DeviceWallpaperStore.customDirectoryForTest = null;
    DeviceWallpaperStore.resetForTest();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('detectImageFormat validates magic bytes and rejects invalid payloads',
      () {
    expect(DeviceWallpaperStore.detectImageFormat(_sampleJpeg(1))?.extension,
        '.jpg');
    expect(DeviceWallpaperStore.detectImageFormat(_samplePng(2))?.extension,
        '.png');
    expect(
      DeviceWallpaperStore.detectImageFormat(
          Uint8List.fromList('<html>404</html>'.codeUnits)),
      isNull,
    );
    expect(DeviceWallpaperStore.detectImageFormat(Uint8List(0)), isNull);
  });

  test('computeContentHash produces unsigned 16-char lowercase hex', () {
    final h1 = DeviceWallpaperStore.computeContentHash(_sampleJpeg(7));
    final h2 = DeviceWallpaperStore.computeContentHash(_sampleJpeg(7));
    final h3 = DeviceWallpaperStore.computeContentHash(_sampleJpeg(8));
    expect(h1, matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(h1, h2);
    expect(h1, isNot(h3));
  });

  test('refreshLocalSelfWallpaper caches, deduplicates, and rotates on change',
      () async {
    var bytes = _sampleJpeg(10);
    DeviceWallpaperStore.localReaderOverrideForTest = () async {
      final fmt = DeviceWallpaperStore.detectImageFormat(bytes)!;
      return LocalWallpaperSnapshot(
        bytes: bytes,
        extension: fmt.extension,
        mimeType: fmt.mimeType,
        hash: DeviceWallpaperStore.computeContentHash(bytes),
        sourcePath: r'C:\Fake\TranscodedWallpaper',
      );
    };

    final first = await DeviceWallpaperStore.refreshLocalSelfWallpaper();
    expect(first, isNotNull);
    expect(first!.file.existsSync(), isTrue);
    final firstPath = first.file.path;

    // Second refresh with identical bytes keeps the exact same file.
    final same = await DeviceWallpaperStore.refreshLocalSelfWallpaper();
    expect(same?.file.path, firstPath);

    // Changing wallpaper writes new hash file and cleans up the old one.
    bytes = _samplePng(42);
    final updated = await DeviceWallpaperStore.refreshLocalSelfWallpaper();
    expect(updated, isNotNull);
    expect(updated!.file.path, isNot(firstPath));
    expect(updated.file.existsSync(), isTrue);

    // Persists across manifest reload.
    DeviceWallpaperStore.resetForTest();
    final reloaded = DeviceWallpaperStore.resolveLocalSelfWallpaper();
    expect(reloaded?.file.path, updated.file.path);
  });

  test(
      'resolveCoverForDevice prefers synced remote wallpaper in osWallpaper mode',
      () async {
    final device = SmartDevice(
      uid: 'u1',
      name: 'Mac Studio',
      platform: 'Mac OS',
      lanAddress: '192.168.1.20',
      rustdeskId: '478291001',
      coverMode: SmartDeviceCoverMode.osWallpaper,
    );

    // Before sync, falls back to null (bundled photorealistic OS wallpaper).
    expect(DesktopThumbnailStore.resolveCoverForDevice(device), isNull);

    // Once synced wallpaper arrives, osWallpaper mode renders the real remote wallpaper.
    final saved = await DeviceWallpaperStore.saveSyncedWallpaperForKey(
      '478291001',
      _sampleJpeg(99),
    );
    expect(saved, isTrue);
    final resolved = DesktopThumbnailStore.resolveCoverForDevice(device);
    expect(resolved, isNotNull);
    expect(resolved!.file.existsSync(), isTrue);
    expect(DeviceWallpaperStore.hasSyncedWallpaper(device), isTrue);
  });

  test('HTTP sync uploads with dedup and fetches with ETag 304 support',
      () async {
    final store = <String, ({Uint8List bytes, String hash})>{};
    int putCount = 0;
    int getCount = 0;
    int notModifiedCount = 0;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((req) async {
      final segments = req.uri.pathSegments;
      if (segments.length == 5 &&
          segments[0] == 'api' &&
          segments[1] == 'v1' &&
          segments[2] == 'device' &&
          segments[4] == 'wallpaper') {
        final devId = segments[3];
        if (req.method == 'PUT') {
          putCount++;
          final body = await req.fold<BytesBuilder>(
            BytesBuilder(copy: false),
            (b, chunk) => b..add(chunk),
          );
          final data = body.takeBytes();
          final hash = req.headers.value('X-Wallpaper-Hash') ??
              DeviceWallpaperStore.computeContentHash(data);
          store[devId] = (bytes: data, hash: hash);
          req.response.statusCode = HttpStatus.ok;
          await req.response.close();
          return;
        }
        if (req.method == 'GET') {
          getCount++;
          final item = store[devId];
          if (item == null) {
            req.response.statusCode = HttpStatus.notFound;
            await req.response.close();
            return;
          }
          final inm = req.headers.value(HttpHeaders.ifNoneMatchHeader) ?? '';
          if (inm == '"${item.hash}"') {
            notModifiedCount++;
            req.response.statusCode = HttpStatus.notModified;
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.set(HttpHeaders.contentTypeHeader, 'image/jpeg');
          req.response.add(item.bytes);
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });

    final baseUrl = 'http://127.0.0.1:${server.port}';
    await DeviceWallpaperStore.setSyncServerUrl(baseUrl);
    expect(DeviceWallpaperStore.syncServerUrl, baseUrl);

    final bytes = _sampleJpeg(77);
    DeviceWallpaperStore.localReaderOverrideForTest = () async =>
        LocalWallpaperSnapshot(
          bytes: bytes,
          extension: '.jpg',
          mimeType: 'image/jpeg',
          hash: DeviceWallpaperStore.computeContentHash(bytes),
          sourcePath: 'mock',
        );

    // Upload twice: second call should be deduplicated with 0 extra PUTs.
    expect(
      await DeviceWallpaperStore.uploadLocalWallpaper(selfDeviceId: 'win01'),
      isTrue,
    );
    expect(
      await DeviceWallpaperStore.uploadLocalWallpaper(selfDeviceId: 'win01'),
      isTrue,
    );
    expect(putCount, 1);

    // Fetch twice: first downloads 200 OK, second hits 304 Not Modified.
    expect(
      await DeviceWallpaperStore.fetchRemoteWallpaper(
        localDeviceKey: 'peer_win01',
        remoteDeviceId: 'win01',
      ),
      isTrue,
    );
    expect(
      await DeviceWallpaperStore.fetchRemoteWallpaper(
        localDeviceKey: 'peer_win01',
        remoteDeviceId: 'win01',
      ),
      isTrue,
    );
    expect(getCount, 2);
    expect(notModifiedCount, 1);
    expect(
      DeviceWallpaperStore.resolveSyncedForKeys(const ['peer_win01']),
      isNotNull,
    );
  });
}
